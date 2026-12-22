*! amk_ed_levering: godkjent levering ved koblet ED-sykehus
*------------------------------------------------------------------
* Godkjent levering krever:
* - ED-koblet pasientkontakt
* - EMS-ressurs (bilambulanse, ambulansebåt, ambulansehelikopter,
*   redningshelikopter eller syketransport) med status 2
* - gyldig tidsrekkefølge
* - levering innen ED-vinduet fra ED-ankomst
* - leveringssted ved samme sykehus som det koblede ED-besøket
* Lager avvik_levering_ED_min og lev_ED_linked.
*------------------------------------------------------------------

program define amk_ed_levering
    version 18.0
    syntax, EDVINDU(real)

    assert `edvindu' >= 0
    confirm new variable lev_ED_linked avvik_levering_ED_min
    confirm numeric variable Oppd_ank_levsted_tid linked_ED_time lev_hospital
    confirm variable ED_link linked_ED_hospital lev_tid_ok res_status_row res_type_row
    assert inlist(ED_link, 0, 1)
    assert !missing(linked_ED_time) if ED_link == 1

    generate double avvik_levering_ED_min = ///
        (linked_ED_time - Oppd_ank_levsted_tid) / 60000 ///
        if ED_link == 1 & !missing(linked_ED_time, Oppd_ank_levsted_tid)
    label variable avvik_levering_ED_min ///
        "Linked ED arrival minus recorded delivery, minutes"

    generate byte lev_ED_linked = ED_link == 1 & ///
        res_status_row == 2 & inrange(res_type_row, 1, 5) & ///
        lev_tid_ok == 1 & ///
        !missing(avvik_levering_ED_min) & ///
        abs(avvik_levering_ED_min) <= `edvindu' & ///
        ((linked_ED_hospital == "Trondheim" & lev_hospital == 1) | ///
         (linked_ED_hospital == "Orkdal"    & lev_hospital == 2))
    label variable lev_ED_linked ///
        "Probable delivery at linked ED hospital (shared ED window)"

    quietly count if lev_ED_linked
    display as text "Approved delivery rows at linked hospital: " ///
        as result %12.0f r(N)
end