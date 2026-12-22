*------------------------------------------------------------------
* 06 DESKRIPTIVT: AMK-PASIENTKONTAKTER MED EMS-RESPONS
*------------------------------------------------------------------
* Én rad per AMK-pasientkontakt med EMS-respons.
* 1. Tall til flytskjema.
* 2. Tid til ED og manglende verdier.
* 3. Kategorier for tabellene.
* 4. Tabell 2: EMS-kontakter fulgt av ED-besøk, etter tidsperiode.
* Kategorier sorteres etter antall i totalkolonnen i hver tabell.
*------------------------------------------------------------------

version 18.0
set more off

if "${AMK_project}" == "" {
    display as error "Kjør først 00_master.do oppsett."
    exit 198
}

local tabellfil "${AMK_output}/Table_1_EMCC_characteristics.xlsx"

* Radrekkefølge: kategorier etter antall, Other/Others/Other/unknown sist.
capture program drop rad_rekkefolge
program define rad_rekkefolge, rclass
    syntax varlist
    local rader
    foreach tv of local varlist {
        preserve
            keep `tv'
            drop if missing(`tv')
            contract `tv', freq(n)
            decode `tv', generate(navn)
            generate byte is_other = inlist(ustrlower(navn), "other", "others", "other/unknown")
            gsort is_other -n `tv'
            forvalues j = 1/`=_N' {
                local rader `rader' `=`tv'[`j']'.`tv'
            }
        restore
    }
    return local rader `rader'
end

*------------------------------------------------------------------
* 1. FLYTSKJEMA
*------------------------------------------------------------------

* Studiepopulasjon: kontakter med EMS-respons.
use "${AMK_contacts}", clear
isid AMK_contact
assert EMS_respons == 1
assert inlist(ED_link, 0, 1)
assert inrange(year, 2016, 2025)

local N_contacts = _N
quietly count if ED_link
local N_linked = r(N)

display as text _newline "=================================================="
display as text "FLOWCHART 2016-2025"
display as text "=================================================="
display as text "EMCC contacts with an EMS response:      " as result %12.0fc `N_contacts'
display as text "  Followed by an ED visit within 12 h:   " as result %12.0fc `N_linked' ///
    as text " (" as result %4.1f 100 * `N_linked' / `N_contacts' as text "%)"
display as text "  Not followed by an ED visit:           " as result %12.0fc `N_contacts' - `N_linked'
display as text "=================================================="

*------------------------------------------------------------------
* 2. TID TIL ED OG MANGLENDE VERDIER
*------------------------------------------------------------------

summarize time_to_ED_hours if ED_link, detail
summarize age, detail

foreach v in year age sex Hend_kommune_group Response_priority ///
    Henv_innringer_group Hend_gr_sted_group Hend_type_group {
    quietly count if missing(`v')
    local N_mis = r(N)
    quietly count if missing(`v') & ED_link
    display as text %-24s "`v'" ///
        as text " missing totalt = "       as result %10.0f `N_mis' ///
        as text "; med ED-kobling = "     as result %10.0f r(N) ///
        as text "; uten ED-kobling = "    as result %10.0f `N_mis' - r(N)
}

*------------------------------------------------------------------
* 3. KATEGORIER FOR TABELLENE
*------------------------------------------------------------------

* Kommuner utenom Trondheim og Orkland samles.
replace Hend_kommune_group = "Other" if ///
    !inlist(Hend_kommune_group, "Trondheim", "Orkland")

* Hendelsestyper utenom de ni vanligste blant alle EMS-kontakter samles.
preserve
    keep if !missing(Hend_type_group)
    contract Hend_type_group, freq(antall)
    gsort -antall Hend_type_group
    local ovrige ""
    if _N > 9 {
        quietly levelsof Hend_type_group in 10/l, local(ovrige)
    }
restore

foreach t of local ovrige {
    quietly replace Hend_type_group = "Others" if Hend_type_group == `"`t'"'
}

* Tidsperioder.
generate byte period = 1 + (year >= 2020) + (year >= 2023)
label define period_lbl 1 "2016-2019" 2 "2020-2022" 3 "2023-2025", replace
label values period period_lbl

* Variabler og etiketter i tabellene.
local categorical sex Hend_kommune_group Response_priority ///
    Henv_innringer_group Hend_gr_sted_group Hend_type_group

local lab_age                  "Age"
local lab_sex                  "Sex"
local lab_Hend_kommune_group   "Municipality"
local lab_Response_priority    "Response priority"
local lab_Henv_innringer_group "Contact initiator"
local lab_Hend_gr_sted_group   "Event location"
local lab_Hend_type_group      "Event type"

label variable age "`lab_age'"

* Tekstvariabler kodes som faktorvariabler.
local tablevars
foreach v of local categorical {
    capture confirm string variable `v'
    if _rc == 0 {
        encode `v', generate(cat_`v')
        local tv cat_`v'
    }
    else {
        local tv `v'
    }
    label variable `tv' "`lab_`v''"
    local tablevars `tablevars' `tv'
}

local factor_variables
foreach tv of local tablevars {
    local factor_variables `factor_variables' i.`tv'
}

local definisjon "EMS contacts: EMCC contacts with an EMS response, defined as at least one ground ambulance, ambulance boat, air ambulance, search and rescue helicopter or patient transport service with probable attendance or transport. Age is presented as median [Q1–Q3]. Categorical variables are presented as n (%)."

*------------------------------------------------------------------
* 4. TABELL 2: EMS-KONTAKTER FULGT AV ED-BESØK, ETTER TIDSPERIODE
*------------------------------------------------------------------

keep if ED_link

rad_rekkefolge `tablevars'
local rader `r(rader)'

local missing_note ""
foreach v in age `categorical' {
    quietly count if missing(`v')
    if r(N) > 0 {
        local entry = ustrlower("`lab_`v''") + " (n = `=strtrim(string(r(N), "%12.0fc"))')"
        local missing_note = cond("`missing_note'" == "", "`entry'", "`missing_note', `entry'")
    }
}
local note "`definisjon'"
if "`missing_note'" != "" local note "`note' Missing values were recorded for `missing_note'."

dtable age `factor_variables', ///
    by(period, notests) ///
    continuous(age, statistics(q2 iqi)) ///
    define(iqi = q1 q3, delimiter("–")) ///
    sformat("[%s]" iqi) ///
    factor(, statistics(fvfrequency fvpercent)) ///
    nformat(%12.0fc frequency fvfrequency) ///
    nformat(%9.0f q1 q2 q3) ///
    nformat(%9.1f fvpercent) ///
    title("Table 2. Characteristics of EMS contacts followed by an ED visit within 12 hours, by time period") ///
    note("`note'")

collect style row stack, nobinder
collect layout (var[_N age `rader']) (period[.m 1 2 3]#result)
collect preview

collect export "`tabellfil'", sheet("Table_period") replace

*------------------------------------------------------------------
* 5. KOLONNEBREDDE
*------------------------------------------------------------------
* Tittel og fotnote lages av dtable; bare bredden settes her.

excel_tabell using "`tabellfil'", sheet("Table_period") start(2)