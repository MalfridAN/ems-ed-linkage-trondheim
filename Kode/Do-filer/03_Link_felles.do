*------------------------------------------------------------------
* 03_Link_felles: AMK–ED-KOBLING
*------------------------------------------------------------------
* Bruk: do "${AMK_do}/03_Link_felles.do" <vindu>
*   vindu: maksimalt koblingsvindu i timer
* Utvalg: kontakter med EMS-respons, det vil si minst én EMS-ressurs
* (bilambulanse, ambulansebåt, luftambulanse, redningshelikopter,
* syketransport) med status 1 eller 2.
* Hvert ED-besøk kobles til siste kontakt i utvalget for samme PID
* innen vinduet før ankomst. Ved flere koblede ED-besøk brukes det første.
* Resultat i minnet: én rad per AMK-pasientkontakt i utvalget.
*------------------------------------------------------------------

version 18.0
set more off

args vindu

if missing(real("`vindu'")) | real("`vindu'") <= 0 {
    display as error "Oppgi et positivt koblingsvindu i timer."
    exit 198
}
if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

*------------------------------------------------------------------
* 1. ÉN RAD PER AMK-PASIENTKONTAKT MED EMS-RESPONS
*------------------------------------------------------------------

use "${AMK_clean}", clear
isid tiltak_row_id
confirm string variable PID
assert !missing(PID)

keep tiltak_row_id AMK_contact Hend_nr PID Hend_opprettet_tid ///
    pas_kontakt_pk year age age_group sex ///
    patients_in_event hend_LV ///
    Hend_kommune_group Response_priority ///
    Henv_innringer Henv_innringer_group ///
    innringer_lege innringer_lvsentral ///
    antall_innringertyper antall_innringergrupper ///
    Hend_gr_sted_group Hend_type Hend_type_group ///
    ambulanse_antall amb båt LA SR syk ///
    lv_lege lege_konf spes_konf via_lv skademottak

bysort AMK_contact (tiltak_row_id): keep if _n == 1
drop tiltak_row_id
isid AMK_contact

generate byte EMS_respons = inlist(amb, 1, 2) | inlist(båt, 1, 2) | ///
    inlist(LA, 1, 2) | inlist(SR, 1, 2) | inlist(syk, 1, 2)
label variable EMS_respons "EMS resource with probable attendance or transport"

quietly count
local N_alle = r(N)
keep if EMS_respons
local N_contacts = _N

display as text "Kontakter totalt: " as result %12.0fc `N_alle'
display as text "Kontakter uten EMS-respons, ekskludert: " as result %12.0fc `N_alle' - `N_contacts'
display as text "Kontakter med EMS-respons: " as result %12.0fc `N_contacts'

tempfile kontakter
save `kontakter'

*------------------------------------------------------------------
* 2. AKUTTMOTTAKSBESØK
*------------------------------------------------------------------

use PID Inn ED_row ED_hospital using "${AMK_ED_clean}", clear
isid ED_row
confirm string variable PID ED_hospital
confirm numeric variable Inn
assert !missing(PID)
assert inlist(ED_hospital, "Trondheim", "Orkdal")

tempfile ED_data
save `ED_data'

*------------------------------------------------------------------
* 3. KANDIDATKOBLINGER PÅ PID
*------------------------------------------------------------------

use `kontakter', clear
joinby PID using `ED_data', unmatched(master) _merge(join_status)

generate byte valid_link = !missing(Inn) & ///
    Inn >= Hend_opprettet_tid & ///
    Inn <= Hend_opprettet_tid + `vindu' * 60 * 60 * 1000

*------------------------------------------------------------------
* 4. SISTE AMK-KONTAKT FØR HVERT ED-BESØK
*------------------------------------------------------------------

bysort ED_row: egen double latest_AMK_time = ///
    max(cond(valid_link, Hend_opprettet_tid, .))

generate byte latest_candidate = valid_link & ///
    Hend_opprettet_tid == latest_AMK_time

* Ved flere kontakter på samme siste tidspunkt velges høyest AMK_contact.
bysort ED_row: egen long number_latest = total(latest_candidate)
egen byte tag_ED = tag(ED_row) if !missing(ED_row)
display as text "ED-besøk med flere AMK-kontakter på samme siste tidspunkt:"
count if tag_ED == 1 & number_latest > 1

bysort ED_row: egen long selected_contact = ///
    max(cond(latest_candidate, AMK_contact, .))

generate byte assigned_link = latest_candidate & AMK_contact == selected_contact

*------------------------------------------------------------------
* 5. KOBLINGSUTFALL PER AMK-KONTAKT
*------------------------------------------------------------------

bysort AMK_contact: egen byte ED_link   = max(assigned_link)
bysort AMK_contact: egen byte any_valid = max(valid_link)

* Første koblede ED-besøk; manglende tider sorteres sist.
generate double assigned_ED_time = Inn if assigned_link
bysort AMK_contact (assigned_ED_time): generate double linked_ED_time = assigned_ED_time[1]
by AMK_contact: generate long linked_ED_row = ED_row[1] if ED_link
by AMK_contact: generate str12 linked_ED_hospital = ED_hospital[1] if ED_link

generate double time_to_ED_hours = ///
    (linked_ED_time - Hend_opprettet_tid) / (60 * 60 * 1000)

format linked_ED_time %tcCCYY-NN-DD_HH:MM:SS

label variable ED_link            "Linked ED visit within `vindu' hours"
label variable linked_ED_time     "Arrival time for first linked ED visit"
label variable linked_ED_row      "ED visit ID for first linked ED visit"
label variable linked_ED_hospital "Hospital of linked ED visit"
label variable time_to_ED_hours   "Hours from EMCC contact to first linked ED visit"

*------------------------------------------------------------------
* 6. ÉN RAD PER KONTAKT OG KONTROLLER
*------------------------------------------------------------------

by AMK_contact: keep if _n == 1

display as text "Kontakter med ED-besøk innen vinduet der en senere kontakt" ///
    " i utvalget fikk besøket:"
count if any_valid & !ED_link

drop Inn ED_row ED_hospital join_status valid_link any_valid ///
    latest_AMK_time latest_candidate number_latest tag_ED ///
    selected_contact assigned_link assigned_ED_time

isid AMK_contact
assert _N == `N_contacts'
assert EMS_respons
assert inrange(time_to_ED_hours, 0, `vindu') if ED_link
assert missing(linked_ED_time, time_to_ED_hours, linked_ED_row) & ///
    linked_ED_hospital == "" if !ED_link
assert inlist(linked_ED_hospital, "Trondheim", "Orkdal") if ED_link

* Tall til flytskjema.
quietly count if ED_link
local N_linked = r(N)
display as text _newline "FLYTSKJEMA"
display as text "Kontakter med EMS-respons:             " as result %12.0fc `N_contacts'
display as text "  Fulgt av ED-besøk innen `vindu' timer: " as result %12.0fc `N_linked'
display as text "  Ikke fulgt av ED-besøk:              " as result %12.0fc `N_contacts' - `N_linked'

* Etter transport: minst én EMS-ressurs med status 2.
local transport inlist(2, amb, båt, LA, SR, syk)
foreach t in 1 0 {
    local tekst = cond(`t', "Med EMS-transport:   ", "Uten EMS-transport:  ")
    quietly count if `transport' == `t'
    display as text "`tekst'                 " as result %12.0fc r(N)
    quietly count if `transport' == `t' & ED_link
    display as text "  Fulgt av ED-besøk innen `vindu' timer: " as result %12.0fc r(N)
}

sort AMK_contact