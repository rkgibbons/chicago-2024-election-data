# Chicago 2024 General Election: Precinct & Ward Data

2024 presidential results and turnout for Chicago, merged with demographics from the
American Community Survey (ACS) 2019–2023 5-year estimates.

| File | Unit | Rows |
|---|---|---|
| `chicago_2024_precinct_demographics.csv` | Ward-precinct (2023–2024 precinct map) | 1,291 |
| `chicago_2024_ward_demographics.csv` | Ward (2023 ward map) | 50 |

## Variables

**Identifiers:** `ward`, `precinct`, `ward_precinct` (precinct file only; WWPPP code, e.g. 1001 = ward 1, precinct 1)

**Election (Chicago Board of Elections):**
- `registered`, `ballots_cast`, `turnout_pct` (ballots / registered × 100)
- `pres_total_votes`, `harris`, `trump`, `rfk` (vote counts); `harris_pct`, `trump_pct`, `rfk_pct` (% of presidential votes)
- `harris_share_2party`: Harris / (Harris + Trump), as a proportion
- `pres_rolloff` (precinct file): ballots cast with no presidential vote

**Demographics (ACS 2019–2023):**
- `acs_pop`: estimated population
- `pct_white_nh`, `pct_black_nh`, `pct_asian_nh`: non-Hispanic race shares (%)
- `pct_hispanic`: Hispanic/Latino share (%)
- `pct_ba_plus`: % of adults 25+ with a bachelor's degree or higher
- `pct_renter`: % of occupied housing units that are renter-occupied
- `mean_hh_income`: mean household income (aggregate income / households)
- `pct_below_125pov`: % of people below 125% of the federal poverty line
- `pct_age_65p`: % aged 65+
- `pop20`, `hu20` (precinct file): 2020 Census population and housing units
- `reg_per_capita` (precinct file): registered voters / ACS population

## How the demographics were built

The Census does not report data for wards or precincts. ACS block-group counts were
apportioned to 2020 Census blocks in proportion to block population (person variables)
or housing units (household variables). Each block was assigned to the precinct containing
its interior point. The block counts were then summed to precincts and wards, and the
percentages were computed from those sums.

**Caveat:** These are estimates with real measurement error, especially for small
precincts. ACS sampling error is large at the block-group level, and the apportioning
adds more. Some values are implausible. For example, 36 precincts have more registered
voters than estimated residents (`reg_per_capita` > 1), and some shares are exactly 0 or 100.
This is aggregate data, so be careful about drawing conclusions about individual voters
(the ecological fallacy).

## Sources

- Election results: Chicago Board of Election Commissioners, November 5, 2024 General Election
- Precinct and ward boundaries: City of Chicago Data Portal (`6piy-vbxa`, `p293-wvbd`)
- Demographics: U.S. Census Bureau, ACS 2019–2023 5-year estimates (block groups), via `tidycensus`
- Block population weights: 2020 Census TIGER/Line tabulation blocks (`POP20`, `HOUSING20`)

## Reproducing

`merge_chicago_2024.R` parses and merges the Board of Elections spreadsheets.
`build_demographics.R` builds the demographics. It needs the boundary files in `raw/`
(not included) and a free [Census API key](https://api.census.gov/data/key_signup.html).
