*------------------------------------------------------------------
* 01 AMK CLEAN: AMK-KONTAKTER 2016–2025
*------------------------------------------------------------------
* Rådata: flere rader per pasientkontakt (en rad per tiltak og innringertyper).
* Utdata: én rad per beholdt tiltak per AMK-kontakt (Hend_nr + PID).
* Felles filstier settes i 00_master.do.
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

*------------------------------------------------------------------
* 1. IMPORT
*------------------------------------------------------------------

import excel "${AMK_raw16}", firstrow clear
tostring Pas_kontakt_nr, replace format(%18.0f)
tempfile amk16
save `amk16'

import excel "${AMK_raw21}", firstrow clear
tostring Pas_kontakt_nr, replace format(%18.0f)
append using `amk16', generate(uttrekk)

label define uttrekk 0 "2021-2025" 1 "2016-2020", replace
label values uttrekk uttrekk
label variable uttrekk "Raw data extract"

* Unik identifikator for hver rad i rådatauttrekket, i filrekkefølge.
* Dette er ikke en ID for et unikt tiltak eller ressursoppdrag.
generate long tiltak_row_id = _n
label variable tiltak_row_id "Unique original row in the raw data extract"

* Ingen hendelse finnes i begge uttrekkene.
bysort Hend_nr (uttrekk): assert uttrekk[1] == uttrekk[_N] if !missing(Hend_nr)

*------------------------------------------------------------------
* 2. TEKST, MANGLENDE VERDIER OG TIDSPUNKT
*------------------------------------------------------------------

ds, has(type string)
foreach v of varlist `r(varlist)' {
    replace `v' = ustrlower(ustrtrim(`v'))
    replace `v' = "" if inlist(`v', "-", ".")
    replace `v' = ustrregexra(`v', "\s+", " ")
}

* Hente- og leveringstid som Stata-datetime.
foreach v in Oppd_ank_hentested_tid Oppd_ank_levsted_tid {
    capture confirm string variable `v'
    if _rc == 0 {
        local lbl : variable label `v'
        generate double tid_tmp = clock(`v', "DMYhms")
        assert !missing(tid_tmp) if !missing(`v')
        drop `v'
        rename tid_tmp `v'
        label variable `v' "`lbl'"
    }
    format `v' %tc
}

confirm numeric variable Hend_opprettet_tid Oppd_ank_hentested_tid Oppd_ank_levsted_tid
format Hend_opprettet_tid %tc

* Hendelsesvariabler er konstante innen hendelse.
foreach v in Hend_type Hend_kommune Hend_gr_sted Hend_hastegrad Hend_opprettet_tid {
    bysort Hend_nr (`v'): assert `v'[1] == `v'[_N]
}

*------------------------------------------------------------------
* 3. INNRINGER PER HENDELSE
*------------------------------------------------------------------
* Samles før rader uten PID og ekstra innringerrader fjernes.
* Multiple gjelder flere ulike kategorier i samme hendelse.

generate str40 innringer_gr_row = "Other/unknown"
replace innringer_gr_row = "Physician" if Henv_innringer_type == "lege"
replace innringer_gr_row = "Other healthcare personnel" if ///
    inlist(Henv_innringer_type, "helsepersonell", "ambulansepersonell", ///
    "ambulansepersonellold")
replace innringer_gr_row = "Patient, relative or bystander" if ///
    inlist(Henv_innringer_type, "pasient", "publikum", "pårørende")
replace innringer_gr_row = "Local out-of-hours call centre" if ///
    inlist(Henv_innringer_type, "lv-sentral", "lvs m innringer")

* Antall ulike registrerte typer og kategorier per hendelse.
egen byte tag_type = tag(Hend_nr Henv_innringer_type) if Henv_innringer_type != ""
egen byte tag_gr   = tag(Hend_nr innringer_gr_row)    if Henv_innringer_type != ""
bysort Hend_nr: egen long antall_innringertyper   = total(tag_type)
bysort Hend_nr: egen byte antall_innringergrupper = total(tag_gr)

* Lege og legevaktsentral blant innringerne i hendelsen.
bysort Hend_nr: egen byte innringer_lege     = max(Henv_innringer_type == "lege")
bysort Hend_nr: egen byte innringer_lvsentral = max(Henv_innringer_type == "lv-sentral")
label variable innringer_lege      "Physician among initiators in event"
label variable innringer_lvsentral "OOH call centre among initiators in event"

* Tomme typer sorteres først, så siste rad har registrert type.
bysort Hend_nr (Henv_innringer_type): generate str40 Henv_innringer_group = ///
    cond(antall_innringergrupper == 0, "Other/unknown", ///
    cond(antall_innringergrupper > 1, "Multiple", innringer_gr_row[_N]))

* Én råtype vises direkte; flere råtyper vises som kategori eller Multiple.
bysort Hend_nr (Henv_innringer_type): generate strL Henv_innringer = ///
    cond(antall_innringertyper == 1, Henv_innringer_type[_N], ///
    cond(antall_innringertyper > 1, Henv_innringer_group, ""))
compress Henv_innringer

drop innringer_gr_row tag_type tag_gr

label variable Henv_innringer          "Initiator of contact; Multiple if multiple categories in event"
label variable Henv_innringer_group    "Initiator of contact, category"
label variable antall_innringertyper   "Number of unique initiator types in event"
label variable antall_innringergrupper "Number of unique initiator categories in event"

assert inlist(Henv_innringer_group, "Physician", "Other healthcare personnel", ///
    "Patient, relative or bystander", "Local out-of-hours call centre", ///
    "Other/unknown", "Multiple")
assert Henv_innringer == "Multiple" if antall_innringergrupper > 1

*------------------------------------------------------------------
* 4. PID
*------------------------------------------------------------------
* 0 er ugyldig PID.

confirm string variable Pasient_k
replace Pasient_k = "" if Pasient_k == "0"
rename Pasient_k PID

*------------------------------------------------------------------
* 5. EKSKLUSJONER PÅ HENDELSESNIVÅ
*------------------------------------------------------------------
* Hendelsestype og kommune er konstante innen hendelse, så hele
* hendelser ekskluderes. tag_flow markerer én rad per hendelse.

assert !missing(Hend_nr)
egen byte tag_flow = tag(Hend_nr)
quietly count if tag_flow
local N_raw_events = r(N)

*------------------------------------------------------------------
* 5.1 HENDELSESTYPE
*------------------------------------------------------------------

generate byte exclude_type = 0
local i 0
foreach type in makuleres øvelse feilringing "falsk melding" ///
    mtu-feil "teknisk feilringing" {
    local ++i
    replace exclude_type = `i' if Hend_type == "`type'"
    quietly count if tag_flow & exclude_type == `i'
    local N_type`i' = r(N)
}

quietly count if tag_flow & exclude_type > 0
local N_excluded_type = r(N)

drop if exclude_type > 0
drop exclude_type
local N_after_type = `N_raw_events' - `N_excluded_type'

*------------------------------------------------------------------
* 5.2 KOMMUNE I AMK TRONDHEIMS OPPTAKSOMRÅDE
*------------------------------------------------------------------
* Kommuner før og etter sammenslåinger grupperes sammen.

replace Hend_kommune = "" if Hend_kommune == "ukjent kommune"

generate str20 Hend_kommune_group = ""
replace Hend_kommune_group = "Trondheim" if ///
    inlist(Hend_kommune, "trondheim", "klæbu")
replace Hend_kommune_group = "Orkland" if ///
    inlist(Hend_kommune, "orkland", "orkdal", "meldal", "snillfjord", "agdenes")
replace Hend_kommune_group = "Ørland" if ///
    inlist(Hend_kommune, "ørland", "bjugn")
replace Hend_kommune_group = "Indre Fosen" if ///
    inlist(Hend_kommune, "indre fosen", "rissa")
replace Hend_kommune_group = ustrtitle(Hend_kommune) if ///
    inlist(Hend_kommune, "melhus", "skaun", "malvik", "frøya", "rennebu", "holtålen")
replace Hend_kommune_group = ustrtitle(Hend_kommune) if ///
    inlist(Hend_kommune, "oppdal", "røros", "selbu", "tydal", "hitra", ///
    "rindal", "åfjord", "heim")
replace Hend_kommune_group = "Os" if ///
    inlist(Hend_kommune, "os", "os (hedmark)")
replace Hend_kommune_group = "Midtre Gauldal" if ///
    Hend_kommune == "midtre gauldal"
replace Hend_kommune_group = "Other" if ///
    Hend_kommune_group == "" & Hend_kommune != ""

label variable Hend_kommune_group "Municipality of EMCC event"

quietly count if tag_flow & Hend_kommune == ""
local N_missing_kommune = r(N)
quietly count if tag_flow & Hend_kommune_group == "Other"
local N_outside_kommune = r(N)

drop if Hend_kommune == "" | Hend_kommune_group == "Other"

local N_excluded_kommune = `N_missing_kommune' + `N_outside_kommune'
quietly count if tag_flow
local N_before_PID = r(N)
assert `N_before_PID' == `N_after_type' - `N_excluded_kommune'

*------------------------------------------------------------------
* 5.3 HENDELSER UTEN GYLDIG PID
*------------------------------------------------------------------

bysort Hend_nr: egen byte event_has_PID = max(!missing(PID))
quietly count if tag_flow & !event_has_PID
local N_excluded_PID = r(N)

drop if !event_has_PID

quietly count if tag_flow
local N_final_events = r(N)
assert `N_before_PID' == `N_excluded_PID' + `N_final_events'

drop tag_flow event_has_PID

*------------------------------------------------------------------
* 6. PASIENTKONTAKTER
*------------------------------------------------------------------
* Én AMK-kontakt er én pasient i én AMK-hendelse.

drop if missing(PID)

egen long AMK_contact = group(Hend_nr PID)
label variable AMK_contact "Unique combination of event number and PID"

*------------------------------------------------------------------
* 7. DUPLIKATE TILTAKSRADER OG INDEKSGRUPPER
*------------------------------------------------------------------
* Rader som er like i alle andre variabler enn rå innringertype,
* rådatakontaktnummer og indeksgruppe, er samme tiltak.
* Unike indeksnumre og tekster samles med " og " før ekstraradene
* fjernes. Rader uten Tiltak_nr eller Tiltak beholdes.

capture confirm numeric variable Pas_indeksgruppe_gruppe_nummer
if _rc == 0 {
    tostring Pas_indeksgruppe_gruppe_nummer, replace format(%18.0f)
    replace Pas_indeksgruppe_gruppe_nummer = "" if Pas_indeksgruppe_gruppe_nummer == "."
}
confirm string variable Pas_indeksgruppe_gruppe_tekst

ds tiltak_row_id Henv_innringer_type Pas_kontakt_nr pas_kontakt_pk ///
    Pas_indeksgruppe_gruppe_nummer Pas_indeksgruppe_gruppe_tekst, not
local sammenlign `r(varlist)'

local N_rows = _N

tempvar gruppe dup har_dup sortnr tag samlet

bysort `sammenlign' (tiltak_row_id): generate long `gruppe' = tiltak_row_id[1]
bysort `gruppe' (tiltak_row_id): generate byte `dup' = ///
    _n > 1 & !missing(Tiltak_nr) & !missing(Tiltak)
bysort `gruppe': egen byte `har_dup' = max(`dup')

* Indeksverdier sorteres etter numerisk indeksnummer.
generate double `sortnr' = real(Pas_indeksgruppe_gruppe_nummer)

foreach v in Pas_indeksgruppe_gruppe_nummer Pas_indeksgruppe_gruppe_tekst {
    recast strL `v'
    egen byte `tag' = tag(`gruppe' `v') if `har_dup' & `v' != ""
    sort `gruppe' `sortnr' `v' tiltak_row_id
    by `gruppe': generate strL `samlet' = `v' if `tag' == 1
    by `gruppe': replace `samlet' = cond(`samlet'[_n-1] == "", `samlet', ///
        cond(`samlet' == "", `samlet'[_n-1], `samlet'[_n-1] + " og " + `samlet')) ///
        if _n > 1
    by `gruppe': replace `v' = `samlet'[_N] if `har_dup'
    drop `tag' `samlet'
}

drop if `dup'
drop `gruppe' `dup' `har_dup' `sortnr'
compress Pas_indeksgruppe_gruppe_nummer Pas_indeksgruppe_gruppe_tekst

display as text "Duplikate tiltaksrader fjernet: " as result %12.0f `N_rows' - _N

isid tiltak_row_id

*------------------------------------------------------------------
* 8. PASIENT- OG HENDELSESVARIABLER
*------------------------------------------------------------------

* Alder og år.
rename Pas_alder age
destring age, replace
label variable age "Age, years"

generate byte age_group = irecode(age, 17, 66, 79) + 1 if age >= 0 & !missing(age)
label define age_group 1 "0-17 years" 2 "18-66 years" 3 "67-79 years" 4 "80+ years", replace
label values age_group age_group
label variable age_group "Age group"

generate int year = year(dofc(Hend_opprettet_tid))
label variable year "Calendar year"

* Kjønn.
generate byte sex = 1 if Pas_Kjønn == "k"
replace sex = 2 if Pas_Kjønn == "m"
label define sex 1 "Female" 2 "Male", replace
label values sex sex
label variable sex "Sex"
drop Pas_Kjønn

* Responsprioritet.
rename Hend_hastegrad Response_priority
replace Response_priority = "Red"    if Response_priority == "a"
replace Response_priority = "Yellow" if Response_priority == "h"
replace Response_priority = "Green"  if Response_priority == "v"
label variable Response_priority "EMCC contact response priority"

* Hendelsessted.
generate str50 Hend_gr_sted_group = ""
replace Hend_gr_sted_group = "Home or private address" if ///
    Hend_gr_sted == "hjem/privat adr."
replace Hend_gr_sted_group = "GP office or out-of-hours service" if ///
    Hend_gr_sted == "lege/legevakt"
replace Hend_gr_sted_group = "Public place" if ///
    Hend_gr_sted == "offentlig sted"
replace Hend_gr_sted_group = "Hospital" if ///
    Hend_gr_sted == "sykehus"
replace Hend_gr_sted_group = "Nursing home" if ///
    Hend_gr_sted == "sykehjem"
replace Hend_gr_sted_group = "Other institution" if ///
    Hend_gr_sted == "annen institusjon"
replace Hend_gr_sted_group = "Other/unknown" if ///
    Hend_gr_sted_group == "" & Hend_gr_sted != ""
label variable Hend_gr_sted_group "Location of EMCC event"

* Hendelsestype med engelske navn; ulykker slås sammen.
clonevar Hend_type_group = Hend_type
replace Hend_type_group = "Sickness" if Hend_type == "sykdom"
replace Hend_type_group = "Ambulance required to a GP office or specialist outpatient clinic" if ///
    Hend_type == "amb. til lege/poliklinikk"
replace Hend_type_group = "Hospital referral" if Hend_type == "formidling sykehusinnl."
replace Hend_type_group = "Transportation home" if Hend_type == "hjemkjøring"
replace Hend_type_group = "Transfer between health facilities" if Hend_type == "overføring"
replace Hend_type_group = "Traffic accident or other accident" if ///
    inlist(Hend_type, "trafikkulykke", "annen ulykke")
replace Hend_type_group = "Intoxication" if Hend_type == "rus"
replace Hend_type_group = "Psychiatric or psychosocial" if Hend_type == "psykiatri/psykososialt"
replace Hend_type_group = "Other request" if Hend_type == "annen bestilling"
label variable Hend_type_group "Type of EMCC event"

*------------------------------------------------------------------
* 9. LEVERINGSSTED OG LEGEVAKT
*------------------------------------------------------------------

generate byte lev_ukjent = inlist(Tiltak_lev_sted, "", "ukjent", "ukjent/udefinert sted")
label variable lev_ukjent "Delivery destination text missing or unknown on action row"

* Sykehus som leveringssted. Gruppen «sykehus» uten St. Olav eller
* Orkdal i teksten gir kode 3, også når teksten mangler.
generate byte lev_hospital = 0
replace lev_hospital = 1 if ustrregexm(Tiltak_lev_sted, "st[.]? *olav")
replace lev_hospital = 2 if ustrregexm(Tiltak_lev_sted, ///
    "orkdal s(y|ju)kehu|orkanger s(y|ju)kehus|akuttmottak\w* orkdal") | ///
    inlist(Tiltak_lev_sted, "orkdak sykehus", "ordal sykehus", "orkadal sykehus")
replace lev_hospital = 3 if lev_hospital == 0 & ///
    ustrregexm(Tiltak_lev_sted_gr, "s(y|ju)kehus")
label define lev_hospital 0 "Not hospital" 1 "St. Olav's hospital" ///
    2 "Orkdal hospital" 3 "Other or unspecified hospital", replace
label values lev_hospital lev_hospital
label variable lev_hospital "Hospital recorded as delivery destination on action row"

* Lege eller legevakt som sted, for levering og via: gruppen
* «lege/legevakt», eller tom gruppe med lege, legevakt eller kjent
* forkortelse i teksten, uten sykehus, røntgen, gastro, tannlege,
* sykehjem eller akuttmottak.
local lv_tekst "leg(e|s)|\b(lv|lvs|lk|ls|lg)\b|medisyd|din doktor|medisinske"
local ikke_lv  "rtg|s(y|ju)kehus|st\.? ?olav|gastro|tannlege|sykehjem|akutt|mott"
generate byte lev_LV = Tiltak_lev_sted_gr == "lege/legevakt" | ///
    (Tiltak_lev_sted_gr == "" & ustrregexm(Tiltak_lev_sted, "`lv_tekst'") & ///
     !ustrregexm(Tiltak_lev_sted, "`ikke_lv'"))
label variable lev_LV "GP office or OOH service recorded as destination on action row"

* Transport via lege eller legevakt.
generate byte via_lv_row = Tiltak == "via" & lev_LV
label variable via_lv_row "Transport via GP office or OOH service on action row"

* Hendelsessted hos lege eller legevakt.
generate byte hend_LV = Hend_gr_sted == "lege/legevakt"
label variable hend_LV "Event location GP or OOH service"

* Skademottak og Bevegelsessenteret ved St. Olavs hospital som leveringssted.
generate byte lev_skademottak = ustrregexm(Tiltak_lev_sted, "skademottak|skadepol|bevegelse")
label variable lev_skademottak "Orthopaedic injury unit at St. Olav's hospital recorded as destination on action row"

*------------------------------------------------------------------
* 10. TRANSPORTRESSURS: STATUS 0, 1 OG 2
*------------------------------------------------------------------
* 0 = Registrert ressurs med avbruddskode, omdisponering,
*     omdirigering eller avbrudd før enheten kom frem, eller uten
*     kriterier for 1 eller 2.
* 1 = Gyldig ankomsttid på hentestedet og eventuell gyldig
*     leveringstid, uten status 2.
* 2 = Registrert leveringssted (tekst eller leveringsgruppe, også
*     «ukjent») og gyldig tidsrekkefølge for transport. Oppmøte og
*     retur uten pasient gir ikke status 2.
* . = Ingen transportressurs på raden.
* Avbrudd har forrang foran oppmøte og transport.
*------------------------------------------------------------------

* Innmelding: ambulanse eller luftambulanse fra utenfor opptaksområdet
* som tar oppdrag i området. Telles som vanlig ressurs.
replace Tiltak = "ambulanse" if Tiltak == "innmelding ambulanse"
replace Tiltak = "ambulansehelikopter" if ///
    inlist(Tiltak, "innmelding luftambulanse", "luftambulanse")

* Tidsrekkefølge.
generate byte oppmote_tid_ok = ///
    !missing(Hend_opprettet_tid, Oppd_ank_hentested_tid) & ///
    Oppd_ank_hentested_tid >= Hend_opprettet_tid
label variable oppmote_tid_ok "Valid pickup arrival time order"

generate byte lev_tid_ok = ///
    !missing(Hend_opprettet_tid, Oppd_ank_levsted_tid) & ///
    Oppd_ank_levsted_tid > Hend_opprettet_tid & ///
    (missing(Oppd_ank_hentested_tid) | ///
     (oppmote_tid_ok & Oppd_ank_levsted_tid > Oppd_ank_hentested_tid))
label variable lev_tid_ok "Valid delivery time order (event creation, pickup arrival, delivery)"

* Oppmøte, retur, avbrudd og registrert leveringssted.
confirm string variable Oppd_avbrutt_kode_navn

generate byte res_retur_row   = ustrpos(Tiltak_lev_sted_gr, "retur uten pasient") > 0
generate byte res_oppmote_row = inlist(Tiltak_lev_sted, "oppmøte", "oppmøte?")

generate byte res_ikke_fremme_row = Oppd_avbrutt_kode_navn != "" | ///
    ustrregexm(Tiltak_lev_sted, "omdisponert|omdirigert|avbrutt før enhet fremme")
label variable res_ikke_fremme_row ///
    "Cancellation code, reassignment, redirection or cancellation before arrival"

* Registrert leveringssted: tekst eller leveringsgruppe er fylt ut.
generate byte res_kjent_levsted_row = Tiltak_lev_sted != "" | Tiltak_lev_sted_gr != ""

generate byte res_annen_tiltak = ///
    inlist(Tiltak, "innmelding annen transp", "innmelding annen transport")

* Ressurstype.
generate byte res_type_row = 0
replace res_type_row = 1  if Tiltak == "ambulanse"
replace res_type_row = 2  if Tiltak == "ambulansebåt"
replace res_type_row = 3  if Tiltak == "ambulansehelikopter"
replace res_type_row = 4  if Tiltak == "redn.helikopter"
replace res_type_row = 5  if Tiltak == "syketransport"
replace res_type_row = 11 if res_annen_tiltak

label define res_type_lbl ///
    0 "Ingen registrert transportressurs" ///
    1 "Ambulanse" ///
    2 "Ambulansebåt" ///
    3 "Ambulansehelikopter" ///
    4 "Redningshelikopter" ///
    5 "Syketransport" ///
    11 "Annen transport", replace
label values res_type_row res_type_lbl
label variable res_type_row "Transport resource type on action row"

* Ressursstatus. Samme kriterier gjelder alle ressurstyper.
generate byte res_status_row = 0 if res_type_row > 0
replace res_status_row = 1 if res_type_row > 0 & !res_ikke_fremme_row & ///
    oppmote_tid_ok & (missing(Oppd_ank_levsted_tid) | lev_tid_ok)
replace res_status_row = 2 if res_type_row > 0 & !res_ikke_fremme_row & ///
    !res_retur_row & !res_oppmote_row & lev_tid_ok & res_kjent_levsted_row

label define ressurstrinn ///
    0 "Registered only" ///
    1 "Probable attendance without documented transport" ///
    2 "Probable transport", replace
label values res_status_row ressurstrinn
label variable res_status_row "Transport resource status (0/1/2) on action row"

assert missing(res_status_row) if res_type_row == 0
assert inlist(res_status_row, 0, 1, 2) if res_type_row > 0

* Status per ressurstype på tiltaksraden.
local transporttyper amb båt LA SR syk annen
local koder 1 2 3 4 5 11

forvalues i = 1/6 {
    local p : word `i' of `transporttyper'
    local k : word `i' of `koder'
    local navn : label res_type_lbl `k'
    generate byte `p'_row = res_status_row if res_type_row == `k'
    label values `p'_row ressurstrinn
    label variable `p'_row "`navn': resource status (0/1/2)"
}

*------------------------------------------------------------------
* 11. LEGEVAKTSLEGE OG LEGEKONFERANSE
*------------------------------------------------------------------
* LV-legetiltak: Tiltak er lv-lege, lv-oppmøte eller lv-stasjonær lege.
* Generisk konferanse: Tiltak == "konferanse" (brukt til 2020). Hvilken
* lege det gjelder står bare i Tiltak_lev_sted.
* Konferanse med lege i primærhelsetjenesten: LV-legetiltak med
* konferanse i Tiltak_lev_sted, Tiltak == "konferanse lv-lege", eller
* generisk konferanse med lege i primærhelsetjenesten i Tiltak_lev_sted.
* Konferanse med spesialist: øvrige spesifikke konferansetiltak, eller
* generisk konferanse med annen tekst i Tiltak_lev_sted. Generisk
* konferanse uten tekst, med legevaktsentral eller med lege av ukjent
* type (lio, kav) klassifiseres ikke. Tekst om at legen ikke svarte
* gir ingen konferanse.
*------------------------------------------------------------------

local lv_tiltak  `""lv-lege", "lv-oppmøte", "lv-stasjonær lege""'
local konf_tekst "\b(konferanse|konf)\b"
local avslag     "\bikke\s+(svar|tid|mulighet)|\bopptatt\b"

* LV-lege med antatt utrykning krever gyldig ankomsttid på hentestedet.
generate byte lv_lege_row = ///
    inlist(Tiltak, `lv_tiltak') & oppmote_tid_ok & ///
    !ustrregexm(Tiltak_lev_sted, "`konf_tekst'") & ///
    !ustrregexm(Tiltak_lev_sted, ///
    "\brykk\w*\s+ikke\s+ut\b|\bopptatt\w*|\bikke\s+svar\w*|" + ///
    "\bsvar\w*\s+ikke\b|\bavvis\w*|\bavvent\w*|" + ///
    "\b(avbrutt|avbryt|avbrøt|avbrudd)\w*")
label variable lv_lege_row "Out-of-hours physician: assumed attendance on action row"

* Generisk konferanse der Tiltak_lev_sted nevner lege i
* primærhelsetjenesten: legevakt, fastlege, tilsyns- og sykehjemslege,
* kommunelege, lokal, kjørende eller ambulerende lege, legebil,
* amb/lege, eller (vakt)lege med kommunenavn fra opptaksområdet
* (seksjon 5.2) uten sykehus.
local primaer "\blv(\b|lege)|legevakt(?!sentral)|fastlege|tilsynslege|sykehjemslege|kommunelege|lokal ?lege|legebil|(kjørende|ambulerende) lege|\bamb ?/ ?lege"
local kommune "trondheim|klæbu|orkland|orkdal|meldal|snillfjord|agdenes|ørland|bjugn|indre fosen|rissa|melhus|skaun|malvik|frøya|rennebu|holtålen|oppdal|røros|selbu|tydal|hitra|rindal|åfjord|heim|os|midtre gauldal"
local ikke_klass "\blvs\b|legevaktsentral|\blio|\bkav|^lege$|jordmor|føden|giftinfo"

generate byte konf_primaer = Tiltak == "konferanse" & ///
    (ustrregexm(Tiltak_lev_sted, "`primaer'") | ///
     (ustrregexm(Tiltak_lev_sted, "\b(vakt)?lege\b") & ///
      ustrregexm(Tiltak_lev_sted, "\b(`kommune')\b") & ///
      !ustrregexm(Tiltak_lev_sted, "s(y|ju)kehus")))

generate byte lege_konf_row = ///
    ((inlist(Tiltak, `lv_tiltak') & ustrregexm(Tiltak_lev_sted, "`konf_tekst'")) | ///
     Tiltak == "konferanse lv-lege" | konf_primaer) & ///
    !ustrregexm(Tiltak_lev_sted, "`avslag'")
label variable lege_konf_row "Consultation with primary care physician on action row"

generate byte spes_konf_row = ///
    ((ustrregexm(Tiltak, "konferans|\bkonf\b") & ///
      !inlist(Tiltak, "konferanse", "konferanse lv-lege")) | ///
     (Tiltak == "konferanse" & Tiltak_lev_sted != "" & !konf_primaer & ///
      !ustrregexm(Tiltak_lev_sted, "`ikke_klass'"))) & ///
    !ustrregexm(Tiltak_lev_sted, "`avslag'")
label variable spes_konf_row "Consultation with specialist on action row"

drop konf_primaer
assert !(lv_lege_row & lege_konf_row)
assert !(lege_konf_row & spes_konf_row)

*------------------------------------------------------------------
* 12. BEHOLD RELEVANTE TILTAK
*------------------------------------------------------------------
* Beholder transportressurser, kvalifiserte LV-legetiltak,
* legekonferanser og via legevakt. Kontakter uten slike tiltak
* beholdes med én rad og Tiltak = "none".

generate byte wanted = !missing(res_status_row) | lv_lege_row | ///
    lege_konf_row | spes_konf_row | via_lv_row

bysort AMK_contact (tiltak_row_id): egen byte has_wanted = max(wanted)
bysort AMK_contact (tiltak_row_id): keep if wanted | (!has_wanted & _n == 1)

replace Tiltak = "none" if !has_wanted
drop wanted has_wanted

isid tiltak_row_id

*------------------------------------------------------------------
* 13. RESSURSVARIABLER PER PASIENTKONTAKT
*------------------------------------------------------------------
* Tiltakene er knyttet til den enkelte pasientkontakten.

* Antall registrerte bilambulanserader i kontakten.
* Dette er ikke nødvendigvis antall ulike ambulanser.
bysort AMK_contact: egen long ambulanse_antall = total(!missing(amb_row))
label variable ambulanse_antall "Number of recorded road ambulance rows in contact"

* Høyeste ressursstatus per ressurstype. Manglende betyr ikke registrert.
foreach p of local transporttyper {
    bysort AMK_contact: egen byte `p' = max(`p'_row)
    label values `p' ressurstrinn
    label variable `p' "Highest resource status in contact: `p'"
}

assert (ambulanse_antall > 0) == !missing(amb)

* Legevaktslege, legekonferanse og via legevakt.
foreach v in lv_lege lege_konf spes_konf via_lv {
    bysort AMK_contact: egen byte `v' = max(`v'_row)
}

* EMS-transport (status 2) til skademottaket eller Bevegelsessenteret.
bysort AMK_contact: egen byte skademottak = ///
    max(inrange(res_type_row, 1, 5) & res_status_row == 2 & lev_skademottak)
label variable skademottak "EMS transport to the orthopaedic injury unit at St. Olav's hospital in contact"

label variable lv_lege   "At least one out-of-hours physician with assumed attendance in contact"
label variable lege_konf "At least one consultation with primary care physician in contact"
label variable spes_konf "At least one consultation with specialist in contact"
label variable via_lv    "At least one transport via GP office or OOH service in contact"

*------------------------------------------------------------------
* 14. ANTALL PASIENTER PER HENDELSE
*------------------------------------------------------------------

egen byte tag_contact = tag(AMK_contact)
bysort Hend_nr: egen long patients_in_event = total(tag_contact)
drop tag_contact
label variable patients_in_event "Number of kept patient contacts in the EMCC event"

*------------------------------------------------------------------
* 15. FLYTSKJEMA OG LAGRING
*------------------------------------------------------------------

egen byte tag_event   = tag(Hend_nr)
egen byte tag_contact = tag(AMK_contact)
quietly count if tag_event
assert r(N) == `N_final_events'
quietly count if tag_contact
local N_final_contacts = r(N)
drop tag_event tag_contact

display as text _newline "========================================================"
display as text "FLOWCHART: EMCC EVENTS 2016-2025"
display as text "========================================================"
display as text "EMCC events:                          " as result %12.0fc `N_raw_events'
display as text "Excluded: event type:                 " as result %12.0fc `N_excluded_type'
display as text "  Incorrect registration:             " as result %12.0fc `N_type1'
display as text "  Exercise:                           " as result %12.0fc `N_type2'
display as text "  MTU error:                          " as result %12.0fc `N_type5'
display as text "  False event:                        " as result %12.0fc `N_type4'
display as text "  Misdial:                            " as result %12.0fc `N_type3' + `N_type6'
display as text "After event-type exclusions:          " as result %12.0fc `N_after_type'
display as text "Excluded: municipality of event:      " as result %12.0fc `N_excluded_kommune'
display as text "  Outside catchment area:             " as result %12.0fc `N_outside_kommune'
display as text "  Missing municipality:               " as result %12.0fc `N_missing_kommune'
display as text "After municipality exclusions:        " as result %12.0fc `N_before_PID'
display as text "Excluded: missing PID:                " as result %12.0fc `N_excluded_PID'
display as text "Eligible EMCC events:                 " as result %12.0fc `N_final_events'
display as text "Eligible EMCC contacts:               " as result %12.0fc `N_final_contacts'
display as text "========================================================"

isid tiltak_row_id
sort Hend_nr AMK_contact tiltak_row_id
compress

save "${AMK_clean}", replace