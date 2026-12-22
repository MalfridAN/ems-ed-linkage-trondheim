*------------------------------------------------------------------
* 02 ED CLEAN: RENSING OG OPPTELLING TIL FLYTSKJEMA
*------------------------------------------------------------------
* Utdata: ${AMK_ED_clean}, ett ED-besøk per PID og ankomsttid.
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

use "${AMK_ED_raw}", clear

*------------------------------------------------------------------
* 1. IDENTIFIKATOR, ÅR OG SYKEHUS
*------------------------------------------------------------------

generate long ED_row = _n
label variable ED_row "Unique ED record identifier"

generate int year = year(dofc(Inn))
label variable year "Calendar year"

confirm string variable Sykehus

generate str12 ED_hospital = ""
replace ED_hospital = "Orkdal" if ustrregexm(ustrlower(Sykehus), "orkdal")
replace ED_hospital = "Trondheim" if ED_hospital == "" & ///
    ustrregexm(ustrlower(Sykehus), "øya|trondheim")
label variable ED_hospital "Hospital of ED visit"

* Stopp dersom noen sykehusnavn ikke er gjenkjent.
quietly count if ED_hospital == ""
if r(N) > 0 {
    display as error "Disse sykehusnavnene må grupperes:"
    tabulate Sykehus if ED_hospital == "", missing
    exit 459
}

*------------------------------------------------------------------
* 2. PID: TEKSTFORMAT OG MANGLENDE VERDIER
*------------------------------------------------------------------

capture confirm numeric variable PID
if _rc == 0 {
    tostring PID, replace format(%18.0f)
}

replace PID = ustrtrim(PID)
replace PID = "" if inlist(PID, ".", "-", "0")

generate byte missing_PID = missing(PID)
tabulate ED_hospital missing_PID, row missing

* Manglende PID per år og sykehus.
preserve
generate long ED_visits = 1
collapse (sum) ED_visits ED_missing_PID = missing_PID, by(ED_hospital year)
generate double percent_missing_PID = 100 * ED_missing_PID / ED_visits
format ED_visits ED_missing_PID %12.0f
format percent_missing_PID %9.2f
sort ED_hospital year
list ED_hospital year ED_visits ED_missing_PID percent_missing_PID, ///
    noobs sepby(ED_hospital) abbreviate(32)
restore

*------------------------------------------------------------------
* 3. EKSKLUSJONER OG OPPTELLING
*------------------------------------------------------------------
* Trinn 1: alle rådata, inkludert duplikater.
* Trinn 2: etter fjerning av manglende PID.
* Trinn 3: etter fjerning av duplikater på PID og Inn.
*          Første rad i rådata (lavest ED_row) beholdes.

forvalues s = 1/3 {

    if `s' == 2 {
        drop if missing_PID
    }

    if `s' == 3 {
        duplicates report PID Inn

        bysort PID Inn (ED_hospital): generate byte dup_ulikt_sykehus = ///
            ED_hospital[1] != ED_hospital[_N]
        display as text "Rader i duplikatgrupper med ulikt sykehus:"
        count if dup_ulikt_sykehus
        drop dup_ulikt_sykehus

        bysort PID Inn (ED_row): keep if _n == 1
    }

    local N_total`s' = _N
    foreach site in Orkdal Trondheim {
        quietly count if ED_hospital == "`site'"
        local `site'`s' = r(N)
    }
}

*------------------------------------------------------------------
* 4. ALDER, KJØNN OG LAGRING
*------------------------------------------------------------------

destring Alder, replace

* Alder over 100 settes til 100.
count if Alder > 100 & !missing(Alder)
replace Alder = 100 if Alder > 100 & !missing(Alder)

generate byte age_group = irecode(Alder, 17, 66, 79) + 1 if Alder >= 0 & !missing(Alder)
label define age_group 1 "0-17 years" 2 "18-66 years" 3 "67-79 years" 4 "80+ years", replace
label values age_group age_group
label variable age_group "Age group"

tabulate Kjonn, missing
generate byte sex = 1 if Kjonn == "K"
replace sex = 2 if Kjonn == "M"
label define sex 1 "Female" 2 "Male", replace
label values sex sex
label variable sex "Sex"

keep PID year Inn Hastegrad Hastegrad_nr Sykehus ED_hospital ///
    Alder Kjonn age_group sex ED_row

isid ED_row
isid PID Inn
assert inlist(ED_hospital, "Trondheim", "Orkdal")

sort PID Inn
compress
save "${AMK_ED_clean}", replace

*------------------------------------------------------------------
* 5. TABELL TIL FLYTSKJEMA
*------------------------------------------------------------------

tempname flow
tempfile flow_results

postfile `flow' byte step str60 stage long Orkdal Trondheim Total ///
    using `flow_results', replace

post `flow' (1) ("Raw ED records, including duplicates") ///
    (`Orkdal1') (`Trondheim1') (`N_total1')
post `flow' (2) ("Excluded: missing PID") ///
    (`Orkdal1' - `Orkdal2') (`Trondheim1' - `Trondheim2') (`N_total1' - `N_total2')
post `flow' (3) ("ED records after excluding missing PID") ///
    (`Orkdal2') (`Trondheim2') (`N_total2')
post `flow' (4) ("Excluded: duplicate PID and arrival time") ///
    (`Orkdal2' - `Orkdal3') (`Trondheim2' - `Trondheim3') (`N_total2' - `N_total3')
post `flow' (5) ("Final ED visits after removing duplicates") ///
    (`Orkdal3') (`Trondheim3') (`N_total3')

postclose `flow'

preserve
use `flow_results', clear
format Orkdal Trondheim Total %12.0f
display as text "TALL TIL ED-FLYTSKJEMA"
list stage Orkdal Trondheim Total, noobs separator(0) abbreviate(60)
restore