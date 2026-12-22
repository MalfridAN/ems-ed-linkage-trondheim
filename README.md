# EMS contacts followed by an emergency department visit, Trondheim 2016–2025

Stata code for data cleaning, record linkage, classification and analysis in the study of EMS contacts at Trondheim EMCC followed by a visit to the EDs at St. Olav's hospital (Trondheim) and Orkdal hospital, 2016–2025.

The data contain patient information and cannot be shared. The code is published so that readers can see how each definition and result was produced.

## Requirements

- Stata 18 or later. All do-files set `version 18.0`.
- No user-written packages from SSC. Two small programs are included in `Kode/Program/` (see below).

## Setup

1. Set the project folder in section 1 of `00_master.do`:
   ```stata
   global AMK_project "C:/path/to/project"
   ```
   All other paths are defined relative to this folder.
2. Place the raw data as named in `00_master.do`:
   - EMCC extracts: `Data/Rådata/2016_2020 AMK kontakter.xlsx` and `Data/Rådata/2021_2025 AMK kontakter.xlsx`
   - ED visits: `Data/Rådata/ADB_ASAP.dta`
   - Population by year, single year of age and sex: `Data/Genererte filer/Befolkningsgrunnlag alder og kjønn.xlsx`

## Running the code

Run everything:
```stata
do "Kode/Do-filer/00_master.do"
```
Run one step:
```stata
do "Kode/Do-filer/00_master.do" <step>
```
Steps: `oppsett`, `clean`, `link`, `transport`, `analyser`, `aggregert`, `deskriptivt`, `analyse1`, `analyse2`, `figurer`, `sensitivitet`. Later steps use datasets saved by earlier steps, so run the steps in order the first time.

Comments in the code are in Norwegian. Variable labels and output tables are in English.

## Files

### Do-files (`Kode/Do-filer/`)

| File | What it does | Main output |
|---|---|---|
| `00_master.do` | Paths, log and run order | – |
| `01_AMK clean.do` | Imports and cleans EMCC records; event-level exclusions; defines resource status (registered, probable attendance, probable transport), delivery destinations, transport via GP office or OOH service, OOH physician attendance, consultations and EMS transport to the orthopaedic injury unit | Cleaned EMCC action rows; numbers for the EMCC side of Fig. 1 (log) |
| `02_ADB_ASAP clean.do` | Cleans ED visits; removes visits without PID and duplicates on PID and arrival time | Cleaned ED visits; numbers for the ED side of Fig. 1 (log) |
| `03_Link.do` | Runs the linkage for EMS contacts with a 12-hour window | Linked contact and action-row files |
| `03_Link_felles.do` | Linkage, called by `03_Link.do` and `99`: each ED visit is linked to the latest EMS contact for the same patient within the window before arrival; each contact keeps its first linked visit | Linkage numbers for Fig. 1 (log) |
| `04_transportressurser.do` | Classifies delivery to the ED, final EMS delivery, primary care physician involvement and the four transport pathways | Transport files (action rows and one row per contact) |
| `05_Aggregere data.do` | Annual counts, proportions and observed rates with exact Poisson CIs | Annual dataset |
| `06_Deskriptivt.do` | Characteristics of EMS contacts followed by an ED visit, by time period | Table 2 |
| `07_Analyse 1 IRR EMS.do` | Direct age- and sex-standardised rates; Poisson regression (IRR) adjusted for five-year age group, sex and their interaction | IRR table; Additional file 3 |
| `08_Analyse 2 ressursbruk.do` | Resource use and pathways | Table 3; Additional files 4 and 6 |
| `09_Figurer.do` | Figures and pathway table | Fig. 2; Fig. 3; Additional file 5 |
| `99_Sensitivitetsanalyse kobling tidsintervall.do` | Cumulative proportion linked by window length (1–24 hours); repeats linkage and IRR analysis with 6- and 24-hour windows, without secondary missions, without patients younger than 18 years, and counting EMS transport to the orthopaedic injury unit as an ED visit; proportion with delivery to the ED by delivery window (0–240 minutes) | Additional file 1; linkage-window curve (PNG); delivery-window table (log) |

### Programs (`Kode/Program/`)

| File | What it does |
|---|---|
| `amk_ed_levering.ado` | Defines delivery to the ED: delivery to the hospital of the linked ED visit within the ED time window (60 minutes) before or after ED arrival |
| `excel_tabell.ado` | Adds title, notes and column widths to exported Excel tables |

## Where the definitions are

Each definition is made in one place:

| Definition | File and section |
|---|---|
| Event-level exclusions | `01`, section 5 |
| Delivery destination (hospital, GP office or OOH service, orthopaedic injury unit, unknown) and transport via GP office or OOH service | `01`, section 9 |
| Resource status: registered, probable attendance, probable transport | `01`, section 10 |
| OOH physician attendance and consultations (primary care physician, hospital specialist) | `01`, section 11 |
| EMS response and linkage | `03_Link_felles.do` |
| Delivery to the ED | `Program/amk_ed_levering.ado` |
| Final EMS delivery, primary care physician involvement and transport pathways | `04`, sections 2, 3 and 6 |

Additional file 2 describes the same definitions in words.
