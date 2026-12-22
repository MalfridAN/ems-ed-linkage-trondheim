*------------------------------------------------------------------
* 99 SENSITIVITETSANALYSE: KOBLINGSVINDU OG LEVERINGSVINDU
*------------------------------------------------------------------
* 1. Kumulativ koblingsandel 1–24 timer, kontakter med EMS-respons.
* 2. Justert IRR som i 07 ved 6, 12 og 24 timers koblingsvindu, og ved
*    12 timer uten sekundæroppdrag, uten pasienter under 18 år og med
*    EMS-transport til skademottaket regnet som ED-besøk.
*    Koblingen lages i minnet med 03_Link_felles; ingen datafiler lagres.
*    Resultatene eksporteres til Supplementary_linkage_window_IRR.xlsx.
* 3. Andel kontakter med godkjent ED-levering etter leveringsvindu.
* 4. Andel fulgt av ED-besøk uten sekundæroppdrag.
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

capture log close sensitivitet
log using "${AMK_logs}/Sensitivitet_koblingsvindu.log", ///
    text replace name(sensitivitet)

local definisjon "ground ambulance, air ambulance, search and rescue helicopter, ambulance boat or patient transport service"

*------------------------------------------------------------------
* 1. KUMULATIV KOBLINGSANDEL 1–24 TIMER
*------------------------------------------------------------------

quietly do "${AMK_do}/03_Link_felles.do" 24
local N = _N

tempname post
tempfile kurve
postfile `post' byte hours double pct using `kurve'
forvalues h = 1/24 {
    quietly count if ED_link & time_to_ED_hours <= `h'
    post `post' (`h') (100 * r(N) / `N')
}
postclose `post'

use `kurve', clear
list hours pct if inlist(hours, 6, 12, 24), noobs clean

twoway connected pct hours, ///
    xline(12, lpattern(dash)) xlabel(1(1)24) ///
    ylabel(0(10)60, angle(horizontal)) ///
    xtitle("Linkage window after EMS contact, hours") ///
    ytitle("EMS contacts followed by an ED visit, %") ///
    legend(off) graphregion(color(white))
graph export "${AMK_output}/Linkage_window_curve.png", width(2400) replace

*------------------------------------------------------------------
* 2. JUSTERT IRR VED 6, 12 OG 24 TIMER, UTEN SEKUNDÆROPPDRAG, UTEN BARN
*    OG MED SKADEMOTTAK
*------------------------------------------------------------------

* Andel barn under 18 år blant EMS-kontakter per år, laveste og høyeste.
use year age using "${AMK_contacts}", clear
generate byte barn = age < 18 if !missing(age)
collapse (mean) barn, by(year)
quietly summarize barn
local barn_min = string(100 * r(min), "%3.1f")
local barn_max = string(100 * r(max), "%3.1f")

* Befolkning etter år, ettårig alder (100+) og kjønn, som i 07.
import excel using "${AMK_population}", sheet("Befolkning") firstrow clear
keep year age sex population
isid year age sex
replace age = 100 if age >= 100
collapse (sum) population, by(year age sex)
tempfile pop
save `pop'

tempname res
tempfile irr link
postfile `res' str4 kol int period double(IRR lower upper) using `irr'

foreach h in 6 12 24 {
    quietly do "${AMK_do}/03_Link_felles.do" `h'
    keep year age sex ED_link Hend_type_group skademottak
    generate byte sekundaer = inlist(Hend_type_group, ///
        "Transfer between health facilities", "Transportation home")
    quietly count if sekundaer
    assert r(N) > 0
    save `link', replace

    * Ved 12 timer også modeller uten sekundæroppdrag, uten barn og med
    * skademottak. Uten barn: kontakter og befolkning 18 år og eldre.
    * Skademottak: EMS-transport til skademottaket regnes som ED-besøk.
    local kolonner = cond(`h' == 12, "12 prim voks skad", "`h'")
    foreach k of local kolonner {
        use `link', clear
        if "`k'" == "prim" drop if sekundaer
        if "`k'" == "voks" drop if age < 18 | missing(age)
        if "`k'" == "skad" replace ED_link = 1 if skademottak

        quietly count if ED_link
        local n_`k'   = r(N)
        local pct_`k' = 100 * r(N) / _N
        quietly count if ED_link & missing(age, sex)
        local mis_`k' = r(N)

        keep if !missing(age, sex)
        replace age = 100 if age >= 100
        collapse (sum) ED_linked = ED_link, by(year age sex)
        merge 1:1 year age sex using `pop', assert(using match) nogenerate
        replace ED_linked = 0 if missing(ED_linked)
        if "`k'" == "voks" keep if age >= 18
        generate byte age5 = min(floor(age / 5), 18)

        * Årlig IRR.
        quietly poisson ED_linked c.year i.age5##i.sex if population > 0, ///
            exposure(population) vce(robust)
        quietly lincom year, eform
        post `res' ("`k'") (0) (r(estimate)) (r(lb)) (r(ub))

        * IRR per år med 2016 som referanse.
        quietly poisson ED_linked ib2016.year i.age5##i.sex if population > 0, ///
            exposure(population) vce(robust)
        post `res' ("`k'") (2016) (1) (.) (.)
        forvalues y = 2017/2025 {
            quietly lincom `y'.year, eform
            post `res' ("`k'") (`y') (r(estimate)) (r(lb)) (r(ub))
        }
    }
}
postclose `res'

*------------------------------------------------------------------
* 2.1 TABELL OG EKSPORT
*------------------------------------------------------------------

use `irr', clear
generate str35 v = cond(period == 2016, "1.00 (Reference)", ///
    string(IRR, cond(period == 0, "%5.3f", "%4.2f")) + " (" + ///
    string(lower, cond(period == 0, "%5.3f", "%4.2f")) + "–" + ///
    string(upper, cond(period == 0, "%5.3f", "%4.2f")) + ")")
keep kol period v
reshape wide v, i(period) j(kol) string

* Første rad: antall og andel fulgt av ED-besøk.
insobs 1
replace period = -1 in L
foreach k in 6 12 24 prim voks skad {
    replace v`k' = strtrim(string(`n_`k'', "%12.0fc")) + " (" + ///
        string(`pct_`k'', "%4.1f") + ")" in L
}
sort period

generate str45 Period = cond(period == -1, "EMS contacts followed by an ED visit, n (%)", ///
    cond(period == 0, "Annual trend, 2016–2025", string(period)))

label variable Period "Period"
label variable v6     "6 hours"
label variable v12    "12 hours (main analysis)"
label variable v24    "24 hours"
label variable vprim  "12 hours, excluding secondary missions"
label variable vvoks  "12 hours, excluding patients younger than 18 years"
label variable vskad  "12 hours, counting EMS transport to the injury unit as an ED visit"

list Period v6 v12 v24 vprim vvoks vskad, noobs separator(0) abbreviate(30)

local fil "${AMK_output}/Supplementary_linkage_window_IRR.xlsx"
export excel Period v6 v12 v24 vprim vvoks vskad using "`fil'", ///
    sheet("Sheet1") cell(A3) firstrow(varlabels) replace

excel_tabell using "`fil'", sheet("Sheet1") ///
    title("Additional file 1. Adjusted incidence rate ratios for EMS contacts followed by an ED visit, by linkage window and in sensitivity analyses") ///
    notes("Values are n (%) or adjusted incidence rate ratio (IRR) with 95% confidence interval (CI). The 12-hour window is the main analysis." ///
        "EMS contact: EMCC contact with at least one `definisjon' with probable attendance or transport." ///
        "Each ED visit was linked to the most recent EMS contact for the same patient within the window before ED arrival. Each EMS contact kept its first linked ED visit." ///
        "Secondary missions: transfers between health facilities and transports home." ///
        "Excluding patients younger than 18 years: contacts with patients younger than 18 years or with missing age were excluded, and the population was restricted to inhabitants aged 18 years or older. Patients younger than 18 years are usually treated at a separate paediatric ED, from which data were not available. Patients younger than 18 years made up `barn_min'–`barn_max'% of EMS contacts each year." ///
        "Counting EMS transport to the injury unit as an ED visit: EMS contacts with probable EMS transport to the orthopaedic injury unit at St. Olav's hospital were counted as followed by an ED visit. From October 2023, patients with isolated orthopaedic injuries in Trondheim were taken to this unit, from which data were not available." ///
        "Poisson regression with population as exposure, adjusted for five-year age group, sex and their interaction. Robust standard errors." ///
        "Contacts followed by an ED visit with missing age or sex were excluded: 6 hours, `mis_6'; 12 hours, `mis_12'; 24 hours, `mis_24'; excluding secondary missions, `mis_prim'; excluding patients younger than 18 years, `mis_voks'; counting EMS transport to the injury unit, `mis_skad'." ///
        "ED = emergency department, EMCC = emergency medical communication centre, EMS = emergency medical services.")

*------------------------------------------------------------------
* 3. LEVERINGSVINDU RUNDT ED-ANKOMST, 0–240 MINUTTER
*------------------------------------------------------------------

local maks_min 240

use AMK_contact ED_link lev_tid_ok linked_ED_time Oppd_ank_levsted_tid ///
    res_status_row res_type_row lev_hospital linked_ED_hospital ///
    using "${AMK_resources}" if ED_link == 1, clear

* Minste avvik for godkjent levering per kontakt ved bredeste vindu.
amk_ed_levering, edvindu(`maks_min')
generate double avvik = abs(avvik_levering_ED_min) if lev_ED_linked
collapse (min) avvik, by(AMK_contact)
local nevner = _N

tempname tabell
tempfile levkurve
postfile `tabell' int minutter long antall using `levkurve'
forvalues m = 0/`maks_min' {
    quietly count if avvik <= `m'
    post `tabell' (`m') (r(N))
}
postclose `tabell'

use `levkurve', clear
generate double prosent = 100 * antall / `nevner'
quietly summarize antall if minutter == 60, meanonly
generate long tillegg_fra_60 = antall - r(mean)
format prosent %6.2f

list minutter antall prosent tillegg_fra_60 if ///
    inlist(minutter, 30, 60, 90, 120, 180, 240), noobs clean

*------------------------------------------------------------------
* 4. UTEN SEKUNDÆROPPDRAG: TRANSPORT HJEM OG OVERFLYTTING
*------------------------------------------------------------------

use year Hend_type_group ED_link using "${AMK_contacts}", clear
generate byte sekundaer = inlist(Hend_type_group, ///
    "Transfer between health facilities", "Transportation home")
generate byte ED_prim = ED_link if !sekundaer
generate byte prim    = !sekundaer
collapse (count) N_alle = ED_link (sum) ED_alle = ED_link ///
    N_prim = prim ED_prim, by(year)
merge 1:1 year using "${AMK_annual}", keepusing(population) assert(match) nogenerate
generate double pct_alle = 100 * ED_alle / N_alle
generate double pct_prim = 100 * ED_prim / N_prim
generate double IR_prim  = 100000 * ED_prim / population
format pct_* IR_prim %6.1f
list year N_alle pct_alle N_prim ED_prim pct_prim IR_prim, noobs clean

log close sensitivitet