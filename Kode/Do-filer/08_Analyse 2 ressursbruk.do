*------------------------------------------------------------------
* 08 ANALYSE 2: RESSURSBRUK OG TRANSPORTFORLØP
*------------------------------------------------------------------
* Kontakter med EMS-respons fulgt av ED-besøk, klassifisert i 04.
* 1. Grunnlag: respons, transport og oppmøte per ressurstype.
* 2. Tabell 3: ressursbruk og spesialistkonferanse etter tidsperiode,
*    samlet og per sykehus (Additional file 4).
* 3. ED-besøk etter forløp og siste ressurstype (Additional file 6).
* Forløp og legeinvolvering er definert i 04.
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

local tabellfil "${AMK_output}/Analyse_2_Table3.xlsx"
local forkort "ED = emergency department, EMCC = emergency medical communication centre, EMS = emergency medical services, GP = general practitioner, OOH = out-of-hours."

*------------------------------------------------------------------
* 1. GRUNNLAG PER KONTAKT
*------------------------------------------------------------------

* Antall bilambulanserader med status 1 eller 2 per kontakt.
use AMK_contact res_type_row res_status_row using "${AMK_transport_rows}", clear
generate byte amb_resp_row = res_type_row == 1 & inlist(res_status_row, 1, 2)
collapse (sum) n_amb_resp = amb_resp_row, by(AMK_contact)
tempfile n_amb
save `n_amb'

use "${AMK_transport_contacts}", clear
isid AMK_contact
assert rk_EMS_respons == 1 & ED_link == 1
assert inrange(year, 2016, 2025)
assert inlist(linked_ED_hospital, "Trondheim", "Orkdal")

merge 1:1 AMK_contact using `n_amb', assert(match) nogenerate
merge 1:1 AMK_contact using "${AMK_contacts}", keepusing(patients_in_event) ///
    assert(match using) keep(match) nogenerate

generate byte periode = 1 + (year >= 2020) + (year >= 2023)

* Respons (status 1 eller 2), transport (2) og oppmøte uten transport (1).
local typer amb syk luft redn bat
foreach r of local typer {
    generate byte resp_`r'  = inlist(rk_`r'_status, 1, 2)
    generate byte trans_`r' = rk_`r'_status == 2
    generate byte opp_`r'   = rk_`r'_status == 1
}
assert resp_bat == 0

generate byte ems_trans = rk_EMS_transport
generate byte kun_opp   = rk_forlop_EMS == 3
assert kun_opp == !ems_trans

* To eller flere bilambulanser, bare i hendelser med én pasient.
generate byte amb2 = n_amb_resp >= 2 & patients_in_event == 1

* Antall ressurstyper og vanlige kombinasjoner.
egen byte n_typer = rowtotal(resp_amb resp_syk resp_luft resp_redn resp_bat)
assert n_typer >= 1
generate byte typer1     = n_typer == 1
generate byte typer2     = n_typer >= 2
generate byte komb_la    = n_typer == 2 & resp_amb & resp_luft
generate byte komb_sar   = n_typer == 2 & resp_amb & resp_redn
generate byte komb_annet = typer2 & !komb_la & !komb_sar
assert inlist(rk_spes_konf, 0, 1)

* Kontakter i hendelser med flere pasienter.
quietly count if patients_in_event > 1
local N_flere_pas = r(N)
local pct_flere_pas = strtrim(string(100 * `N_flere_pas' / _N, "%4.1f"))
display as text "Kontakter i hendelser med flere pasienter: " as result ///
    "`N_flere_pas' (`pct_flere_pas'%)"

*------------------------------------------------------------------
* 2. TABELL 3: RESSURSBRUK ETTER TIDSPERIODE OG SYKEHUS
*------------------------------------------------------------------
* Rader: innrykk|variabel|tekst. Variabel "-" gir overskriftsrad.
* Kolonner: fire perioder ganger tre sykehusgrupper.

local r1  "0|-|EMS transport, n (%)"
local r2  "1|ems_trans|Probable EMS transport"
local r3  "1|kun_opp|Non-conveyance (attendance only)"
local r4  "0|-|Resource type, n (%) (a)"
local r5  "1|resp_amb|Ground ambulance"
local r6  "2|trans_amb|Probable transport"
local r7  "2|opp_amb|Attendance without transport"
local r8  "2|amb2|Two or more ground ambulances (b)"
local r9  "1|resp_syk|Patient transport service (c)"
local r10 "2|trans_syk|Probable transport"
local r11 "2|opp_syk|Attendance without transport"
local r12 "1|resp_luft|Air ambulance"
local r13 "2|trans_luft|Probable transport"
local r14 "2|opp_luft|Attendance without transport"
local r15 "1|resp_redn|Search and rescue helicopter"
local r16 "2|trans_redn|Probable transport"
local r17 "2|opp_redn|Attendance without transport"
local r18 "0|-|Number of resource types, n (%)"
local r19 "1|typer1|One"
local r20 "1|typer2|Two or more"
local r21 "2|komb_la|Ground and air ambulance"
local r22 "2|komb_sar|Ground ambulance and search and rescue helicopter"
local r23 "2|komb_annet|Other combinations"
local r24 "0|rk_spes_konf|Consultation with a hospital specialist, n (%) (d)"
local nrader 24

local sykehus Both Trondheim Orkdal

tempfile tabell3_data
tempname tp
postfile `tp' int rad str100 karakteristikk byte kolonne ///
    long antall long nevner using `tabell3_data'

forvalues p = 0/3 {
    forvalues h = 1/3 {
        local kol = 3 * `p' + `h'
        local sted : word `h' of `sykehus'
        local utvalg "(periode == `p' | `p' == 0)"
        if `h' > 1 local utvalg `"`utvalg' & linked_ED_hospital == "`sted'""'

        quietly count if `utvalg'
        local N = r(N)
        post `tp' (0) ("N") (`kol') (`N') (`N')

        forvalues i = 1/`nrader' {
            gettoken ind rest : r`i', parse("|")
            local rest = substr(`"`rest'"', 2, .)
            gettoken v rest : rest, parse("|")
            local tekst = substr(`"`rest'"', 2, .)
            local pre = substr("            ", 1, 3 * `ind')

            if "`v'" == "-" {
                post `tp' (`i') (`"`pre'`tekst'"') (`kol') (.) (.)
            }
            else {
                quietly count if `utvalg' & `v' == 1
                post `tp' (`i') (`"`pre'`tekst'"') (`kol') (r(N)) (`N')
            }
        }
    }
}
postclose `tp'

use `tabell3_data', clear
generate double p = 100 * antall / nevner
generate str24 celle = cond(missing(antall), "", ///
    cond(rad == 0, strtrim(string(antall, "%12.0fc")), ///
    strtrim(string(antall, "%12.0fc")) + " (" + ///
    cond(antall > 0 & p < 0.05, "<0.1", strtrim(string(p, "%5.1f"))) + ")"))
keep rad karakteristikk kolonne celle
reshape wide celle, i(rad karakteristikk) j(kolonne)
sort rad
drop rad

rename karakteristikk Characteristic
label variable Characteristic "Characteristic"

* Fotnoter.
local f1 "Percentages use all contacts in each time period as the denominator. EMS response: at least one ground ambulance, ambulance boat, air ambulance, search and rescue helicopter or patient transport service with probable attendance or transport. No ambulance boat had probable attendance or transport in these contacts."
local f2 "(a) A contact could involve more than one resource type, so counts by type may exceed the total. Attendance without transport: the type attended but did not transport the patient; another type may have done so."
local f3 "(b) Counted without multi-patient events (n = `=strtrim(string(`N_flere_pas', "%12.0fc"))'; `pct_flere_pas'%), since the EMCC records link all resources to every patient."
local f4 "(c) Patient transport services were rarely in use before 2020."
local f5 "(d) Consultation between the EMCC or EMS personnel and a hospital specialist, including trauma team leader and helicopter emergency medical service physician on call. Consultations with a primary care physician are not included."

* Ark 1: begge sykehus samlet.
preserve
    keep Characteristic celle1 celle4 celle7 celle10
    label variable celle1  "Total"
    label variable celle4  "2016–2019"
    label variable celle7  "2020–2022"
    label variable celle10 "2023–2025"
    export excel using "`tabellfil'", sheet("Table3") firstrow(varlabels) cell(A3) replace
restore

* Ark 2: Trondheim og Orkdal under felles overskrift per periode.
foreach kol in 2 5 8 11 {
    label variable celle`kol' "Trondheim"
    label variable celle`=`kol' + 1' "Orkdal"
}
export excel Characteristic celle2 celle3 celle5 celle6 celle8 celle9 celle11 celle12 ///
    using "`tabellfil'", sheet("Table3_sykehus", replace) cell(A4) firstrow(varlabels)

putexcel set "`tabellfil'", sheet("Table3_sykehus") modify open
putexcel B3 = ("Total") D3 = ("2016–2019") F3 = ("2020–2022") H3 = ("2023–2025")
foreach celler in B3:C3 D3:E3 F3:G3 H3:I3 {
    putexcel `celler', merge hcenter bold
}
putexcel save
putexcel clear

excel_tabell using "`tabellfil'", sheet("Table3") ///
    title("EMS resource use for EMS contacts followed by an ED visit, by time period") ///
    notes("`f1'" "`f2'" "`f3'" "`f4'" "`f5'" "`forkort'")

excel_tabell using "`tabellfil'", sheet("Table3_sykehus") start(4) ///
    title("Additional file 4. EMS resource use for EMS contacts followed by an ED visit, by time period and hospital") ///
    notes("`f1'" "`f2'" "`f3'" "`f4'" "`f5'" "`forkort'")

*------------------------------------------------------------------
* 3. ED-BESØK ETTER FORLØP OG SISTE RESSURSTYPE
*------------------------------------------------------------------
* Én rad per kategori. Kolonner: ankomstår og hele perioden.
* Blokker: totalt, Trondheim, Orkdal.
* v1 alle ED-besøk; v2 ikke koblet; v3 koblet; v4–v7 de fire forløpene.
* v8 siste levering til ED (rk_siste_ED), på tvers av forløp 1 og 2;
* v9–v12 deler v8 etter siste ressurstype.

use "${AMK_transport_contacts}", clear
isid AMK_contact
assert rk_EMS_respons == 1 & ED_link == 1
isid linked_ED_row
replace year = year(dofc(linked_ED_time))
assert inrange(year, 2016, 2025)

generate byte v3  = 1
forvalues g = 1/4 {
    generate byte v`=`g' + 3' = rk_forlop_EMS == `g'
}
generate byte v8  = rk_siste_ED
generate byte v9  = v8 & rk_siste_type == 1
generate byte v10 = v8 & rk_siste_type == 3
generate byte v11 = v8 & rk_siste_type == 4
generate byte v12 = v8 & rk_siste_type == 5
assert v3 == v4 + v5 + v6 + v7
assert v8 == v9 + v10 + v11 + v12
assert v8 if v4

local maal_amk v3 v4 v5 v6 v7 v8 v9 v10 v11 v12
collapse (sum) `maal_amk', by(year linked_ED_hospital)
rename linked_ED_hospital ED_hospital
tempfile amk
save `amk'

* Alle ED-besøk etter sykehus og ankomstår.
use year ED_hospital using "${AMK_ED_clean}", clear
keep if inrange(year, 2016, 2025)
assert inlist(ED_hospital, "Trondheim", "Orkdal")
contract year ED_hospital, freq(v1)
merge 1:1 year ED_hospital using `amk', assert(master match) nogenerate

foreach v of local maal_amk {
    replace `v' = 0 if missing(`v')
}
generate long v2 = v1 - v3
assert v2 >= 0
local maal v1 v2 `maal_amk'

* Begge sykehus per år, deretter hele perioden.
preserve
    collapse (sum) `maal', by(year)
    generate str12 ED_hospital = "Total"
    tempfile totalt
    save `totalt'
restore
append using `totalt'

preserve
    collapse (sum) `maal', by(ED_hospital)
    generate int year = 9999
    tempfile periode
    save `periode'
restore
append using `periode'

* Én rad per kategori. Prosent av alle ED-besøk i kolonnen.
reshape long v, i(ED_hospital year) j(rad)
bysort ED_hospital year: egen long nevner = total(cond(rad == 1, v, .))
generate double p = 100 * v / nevner
generate str24 celle = cond(rad == 1, strtrim(string(v, "%12.0fc")), ///
    strtrim(string(v, "%12.0fc")) + " (" + ///
    cond(v > 0 & p < 0.05, "<0.1", strtrim(string(p, "%5.1f"))) + ")")
keep ED_hospital year rad celle
reshape wide celle, i(ED_hospital rad) j(year)

* Overskriftsrad per sykehusblokk.
expand 2 if rad == 1, generate(hode)
replace rad = 0 if hode
foreach v of varlist celle* {
    replace `v' = "" if hode
}

local lab1  "All ED visits, n"
local lab2  "   Not linked to an EMS contact"
local lab3  "   Linked to an EMS contact"
local lab4  "      EMS transport to the ED without primary care physician involvement"
local lab5  "      EMS transport with primary care physician involvement"
local lab6  "      Non-conveyance"
local lab7  "      Other or unresolved pathway"
local lab8  "   Linked, last EMS delivery to the ED (a)"
local lab9  "      Ground ambulance"
local lab10 "      Air ambulance"
local lab11 "      Search and rescue helicopter"
local lab12 "      Patient transport service"

generate strL Category = upper(ED_hospital) if rad == 0
forvalues r = 1/12 {
    replace Category = "`lab`r''" if rad == `r'
}

generate byte blokk = cond(ED_hospital == "Total", 1, cond(ED_hospital == "Trondheim", 2, 3))
sort blokk rad
drop blokk hode ED_hospital rad

order Category celle2016-celle2025 celle9999
label variable Category  "ED visits, n (%)"
label variable celle9999 "2016–2025"
forvalues y = 2016/2025 {
    label variable celle`y' "`y'"
}

local fil "${AMK_output}/Supplementary_ED_visits_EMS_delivery.xlsx"
export excel using "`fil'", sheet("ED_visits_EMS") firstrow(varlabels) cell(A3) replace

excel_tabell using "`fil'", sheet("ED_visits_EMS") ///
    title("Additional file 6. ED visits linked to an EMS contact, by pathway, arrival year and hospital") ///
    notes("Percentages use all ED visits at the corresponding hospital and arrival year, including visits by patients from outside the EMCC catchment area." ///
        "Linked to an EMS contact: an EMCC contact with an EMS response within the 12 hours before ED arrival. Each ED visit was linked to at most one contact. The four pathways sum to the visits linked to an EMS contact." ///
        "(a) Linked visits where the last probable EMS delivery was to the ED, whatever the pathway: all visits with EMS transport to the ED without primary care physician involvement, and visits with primary care physician involvement where the last delivery was to the ED. Split by the resource type at the last delivery; the four resource rows sum to (a)." ///
        "`forkort'")
