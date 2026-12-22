*------------------------------------------------------------------
* 00_MASTER: FELLES OPPSETT OG KJØREREKKEFØLGE
* AMK og akuttmottak, 2016–2025
*------------------------------------------------------------------
* Kjør hele filen:      do "Kode/Do-filer/00_master.do"
* Kjør ett trinn:       do "Kode/Do-filer/00_master.do" analyse1
*
* alle         = alle trinn
* oppsett      = bare filstier
* clean        = rensing av AMK- og ED-data (01, 02)
* link         = kobling AMK–ED for EMS-kontakter (03)
* transport    = klassifisering av transportressurser (04)
* analyser     = alle trinn etter transport (05–09)
* aggregert    = årlige aggregerte data (05)
* deskriptivt  = deskriptive tabeller (06)
* analyse1     = standardiserte rater og justert IRR (07)
* analyse2     = ressursbruk og transportforløp (08)
* figurer      = figurer (09)
* sensitivitet = koblingsvindu og sensitivitetsanalyser (99)
*------------------------------------------------------------------

version 18.0
clear all
set more off
set varabbrev off

args steg
if "`steg'" == "" local steg alle
local valg alle oppsett clean link transport analyser aggregert ///
    deskriptivt analyse1 analyse2 figurer sensitivitet

if !`: list steg in valg' {
    display as error "Ukjent trinn: `steg'. Velg: `valg'"
    exit 198
}

*------------------------------------------------------------------
* 1. FILSTIER
*------------------------------------------------------------------

* Prosjektmappe: endres til lokal sti.
global AMK_project "C:/path/to/project"

global AMK_do          "${AMK_project}/Kode/Do-filer"
global AMK_raw         "${AMK_project}/Data/Rådata"
global AMK_generated   "${AMK_project}/Data/Genererte filer"
global AMK_output      "${AMK_project}/Output"
global AMK_logs        "${AMK_output}/Logger"
adopath ++             "${AMK_project}/Kode/Program"

* Inndata
global AMK_raw16       "${AMK_raw}/2016_2020 AMK kontakter.xlsx"
global AMK_raw21       "${AMK_raw}/2021_2025 AMK kontakter.xlsx"
global AMK_ED_raw      "${AMK_raw}/ADB_ASAP.dta"
global AMK_population  "${AMK_generated}/Befolkningsgrunnlag alder og kjønn.xlsx"

* Genererte datasett
global AMK_clean              "${AMK_generated}/AMK kontakter 2016-2025.dta"
global AMK_ED_clean           "${AMK_generated}/ADB_ASAP_clean.dta"
global AMK_contacts           "${AMK_generated}/AMK_contacts_linked.dta"
global AMK_resources          "${AMK_generated}/AMK_resources_linked.dta"
global AMK_transport_rows     "${AMK_generated}/AMK_transport_rows.dta"
global AMK_transport_contacts "${AMK_generated}/AMK_transport_contacts.dta"
global AMK_annual             "${AMK_generated}/AMK_annual.dta"
global AMK_annual_std         "${AMK_generated}/AMK_annual_standardised.dta"

cd "${AMK_project}"

capture mkdir "${AMK_generated}"
capture mkdir "${AMK_output}"
capture mkdir "${AMK_logs}"

if "`steg'" == "oppsett" {
    display as text "Filstier er satt."
    exit
}

*------------------------------------------------------------------
* 2. LOGG
*------------------------------------------------------------------

capture log close amk_master
log using "${AMK_logs}/AMK_master_`steg'.log", text replace name(amk_master)

*------------------------------------------------------------------
* 3. KJØRING
*------------------------------------------------------------------

if inlist("`steg'", "alle", "clean") {
    do "${AMK_do}/01_AMK clean.do"
    do "${AMK_do}/02_ADB_ASAP clean.do"
}

if inlist("`steg'", "alle", "link") {
    do "${AMK_do}/03_Link.do"
}

if inlist("`steg'", "alle", "transport") {
    do "${AMK_do}/04_transportressurser.do"
}

if inlist("`steg'", "alle", "analyser", "aggregert") {
    do "${AMK_do}/05_Aggregere data.do"
}

if inlist("`steg'", "alle", "analyser", "deskriptivt") {
    do "${AMK_do}/06_Deskriptivt.do"
}

if inlist("`steg'", "alle", "analyser", "analyse1") {
    do "${AMK_do}/07_Analyse 1 IRR EMS.do"
}

if inlist("`steg'", "alle", "analyser", "analyse2") {
    do "${AMK_do}/08_Analyse 2 ressursbruk.do"
}

if inlist("`steg'", "alle", "analyser", "figurer") {
    do "${AMK_do}/09_Figurer.do"
}

if inlist("`steg'", "alle", "sensitivitet") {
    do "${AMK_do}/99_Sensitivitetsanalyse kobling tidsintervall.do"
}

display as text "Ferdig: `steg'"
log close amk_master