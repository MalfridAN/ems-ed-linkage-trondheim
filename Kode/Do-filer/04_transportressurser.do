*------------------------------------------------------------------
* 04 TRANSPORTRESSURSER VED ED-KOBLEDE KONTAKTER
*------------------------------------------------------------------
* Klassifiserer ED-levering og siste sannsynlige transportressurs.
* Inndata: tiltaksrader etter ED-kobling (${AMK_resources}).
* Utdata:  tiltaksrader med klassifisering (${AMK_transport_rows}) og
*          én rad per ED-koblet kontakt (${AMK_transport_contacts}).
* Godkjent ED-levering defineres i Program/amk_ed_levering.ado.
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

* Felles tidsvindu for ED-levering og siste transportressurs.
local ED_vindu_min 60

*------------------------------------------------------------------
* 1. GODKJENT LEVERING VED KOBLET ED-SYKEHUS
*------------------------------------------------------------------

use "${AMK_resources}", clear
isid tiltak_row_id

foreach v in lev_ED_linked avvik_levering_ED_min ED_window_min {
    capture drop `v'
}

amk_ed_levering, edvindu(`ED_vindu_min')

keep if ED_link == 1

generate double ED_window_min = `ED_vindu_min'
label variable ED_window_min "ED time window, minutes"

assert !missing(AMK_contact, Hend_nr, PID, Hend_opprettet_tid)
foreach v in Hend_nr PID year linked_ED_time linked_ED_hospital {
    bysort AMK_contact (`v'): assert `v'[1] == `v'[_N]
}
assert inlist(linked_ED_hospital, "Trondheim", "Orkdal")

*------------------------------------------------------------------
* 2. LEVERING PÅ TILTAKSRADEN
*------------------------------------------------------------------
* rk_original_row = transportressurs med status 2.
* Sykehus (lev_hospital), lege/legevakt (lev_LV) og ukjent leveringssted
* (lev_ukjent) er definert i 01_AMK clean.

generate byte rk_type_row = res_type_row
label values rk_type_row res_type_lbl
generate byte rk_reg_row      = res_type_row > 0
generate byte rk_original_row = res_status_row == 2

* Ukjent sted: verken tekst eller kjent leveringsgruppe.
generate byte rk_sted_ukjent_row = lev_ukjent & ///
    inlist(Tiltak_lev_sted_gr, "", "ukjent/udefinert sted")
generate byte rk_sykehus_row = lev_ED_linked | lev_hospital > 0
generate byte rk_LV_row      = lev_LV

generate byte rk_sykehuslev_row = rk_original_row & rk_sykehus_row

* Levering til lege eller legevakt før ED-ankomst.
generate byte rk_LVlev_row = rk_original_row & inrange(res_type_row, 1, 5) & ///
    rk_LV_row & !rk_sykehus_row & ///
    !missing(avvik_levering_ED_min) & avvik_levering_ED_min > 0

generate byte rk_annet_sted_row = rk_original_row & !rk_sted_ukjent_row & ///
    !rk_sykehus_row & !rk_LV_row

generate byte rk_ukjent_tid_row = rk_original_row & rk_sted_ukjent_row & ///
    !rk_sykehus_row

*------------------------------------------------------------------
* 3. SISTE GYLDIGE LEVERING
*------------------------------------------------------------------
* Kandidat: status 2 og levering senest ED-vinduet etter ED-ankomst.
* Levering til lege eller legevakt må være før ED-ankomst.

generate byte rk_ED_stotte_row = lev_ED_linked

generate byte rk_for_sen_row = rk_original_row & ///
    !missing(avvik_levering_ED_min) & avvik_levering_ED_min < -`ED_vindu_min'

generate byte rk_kandidat_row = rk_original_row & ///
    !missing(avvik_levering_ED_min) & avvik_levering_ED_min >= -`ED_vindu_min' & ///
    (!rk_LV_row | rk_sykehus_row | rk_LVlev_row)

* Antall per kontakt.
foreach x in reg original for_sen {
    bysort AMK_contact: egen long rk_N_`x' = total(rk_`x'_row)
}

* Siste leveringstid blant kandidatene og radene med denne tiden.
bysort AMK_contact: egen double rk_siste_leveringstid = ///
    max(cond(rk_kandidat_row, Oppd_ank_levsted_tid, .))
format rk_siste_leveringstid %tc

generate byte rk_siste_kandidat_row = rk_kandidat_row & ///
    !missing(rk_siste_leveringstid) & Oppd_ank_levsted_tid == rk_siste_leveringstid

bysort AMK_contact: egen long rk_N_siste_mulige = total(rk_siste_kandidat_row)

egen byte rk_tag_siste = tag(AMK_contact rk_type_row) if rk_siste_kandidat_row
bysort AMK_contact: egen long rk_N_siste_typer = total(rk_tag_siste == 1)
drop rk_tag_siste

bysort AMK_contact: egen byte rk_siste_type = ///
    max(cond(rk_siste_kandidat_row, rk_type_row, .))

* Antall siste kandidater per destinasjon.
local rader ED_stotte sykehuslev LVlev annet_sted ukjent_tid
local navn  ED        sykehus    LV    annet      ukjent
forvalues i = 1/5 {
    local r : word `i' of `rader'
    local n : word `i' of `navn'
    bysort AMK_contact: egen long rk_siste_`n'_N = ///
        total(rk_siste_kandidat_row & rk_`r'_row)
}

generate double rk_siste_avvik_ED_min = ///
    (linked_ED_time - rk_siste_leveringstid) / 60000 ///
    if !missing(linked_ED_time, rk_siste_leveringstid)

*------------------------------------------------------------------
* 4. HOVEDKATEGORI FOR SISTE TRANSPORT
*------------------------------------------------------------------
* Første oppfylte regel gir kategori. Ulike ressurstyper med samme
* siste tid gir uavklart kategori, selv om destinasjonen er kjent.

generate byte rk_kategori = .
replace rk_kategori = 0 if rk_N_reg == 0
replace rk_kategori = 8 if missing(rk_kategori) & rk_N_original == 0
replace rk_kategori = 6 if missing(rk_kategori) & ///
    rk_N_siste_mulige > 0 & rk_N_siste_typer > 1
replace rk_kategori = rk_siste_type if missing(rk_kategori) & ///
    rk_N_siste_mulige > 0 & rk_N_siste_typer == 1 & ///
    rk_siste_ED_N == rk_N_siste_mulige
replace rk_kategori = 6 if missing(rk_kategori) & ///
    rk_N_siste_mulige > 0 & rk_siste_sykehus_N == rk_N_siste_mulige
replace rk_kategori = 7 if missing(rk_kategori) & ///
    rk_N_siste_mulige > 0 & rk_siste_LV_N == rk_N_siste_mulige
replace rk_kategori = 9 if missing(rk_kategori) & ///
    rk_N_siste_mulige > 0 & rk_siste_annet_N == rk_N_siste_mulige
replace rk_kategori = 10 if missing(rk_kategori) & ///
    rk_N_siste_mulige > 0 & rk_siste_ukjent_N == rk_N_siste_mulige
replace rk_kategori = 6 if missing(rk_kategori) & rk_N_original > 0

assert !missing(rk_kategori)
assert rk_kategori != 2

* Siste type vises bare når den er kategorien.
replace rk_siste_type = . if rk_kategori != rk_siste_type

label copy res_type_lbl rk_kategori_label, replace
label define rk_kategori_label ///
    6  "Uavklart siste transport / sykehuslevering" ///
    7  "Siste levering til lege/legevakt" ///
    8  "Registrert ressurs, ingen sannsynlig transport" ///
    9  "Siste levering til annet kjent sted" ///
    10 "Sannsynlig transport, leveringssted ukjent", modify
label values rk_kategori rk_kategori_label
label values rk_siste_type rk_kategori_label

*------------------------------------------------------------------
* 5. LEGE, LEGEVAKT OG RESSURSTYPER PER KONTAKT
*------------------------------------------------------------------

clonevar rk_lv_lege   = lv_lege
clonevar rk_lege_konf = lege_konf
clonevar rk_spes_konf = spes_konf
clonevar rk_via_lv    = via_lv
clonevar rk_hend_LV   = hend_LV

* Høyeste status per kontakt og EMS-ressurstype.
local ressurser amb bat luft redn syk
forvalues kode = 1/5 {
    local r : word `kode' of `ressurser'
    bysort AMK_contact: egen byte rk_`r'_status = ///
        max(cond(res_type_row == `kode', res_status_row, .))
    label values rk_`r'_status ressurstrinn
    generate byte rk_`r'_transport = rk_`r'_status == 2
}

* Innmeldt annen transport (type 11).
bysort AMK_contact: egen byte rk_annen_transport = max(res_type_row == 11)

*------------------------------------------------------------------
* 6. TRANSPORTFORLØP FOR KONTAKTER MED EMS-RESPONS
*------------------------------------------------------------------
* EMS-respons: minst én EMS-ressurs (type 1–5) med sannsynlig oppmøte
* eller transport (status 1 eller 2).
* Siste levering: alle siste kandidater er godkjent ED-levering
* (rk_siste_ED) eller levering til lege/legevakt (rk_siste_LV).
* Legeinvolvering i primærhelsetjenesten (rk_lege_inv): lege som
* innringer når hendelsesstedet er legekontor, legevakt, hjem eller
* sykehjem; lege/legevakt som hendelsessted; transport via legevakt;
* konferanse med lege i primærhelsetjenesten; sannsynlig oppmøte av
* legevaktlege; eller siste levering til lege/legevakt. Konferanse med
* spesialist inngår ikke. Levering til og transport via lege/legevakt
* inngår begge fordi AMK endret registreringen i april–mai 2020.
* Forløp:
* 1 = siste levering til ED uten legeinvolvering.
* 2 = siste levering til ED eller til lege/legevakt, med legeinvolvering.
* 3 = non-conveyance: EMS-respons uten sannsynlig transport.
* 4 = EMS-transport uten entydig siste levering til koblet ED eller
*     lege/legevakt (årsak i rk_annet_arsak).
* Forløp gjelder bare kontakter med EMS-respons; ellers manglende.

generate byte rk_siste_ED = rk_N_siste_mulige > 0 & rk_siste_ED_N == rk_N_siste_mulige
generate byte rk_siste_LV = rk_N_siste_mulige > 0 & rk_siste_LV_N == rk_N_siste_mulige

generate byte rk_EMS_respons = inlist(rk_amb_status, 1, 2) | ///
    inlist(rk_bat_status, 1, 2) | inlist(rk_luft_status, 1, 2) | ///
    inlist(rk_redn_status, 1, 2) | inlist(rk_syk_status, 1, 2)

generate byte rk_EMS_transport = rk_amb_transport | rk_bat_transport | ///
    rk_luft_transport | rk_redn_transport | rk_syk_transport

* Lege blant innringerne, og lege som innringer i primærhelsetjenesten.
bysort AMK_contact: egen byte rk_innringer_lege = max(innringer_lege)
generate byte rk_innringer_pc = rk_innringer_lege & ///
    inlist(Hend_gr_sted_group, "GP office or out-of-hours service", ///
    "Home or private address", "Nursing home")

generate byte rk_lege_inv = rk_innringer_pc | rk_hend_LV | rk_via_lv | ///
    rk_lege_konf | rk_lv_lege | rk_siste_LV

generate byte rk_forlop_EMS = 4 if rk_EMS_respons
replace rk_forlop_EMS = 3 if rk_EMS_respons & !rk_EMS_transport
replace rk_forlop_EMS = 1 if rk_EMS_respons & rk_siste_ED & !rk_lege_inv
replace rk_forlop_EMS = 2 if rk_EMS_respons & (rk_siste_ED | rk_siste_LV) & rk_lege_inv

label define rk_forlop_EMS_lbl ///
    1 "EMS transport to the ED without primary care physician involvement" ///
    2 "EMS transport with primary care physician involvement" ///
    3 "Non-conveyance" ///
    4 "Other or unresolved pathway", replace
label values rk_forlop_EMS rk_forlop_EMS_lbl

assert missing(rk_forlop_EMS) == !rk_EMS_respons
assert !(rk_siste_ED & rk_siste_LV)
assert rk_EMS_transport if inlist(rk_forlop_EMS, 1, 2, 4)

* Årsak til forløp 4. Første oppfylte regel gjelder.
generate byte rk_annet_arsak = .
replace rk_annet_arsak = 1 if rk_forlop_EMS == 4 & rk_N_siste_mulige == 0
replace rk_annet_arsak = 2 if rk_forlop_EMS == 4 & missing(rk_annet_arsak) & ///
    rk_siste_sykehus_N == rk_N_siste_mulige
replace rk_annet_arsak = 3 if rk_forlop_EMS == 4 & missing(rk_annet_arsak) & ///
    rk_siste_annet_N == rk_N_siste_mulige
replace rk_annet_arsak = 4 if rk_forlop_EMS == 4 & missing(rk_annet_arsak) & ///
    rk_siste_ukjent_N == rk_N_siste_mulige
replace rk_annet_arsak = 5 if rk_forlop_EMS == 4 & missing(rk_annet_arsak)

label define rk_annet_arsak_lbl ///
    1 "No delivery within the ED window" ///
    2 "Last delivery to a hospital, not approved for the linked ED" ///
    3 "Last delivery to another known location" ///
    4 "Last delivery to an unknown location" ///
    5 "Different destinations at the same last delivery time", replace
label values rk_annet_arsak rk_annet_arsak_lbl
assert !missing(rk_annet_arsak) == (rk_forlop_EMS == 4)

* EMS-respons er definert likt i 03 og 04.
assert rk_EMS_respons == EMS_respons
assert rk_EMS_respons

*------------------------------------------------------------------
* 7. KONTROLLER
*------------------------------------------------------------------
* Siste ressurstype er bare angitt når alle siste kandidater er
* godkjent ED-levering med én ressurstype. 08 forutsetter at alle
* kontakter med siste levering til ED har ambulanse, luftambulanse,
* redningshelikopter eller syketransport som siste ressurstype.

assert rk_N_siste_typer == 1 & rk_siste_ED_N == rk_N_siste_mulige ///
    if !missing(rk_siste_type)
assert abs(rk_siste_avvik_ED_min) <= `ED_vindu_min' if !missing(rk_siste_type)
assert inlist(rk_siste_type, 1, 3, 4, 5) if rk_siste_ED

*------------------------------------------------------------------
* 8. LAGRE TILTAKSRADER
*------------------------------------------------------------------

isid tiltak_row_id
order AMK_contact Hend_nr PID year tiltak_row_id ///
    rk_kategori rk_siste_kandidat_row rk_kandidat_row ///
    rk_original_row rk_ED_stotte_row rk_for_sen_row ///
    lev_ED_linked lev_tid_ok linked_ED_hospital linked_ED_time, first
sort AMK_contact tiltak_row_id
save "${AMK_transport_rows}", replace

*------------------------------------------------------------------
* 9. ÉN RAD PER AMK-KONTAKT
*------------------------------------------------------------------

bysort AMK_contact (tiltak_row_id): keep if _n == 1

keep AMK_contact Hend_nr PID year ED_window_min ED_link linked_ED_time linked_ED_row ///
    pas_kontakt_pk linked_ED_hospital ///
    rk_siste_ED rk_siste_LV rk_siste_type rk_kategori ///
    rk_N_siste_mulige rk_N_siste_typer rk_N_for_sen ///
    rk_siste_leveringstid rk_siste_avvik_ED_min ///
    rk_siste_ED_N rk_siste_sykehus_N rk_siste_LV_N ///
    rk_siste_annet_N rk_siste_ukjent_N ///
    rk_lv_lege rk_lege_konf rk_spes_konf rk_via_lv rk_hend_LV ///
    rk_amb_status rk_bat_status rk_luft_status rk_redn_status rk_syk_status ///
    rk_amb_transport rk_bat_transport rk_luft_transport ///
    rk_redn_transport rk_syk_transport rk_annen_transport ///
    rk_EMS_respons rk_EMS_transport rk_innringer_lege rk_innringer_pc rk_lege_inv ///
    rk_forlop_EMS rk_annet_arsak

isid AMK_contact

label variable rk_kategori        "Last probable transport resource, category"
label variable rk_siste_type      "Last ED transport type, if unambiguous"
label variable rk_annen_transport "Alternative transport reported; no pickup/delivery times required"
label variable rk_EMS_respons     "EMS resource with probable attendance or transport"
label variable rk_EMS_transport   "EMS resource with probable transport"
label variable rk_lege_konf       "Consultation with primary care physician"
label variable rk_spes_konf       "Consultation with specialist"
label variable rk_forlop_EMS      "Transport pathway, contacts with EMS response"
label variable rk_annet_arsak     "Reason for other or unresolved pathway"
label variable rk_siste_ED        "Last probable delivery to the linked ED"
label variable rk_siste_LV        "Last probable delivery to a GP office or OOH service"
label variable rk_innringer_pc    "Physician caller in primary care (event at GP/OOH, home or nursing home)"
label variable rk_lege_inv        "Primary care physician involvement"

save "${AMK_transport_contacts}", replace

display as text "ED-vindu (minutter): " as result `ED_vindu_min'
display as text "Tiltaksrader lagret i ${AMK_transport_rows}"
display as text "Kontakter lagret i ${AMK_transport_contacts}"