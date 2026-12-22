*------------------------------------------------------------------
* 09 FIGURER: KONTAKTER MED EMS-RESPONS
*------------------------------------------------------------------
* 1. Fig. 2: befolkningsrater og andel fulgt av ED-besøk.
* 2. Fig. 3: transportforløp per år og sykehus, med tabell til
*    Additional file 5 (Supplementary_pathways.xlsx).
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

local tittel  size(large)
local akse    labsize(medium)
local aksetit size(medium)

*------------------------------------------------------------------
* 1. FIG. 2: RATER OG ANDEL
*------------------------------------------------------------------

use year percent_ED_linked incidence_ED_linked using "${AMK_annual}", clear
merge 1:1 year using "${AMK_annual_std}", keepusing(std_rate_ED_linked) ///
    assert(match) nogenerate
isid year
assert _N == 10

* Panel A: observert og standardisert rate.
quietly summarize incidence_ED_linked, meanonly
local ymax = r(max)
quietly summarize std_rate_ED_linked, meanonly
local ymax = ceil(max(`ymax', r(max)) / 2000) * 2000
local ystep = `ymax' / 4

* Observert i svart, standardisert i rødoransje (Okabe–Ito).
local obs "black"
local std "213 94 0"

twoway ///
    (connected incidence_ED_linked year, lcolor(`obs') mcolor(`obs') msymbol(O)) ///
    (connected std_rate_ED_linked year, lcolor("`std'") mcolor("`std'") ///
        msymbol(D) lpattern(dash)), ///
    title("A. Population-based rates", `tittel') ///
    xlabel(2016(1)2025, `akse' angle(45)) xtitle("Year", `aksetit') ///
    ylabel(0(`ystep')`ymax', angle(0) format(%9.0fc) `akse') ///
    yscale(range(0 `ymax') noextend) ///
    ytitle("Rate per 100,000 inhabitants", `aksetit') ///
    legend(order(1 "Observed" 2 "Age- and sex-standardised") ///
        rows(2) pos(5) ring(0) size(medium) region(lstyle(none))) ///
    graphregion(color(white)) name(figur_a, replace) nodraw

* Panel B: andel fulgt av ED-besøk.
twoway (connected percent_ED_linked year, lcolor(`obs') mcolor(`obs') msymbol(O)), ///
    title("B. Proportion followed by an ED visit", `tittel') ///
    xlabel(2016(1)2025, `akse' angle(45)) xtitle("Year", `aksetit') ///
    ylabel(0(10)60, angle(0) format(%9.0f) `akse') yscale(range(0 60) noextend) ///
    ytitle("EMS contacts (%)", `aksetit') ///
    legend(off) graphregion(color(white)) name(figur_b, replace) nodraw

graph combine figur_a figur_b, cols(2) iscale(*1.15) ///
    graphregion(color(white)) xsize(12) ysize(5)
graph export "${AMK_output}/Fig_IR.png", width(4000) replace
graph export "${AMK_output}/Fig_IR.eps", replace

*------------------------------------------------------------------
* 2. FIG. 3: TRANSPORTFORLØP
*------------------------------------------------------------------
* Kontakter med EMS-respons fulgt av ED-besøk. Forløpene er definert i 04.
* A: stablet rate per 100 000 per forløp, begge sykehus.
* B og C: 100 prosent stablet, Trondheim og Orkdal.
* Stiplet linje i B og C: legevakten flyttet (Trondheim november 2018,
* Orkdal mars 2020). Hvert år er plottet midt i året, så måned m i år y
* ligger på y + (m - 0,5)/12 - 0,5.

* Farger (Okabe–Ito): mørk og lys blå for transportforløpene, oransje
* for non-conveyance og grå for other or unresolved pathway.
local G      4
local farge1 "0 114 178"
local farge2 "86 180 233"
local farge3 "230 159 0"
local farge4 "190 190 190"
local fil    "Fig_pathway"

use year linked_ED_hospital rk_forlop_EMS rk_EMS_respons ED_link ///
    using "${AMK_transport_contacts}", clear
assert rk_EMS_respons == 1 & ED_link == 1
assert inrange(rk_forlop_EMS, 1, `G')

* Tegnforklaring i stablingsrekkefølge nedenfra, to forløp per rad.
local leg 1 `"EMS transport to the ED without"' `"primary care physician involvement"' ///
    2 `"EMS transport with"' `"primary care physician involvement"' ///
    3 "Non-conveyance" ///
    4 "Other or unresolved pathway"

* Antall per år, panel og forløp. Panel 1 er begge sykehus.
generate byte panel = cond(linked_ED_hospital == "Trondheim", 2, 3)
expand 2, generate(kopi)
replace panel = 1 if kopi
generate byte kontakt = 1
collapse (sum) N = kontakt, by(year panel rk_forlop_EMS)
reshape wide N, i(year panel) j(rk_forlop_EMS)
forvalues g = 1/`G' {
    capture confirm variable N`g'
    if _rc generate long N`g' = 0
    replace N`g' = 0 if missing(N`g')
}
egen long nevner = rowtotal(N1-N`G')
assert _N == 30

* Befolkning og observert rate fra 05.
merge m:1 year using "${AMK_annual}", keepusing(population incidence_ED_linked) ///
    assert(match) nogenerate

* Panel A: rate per 100 000. Panel B og C: prosent.
forvalues g = 1/`G' {
    generate double y`g' = cond(panel == 1, 100000 * N`g' / population, ///
        100 * N`g' / nevner)
}

* Kumulative verdier til stablingen.
generate double nedre = 0
generate double kum1 = y1
forvalues g = 2/`G' {
    generate double kum`g' = kum`=`g' - 1' + y`g'
}
assert reldif(kum`G', incidence_ED_linked) < 1e-6 if panel == 1
assert abs(kum`G' - 100) < 1e-6 if panel > 1

*------------------------------------------------------------------
* 2.1 ADDITIONAL FILE 5: n (%) OG RATE PER FORLØP
*------------------------------------------------------------------
* Samme oppsett som Supplementary_ED_visits_EMS_delivery: én rad per
* forløp, ett år per kolonne og en kolonne for hele perioden.
* Blokker: n (%) for begge sykehus, Trondheim og Orkdal, og rate per
* 100 000 for begge sykehus. Hele perioden i rateblokken er gjennomsnittlig
* årlig rate (sum kontakter delt på sum befolkning over årene).

local navn1 "EMS transport to the ED without primary care physician involvement"
local navn2 "EMS transport with primary care physician involvement"
local navn3 "Non-conveyance"
local navn4 "Other or unresolved pathway"
local xlsx "${AMK_output}/Supplementary_pathways.xlsx"

preserve
    keep year panel N1-N`G' nevner population
    tempfile aar
    save `aar'
    collapse (sum) N1-N`G' nevner population, by(panel)
    generate int year = 9999
    append using `aar'

    * Celler: n (%) og rate per 100 000. Rad 0 er alle forløp.
    generate strL c0 = strofreal(nevner, "%9.0fc")
    generate strL r0 = strofreal(round(100000 * nevner / population), "%9.0fc")
    forvalues g = 1/`G' {
        generate strL c`g' = strofreal(N`g', "%9.0fc") + ///
            " (" + strofreal(100 * N`g' / nevner, "%4.1f") + ")"
        generate strL r`g' = strofreal(round(100000 * N`g' / population), "%9.0fc")
    }
    keep panel year c* r*
    reshape long c r, i(panel year) j(rad)

    * Rateblokk bare for begge sykehus.
    expand 2 if panel == 1, generate(rate)
    generate byte blokk = cond(rate, 4, panel)
    replace c = r if rate
    keep blokk year rad c
    reshape wide c, i(blokk rad) j(year)

    * Overskriftsrad per blokk.
    expand 2 if rad == 0, generate(hode)
    replace rad = -1 if hode
    foreach v of varlist c* {
        replace `v' = "" if hode
    }

    generate strL Category = ""
    replace Category = "BOTH EDs, n (%)"                       if hode & blokk == 1
    replace Category = "TRONDHEIM, n (%)"                         if hode & blokk == 2
    replace Category = "ORKDAL, n (%)"                            if hode & blokk == 3
    replace Category = "BOTH EDs, RATE PER 100,000"            if hode & blokk == 4
    replace Category = "EMS contacts followed by an ED visit"     if rad == 0
    forvalues g = 1/`G' {
        replace Category = "   `navn`g''" if rad == `g'
    }

    sort blokk rad
    order Category c2016-c2025 c9999
    keep Category c2016-c2025 c9999
    label variable Category "Pathway"
    label variable c9999 "2016–2025"
    forvalues y = 2016/2025 {
        label variable c`y' "`y'"
    }
    export excel using "`xlsx'", sheet("Pathways") firstrow(varlabels) cell(A3) replace
restore

local def_ems "EMS contact: EMCC contact with at least one ground ambulance, air ambulance, search and rescue helicopter, ambulance boat or patient transport service with probable attendance or transport."
local def_lege "Primary care physician involvement: physician caller when the event took place at a GP office, OOH service, home or nursing home; GP office or OOH service as event location; transport via a GP office or OOH service; consultation with a primary care physician; or probable OOH physician attendance. EMS transport with primary care physician involvement also includes final EMS delivery to a GP office or OOH service before ED arrival."
local def_annet "Other or unresolved pathway: no EMS delivery recorded up to 60 minutes after ED arrival, or final EMS delivery to a hospital that did not meet the ED delivery criteria, to another known location or to an unknown location."
local def_sf1 "Additional file 2 gives the full definitions."
local forkort "ED = emergency department, EMCC = emergency medical communication centre, EMS = emergency medical services, GP = general practitioner, OOH = out-of-hours."

excel_tabell using "`xlsx'", sheet("Pathways") ///
    title("Additional file 5. Transport pathways for EMS contacts followed by an ED visit, by year of the EMCC contact and ED") ///
    notes("n (%) blocks: percentages use all EMS contacts followed by an ED visit at the same ED and year (or period) as the denominator." ///
        "Rate block: contacts per 100,000 inhabitants in the EMCC catchment area. The 2016–2025 column gives the mean annual rate." ///
        "`def_ems'" ///
        "EMS delivery to the ED: delivery to the hospital of the linked ED visit within 60 minutes before or after ED arrival." ///
        "`def_lege'" "`def_annet'" "`def_sf1'" "`forkort'")

*------------------------------------------------------------------
* 2.2 FIGUR
*------------------------------------------------------------------

label define panel_lbl 1 "A. Rate per 100,000, both EDs" ///
    2 "B. Trondheim, %" 3 "C. Orkdal, %", replace
label values panel panel_lbl
sort panel year

* Flytting av legevakten: én linje per panel, fra 0 til 100 prosent.
generate double x_lv = cond(panel == 2, 2018 + 10.5/12 - 0.5, ///
    cond(panel == 3, 2020 + 2.5/12 - 0.5, .)) if year == 2016
generate byte y0_lv   = 0
generate byte y100_lv = 100

* Arealer for forløpene, med tynne hvite skillelinjer.
local arealer
forvalues g = 1/`G' {
    local lo = cond(`g' == 1, "nedre", "kum`=`g' - 1'")
    local arealer `arealer' (rarea kum`g' `lo' year, sort ///
        fcolor("`farge`g''") lcolor(white) lwidth(vthin))
}

twoway `arealer' ///
    (rspike y100_lv y0_lv x_lv, lcolor(black) lpattern(dash) lwidth(medthin)), ///
    xlabel(2016(1)2025, labsize(large) angle(45)) xtitle("Year", size(large)) ///
    ylabel(, format(%9.0fc) angle(horizontal) labsize(large)) ytitle("") ///
    subtitle(, size(medlarge)) ///
    legend(order(`leg') cols(2) size(medlarge) rowgap(0.5)) ///
    by(panel, cols(3) yrescale legend(on position(6)) note("") title("") ///
        imargin(small) graphregion(color(white))) ///
    plotregion(color(white)) xsize(18) ysize(8)

graph export "${AMK_output}/`fil'.png", replace width(4200)
graph export "${AMK_output}/`fil'.eps", replace