*------------------------------------------------------------------
* 07 ANALYSE 1: STANDARDISERTE RATER OG IRR, KONTAKTER MED EMS-RESPONS
*------------------------------------------------------------------
* Årlige antall, andeler og observerte rater hentes fra ${AMK_annual} (05).
* Fila lager alders- og kjønnsstandardiserte rater (${AMK_annual_std}),
* årstabell og justert IRR.
* Utfall:
*   total_AMK: AMK-kontakter med EMS-respons
*   ED_linked: kontakter med EMS-respons fulgt av ED-besøk innen 12 timer
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

local annual_xlsx "${AMK_output}/Supplementary_annual.xlsx"
local irr_xlsx    "${AMK_output}/Analyse1_EMS_justert_IRR.xlsx"
local definisjon  "ground ambulance, air ambulance, search and rescue helicopter, ambulance boat or patient transport service"

tempfile pop counts strata main
tempname p_main

*------------------------------------------------------------------
* 1. BEFOLKNING ETTER ÅR, ALDER OG KJØNN
*------------------------------------------------------------------

import excel using "${AMK_population}", sheet("Befolkning") firstrow clear
keep year age sex population
isid year age sex

* Ettårig alder til og med 99 år, deretter 100 år og eldre.
replace age = 100 if age >= 100
collapse (sum) population, by(year age sex)
bysort year sex: assert _N == 101
save `pop'

*------------------------------------------------------------------
* 2. KONTAKTER ETTER ÅR, ALDER OG KJØNN
*------------------------------------------------------------------

use year age sex EMS_respons ED_link using "${AMK_contacts}", clear
assert EMS_respons == 1
assert inrange(year, 2016, 2025)
assert inlist(ED_link, 0, 1)

* Manglende alder eller kjønn blant kontakter fulgt av ED-besøk.
quietly count if ED_link & missing(age)
local mis_age = r(N)
quietly count if ED_link & missing(sex)
local mis_sex = r(N)
quietly count if ED_link & (missing(age) | missing(sex))
local mis_total = r(N)

generate byte kontakt = 1
keep if !missing(age, sex)
replace age = 100 if age >= 100
collapse (sum) total_AMK = kontakt ED_linked = ED_link, by(year age sex)
save `counts'

use `pop', clear
merge 1:1 year age sex using `counts', assert(master match) nogenerate
foreach v in total_AMK ED_linked {
    replace `v' = 0 if missing(`v')
}
assert inrange(ED_linked, 0, total_AMK)
assert total_AMK == 0 if population == 0

* Femårige aldersgrupper: 0–4, …, 85–89, 90+.
generate byte age5 = min(floor(age / 5), 18)
save `strata'

*------------------------------------------------------------------
* 3. DIREKTE ALDERS- OG KJØNNSSTANDARDISERING
*------------------------------------------------------------------

bysort age sex: egen double standard_pop = max(cond(year == 2016, population, .))
quietly summarize population if year == 2016, meanonly
generate double weight = standard_pop / r(sum)
assert !missing(weight)

foreach o in total_AMK ED_linked {
    generate double std_rate_`o' = cond(weight > 0, 100000 * weight * `o' / population, 0)
    generate double var_`o'      = cond(weight > 0, (100000 * weight / population)^2 * `o', 0)
}

collapse (sum) std_rate_* var_*, by(year)

* Normaltilnærming med Poisson-varians for 95 % KI.
foreach o in total_AMK ED_linked {
    generate double std_rate_`o'_lower = max(0, std_rate_`o' - invnormal(.975) * sqrt(var_`o'))
    generate double std_rate_`o'_upper = std_rate_`o' + invnormal(.975) * sqrt(var_`o')
}
drop var_*
assert _N == 10
compress
save "${AMK_annual_std}", replace

*------------------------------------------------------------------
* 4. ÅRSTABELL: ANTALL, ANDELER OG RATER
*------------------------------------------------------------------

use "${AMK_annual}", clear
merge 1:1 year using "${AMK_annual_std}", assert(match) nogenerate
isid year, sort
assert _N == 10

* Rater med KI som tekst.
foreach o in total_AMK ED_linked {
    generate str45 c_obs_`o' = strtrim(string(incidence_`o', "%10.1f")) + " (" + ///
        strtrim(string(`o'_lower, "%10.1f")) + "–" + ///
        strtrim(string(`o'_upper, "%10.1f")) + ")"
    generate str45 c_std_`o' = strtrim(string(std_rate_`o', "%10.1f")) + " (" + ///
        strtrim(string(std_rate_`o'_lower, "%10.1f")) + "–" + ///
        strtrim(string(std_rate_`o'_upper, "%10.1f")) + ")"
}

label variable year                         "Year"
label variable population                   "Catchment population"
label variable total_AMK_contacts           "EMS contacts"
label variable c_obs_total_AMK              "EMS contacts, observed IR (95% CI)"
label variable c_std_total_AMK              "EMS contacts, standardised IR (95% CI)"
label variable ED_linked_contacts           "EMS contacts followed by an ED visit"
label variable percent_ED_linked            "EMS contacts followed by an ED visit (%)"
label variable c_obs_ED_linked              "EMS contacts followed by an ED visit, observed IR (95% CI)"
label variable c_std_ED_linked              "EMS contacts followed by an ED visit, standardised IR (95% CI)"
label variable ED_visits_total              "All ED visits"
label variable ED_visits_linked_AMK         "ED visits linked to an EMS contact"
label variable percent_ED_visits_linked_AMK "ED visits linked to an EMS contact (%)"

list year total_AMK_contacts ED_linked_contacts percent_ED_linked ///
    c_std_ED_linked percent_ED_visits_linked_AMK, noobs clean

export excel year population total_AMK_contacts c_obs_total_AMK c_std_total_AMK ///
    ED_linked_contacts percent_ED_linked c_obs_ED_linked c_std_ED_linked ///
    ED_visits_total ED_visits_linked_AMK percent_ED_visits_linked_AMK ///
    using "`annual_xlsx'", sheet("Incidence_table") firstrow(varlabels) cell(A3) replace

excel_tabell using "`annual_xlsx'", sheet("Incidence_table") ///
    title("Additional file 3. EMS contacts, EMS contacts followed by an ED visit and ED visits, by year, 2016–2025") ///
    notes("EMS response: at least one `definisjon' with probable attendance or transport." ///
        "Direct standardisation by single year of age and sex uses the 2016 catchment population as the standard; standardised rates exclude contacts with missing age or sex." ///
        "EMCC contacts are counted by year of contact and ED visits by year of arrival. The last percentage uses all ED visits in the arrival year." ///
        "CI = confidence interval, ED = emergency department, EMCC = emergency medical communication centre, EMS = emergency medical services, IR = incidence rate per 100,000 inhabitants.")

* Tallformat. Overskrifter i rad 3, data i rad 4–13.
putexcel set "`annual_xlsx'", sheet("Incidence_table") modify open
putexcel B4:C13, nformat("#,##0")
putexcel F4:F13, nformat("#,##0")
putexcel J4:K13, nformat("#,##0")
putexcel G4:G13, nformat("0.0")
putexcel L4:L13, nformat("0.0")
putexcel save
putexcel clear

*------------------------------------------------------------------
* 5. JUSTERT POISSON-REGRESJON FOR KONTAKTER FULGT AV ED-BESØK
*------------------------------------------------------------------

use `strata', clear

postfile `p_main' int period double IRR lower upper using `main'

* Årlig IRR.
quietly poisson ED_linked c.year i.age5##i.sex if population > 0, ///
    exposure(population) vce(robust)
quietly lincom year, eform
post `p_main' (0) (r(estimate)) (r(lb)) (r(ub))

* IRR per år med 2016 som referanse.
quietly poisson ED_linked ib2016.year i.age5##i.sex if population > 0, ///
    exposure(population) vce(robust)
post `p_main' (2016) (1) (.) (.)
forvalues y = 2017/2025 {
    quietly lincom `y'.year, eform
    post `p_main' (`y') (r(estimate)) (r(lb)) (r(ub))
}
postclose `p_main'

*------------------------------------------------------------------
* 6. TABELL MED JUSTERT IRR
*------------------------------------------------------------------

use `main', clear
sort period

generate str30 Period = cond(period == 0, "Annual trend, 2016–2025", string(period))
generate str35 IRR_EMS = cond(period == 2016, "1.00 (Reference)", ///
    string(IRR, cond(period == 0, "%5.3f", "%4.2f")) + " (" + ///
    string(lower, cond(period == 0, "%5.3f", "%4.2f")) + "–" + ///
    string(upper, cond(period == 0, "%5.3f", "%4.2f")) + ")")

keep Period IRR_EMS
label variable Period  "Period"
label variable IRR_EMS "EMS contacts followed by an ED visit, adjusted IRR (95% CI)"

export excel using "`irr_xlsx'", sheet("Sheet1") firstrow(varlabels) cell(A3) replace

excel_tabell using "`irr_xlsx'", sheet("Sheet1") ///
    title("Adjusted incidence rate ratios for EMCC contacts with an EMS response followed by an ED visit, 2016–2025") ///
    notes("EMS response: at least one `definisjon' with probable attendance or transport." ///
        "Poisson regression with population as exposure and robust standard errors, adjusted for five-year age group, sex and their interaction, with 2016 as the reference year. The annual trend treats year as continuous." ///
        "`mis_total' contacts followed by an ED visit were excluded from the model (missing age: `mis_age'; missing sex: `mis_sex')." ///
        "CI = confidence interval, ED = emergency department, EMCC = emergency medical communication centre, EMS = emergency medical services, IRR = incidence rate ratio.")

list, noobs clean