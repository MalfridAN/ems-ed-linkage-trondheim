*! excel_tabell: kolonnebredde, tittel og fotnoter i et eksportert Excel-ark
*------------------------------------------------------------------
* Tabellen må starte i rad start() (overskrifter), standard rad 3.
* Bredde: tekstlengde fra overskriftsraden og ned, minst 10 og høyst 60 tegn.
* Tittel skrives i A1. Fotnoter skrives fra andre rad under tabellen.
* Kalles utenfor preserve.
*------------------------------------------------------------------

program define excel_tabell
    version 18.0
    syntax using/, SHEET(string) [TITLE(string) NOTES(string asis) START(integer 3)]

    confirm file "`using'"

    preserve
    quietly import excel "`using'", sheet("`sheet'") cellrange(A`start') allstring clear
    local siste = `start' + _N - 1

    mata: amk_xl = xl()
    mata: amk_xl.load_book(st_local("using"))
    mata: amk_xl.set_sheet(st_local("sheet"))
    local k = 0
    foreach v of varlist _all {
        local ++k
        tempvar lengde
        quietly generate long `lengde' = ustrlen(`v')
        quietly summarize `lengde', meanonly
        local bredde = min(60, max(10, ceil(r(max) * 1.1 + 2)))
        mata: amk_xl.set_column_width(`k', `k', `bredde')
        drop `lengde'
    }
    mata: amk_xl.close_book()
    restore

    if `"`title'`notes'"' == "" exit

    putexcel set "`using'", sheet("`sheet'") modify open
    if `"`title'"' != "" putexcel A1 = `"`title'"', bold
    local r = `siste' + 2
    foreach n of local notes {
        putexcel A`r' = `"`n'"'
        local ++r
    }
    putexcel save
    putexcel clear
end