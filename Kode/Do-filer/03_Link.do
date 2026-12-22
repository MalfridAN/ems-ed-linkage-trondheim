*------------------------------------------------------------------
* 03_Link: AMK–ED-KOBLING
*------------------------------------------------------------------
* Koblingsvindu i timer kan oppgis som argument; standard er 12.
* Kobler kontakter med EMS-respons og lagrer
* ${AMK_contacts} og ${AMK_resources}.
* Transportressurser og ED-levering klassifiseres i 04.
*------------------------------------------------------------------

version 18.0
set more off

args vindu
if "`vindu'" == "" local vindu 12

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

* Kontaktdata med kobling.
do "${AMK_do}/03_Link_felles.do" `vindu'
order AMK_contact Hend_nr PID Hend_opprettet_tid year EMS_respons ///
    ED_link linked_ED_time linked_ED_hospital, first
compress
save "${AMK_contacts}", replace

* Koblingsresultat på tiltaksradene.
keep AMK_contact EMS_respons ED_link linked_ED_time linked_ED_row ///
    linked_ED_hospital time_to_ED_hours
tempfile kobling
save `kobling'

use "${AMK_clean}", clear
merge m:1 AMK_contact using `kobling', assert(master match) keep(match) nogenerate
order tiltak_row_id AMK_contact Hend_nr PID EMS_respons ///
    ED_link linked_ED_time linked_ED_hospital, first
sort Hend_nr AMK_contact tiltak_row_id
isid tiltak_row_id
compress
save "${AMK_resources}", replace