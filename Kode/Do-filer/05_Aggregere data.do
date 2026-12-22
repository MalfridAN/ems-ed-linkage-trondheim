*------------------------------------------------------------------
* 05 ÅRLIGE DATA: AMK-KONTAKTER MED EMS-RESPONS OG AKUTTMOTTAKSBESØK
*------------------------------------------------------------------
* Én rad per år 2016–2025 med befolkning, antall, andeler og
* observerte rater med eksakte Poisson-KI.
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

tempfile pop amk ed_kobla

*------------------------------------------------------------------
* 1. BEFOLKNING
*------------------------------------------------------------------

import excel using "${AMK_population}", sheet("Befolkning") firstrow clear
keep year age sex population

isid year age sex
assert inrange(year, 2016, 2025) & year == floor(year)
assert age >= 0 & age == floor(age)
assert inlist(sex, 1, 2)
assert !missing(population) & population >= 0 & population == floor(population)

collapse (sum) population, by(year)
assert _N == 10
assert population > 0
save `pop'

*------------------------------------------------------------------
* 2. AMK-KONTAKTER MED EMS-RESPONS ETTER KONTAKTÅR OG KOBLEDE ED-BESØK ETTER ANKOMSTÅR
*------------------------------------------------------------------

use "${AMK_contacts}", clear
isid AMK_contact
assert EMS_respons == 1
assert inrange(year, 2016, 2025)
assert inlist(ED_link, 0, 1)
assert !missing(linked_ED_time) if ED_link == 1

* Koblede ED-besøk etter ankomstår; hvert besøk telles én gang.
preserve
    keep if ED_link == 1
    bysort linked_ED_row: keep if _n == 1
    generate int ed_year = year(dofc(linked_ED_time))
    keep if inrange(ed_year, 2016, 2025)
    collapse (count) ED_visits_linked_AMK = linked_ED_row, by(ed_year)
    rename ed_year year
    save `ed_kobla'
restore

collapse (count) total_AMK_contacts = AMK_contact ///
         (sum) ED_linked_contacts = ED_link, by(year)
save `amk'

*------------------------------------------------------------------
* 3. ED-BESØK ETTER ANKOMSTÅR OG SYKEHUS
*------------------------------------------------------------------

use year ED_hospital using "${AMK_ED_clean}", clear
keep if inrange(year, 2016, 2025)

generate byte ED_visits_oya    = ED_hospital == "Trondheim"
generate byte ED_visits_orkdal = ED_hospital == "Orkdal"
collapse (sum) ED_visits_oya ED_visits_orkdal, by(year)
generate long ED_visits_total = ED_visits_oya + ED_visits_orkdal

*------------------------------------------------------------------
* 4. SAMLEDE ÅRSTALL, ANDELER OG OBSERVERTE RATER
*------------------------------------------------------------------

merge 1:1 year using `pop', assert(match) nogenerate
merge 1:1 year using `amk', assert(match) nogenerate
merge 1:1 year using `ed_kobla', assert(master match)
replace ED_visits_linked_AMK = 0 if _merge == 1
drop _merge

assert total_AMK_contacts > 0 & ED_visits_total > 0
assert inrange(ED_linked_contacts, 0, total_AMK_contacts)
assert inrange(ED_visits_linked_AMK, 0, ED_visits_total)

generate long AMK_without_ED_link = total_AMK_contacts - ED_linked_contacts

generate double percent_ED_linked = 100 * ED_linked_contacts / total_AMK_contacts
generate double percent_ED_visits_linked_AMK = 100 * ED_visits_linked_AMK / ED_visits_total

* Observerte rater per 100 000 innbyggere med eksakte Poisson-KI.
foreach o in total_AMK ED_linked {
    local n `o'_contacts
    generate double incidence_`o' = 100000 * `n' / population
    generate double `o'_lower = cond(`n' > 0, ///
        100000 * invchi2(2 * `n', .025) / (2 * population), 0)
    generate double `o'_upper = ///
        100000 * invchi2tail(2 * (`n' + 1), .025) / (2 * population)
}
label variable population                   "Catchment population"
label variable total_AMK_contacts           "EMCC contacts with an EMS response by year of EMCC contact"
label variable ED_linked_contacts           "EMCC contacts with an EMS response followed by an ED visit within 12 hours"
label variable AMK_without_ED_link          "EMCC contacts with an EMS response not followed by an ED visit"
label variable ED_visits_total              "ED visits by year of arrival"
label variable ED_visits_oya                "ED visits, St. Olav's hospital"
label variable ED_visits_orkdal             "ED visits, Orkdal hospital"
label variable ED_visits_linked_AMK         "ED visits linked to an EMCC contact with an EMS response by year of ED arrival"
label variable percent_ED_linked            "EMCC contacts with an EMS response followed by an ED visit (%)"
label variable percent_ED_visits_linked_AMK "ED visits linked to an EMCC contact with an EMS response (%)"

order year population total_AMK_contacts ED_linked_contacts AMK_without_ED_link ///
    ED_visits_total ED_visits_oya ED_visits_orkdal ED_visits_linked_AMK ///
    percent_ED_linked percent_ED_visits_linked_AMK ///
    incidence_total_AMK total_AMK_lower total_AMK_upper ///
    incidence_ED_linked ED_linked_lower ED_linked_upper

format ED_visits_total %12.0f
format incidence_* *_lower *_upper percent_* %10.1f
sort year
compress
save "${AMK_annual}", replace