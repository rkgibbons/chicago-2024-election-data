# Build ward- and precinct-level demographics for Chicago (2023 ward map,
# 2023-2024 precincts) and merge with 2024 election results.
#
# Requires: merge_chicago_2024.R has been run (creates the merged CSV).
# Raw inputs in raw/ (downloaded from Chicago Data Portal + TIGER/Line):
#   raw/wards_2023.geojson           Boundaries - Wards (2023-)            p293-wvbd
#   raw/precincts_2023_2024.geojson  Boundaries - Ward Precincts (2023-24) 6piy-vbxa
#   raw/ward_acs_city.csv            ACS 5 Year Data by Ward (2019-23)     awnk-6fvc
#   raw/cook_blocks_2020.gpkg        2020 Census blocks w/ POP20, HOUSING20

suppressPackageStartupMessages({
  library(dplyr); library(tidyr); library(sf); library(tidycensus)
})
sf_use_s2(FALSE)

proj <- "~/chicago_2024_election"
elec <- read.csv(file.path(proj, "chicago_2024_precinct_merged.csv"))

# ======================================================================
# PART 1: Ward-level (n = 50) using the City's ACS-by-ward table
# ======================================================================
# The City apportions tracts to wards by area. Race categories include
# Hispanics (Census convention) except "white_not_hispanic_or_latino".
ward_acs <- read.csv(file.path(proj, "raw/ward_acs_city.csv")) %>%
  transmute(
    ward,
    pop            = total_population,
    pct_white_nh   = 100 * white_not_hispanic_or_latino / pop,
    pct_black      = 100 * black_or_african_american / pop,
    pct_asian      = 100 * asian / pop,
    pct_hispanic   = 100 * hispanic_or_latino / pop,
    hh_total       = under_25_000 + X_25_000_to_49_999 + X_50_000_to_74_999 +
                     X_75_000_to_125_000 + X_125_000,
    pct_hhinc_lt25k  = 100 * under_25_000 / hh_total,
    pct_hhinc_125kp  = 100 * X_125_000 / hh_total,
    pct_age_18_34  = 100 * (male_18_to_24 + male_25_to_34 +
                            female_18_to_24 + female_25_to_34) / pop,
    pct_age_65p    = 100 * (male_65 + female_65) / pop
  )

elec_ward <- elec %>%
  group_by(ward) %>%
  summarise(across(c(registered, ballots_cast, pres_total_votes,
                     harris, trump, rfk), sum), .groups = "drop") %>%
  mutate(turnout_pct = 100 * ballots_cast / registered,
         harris_pct  = 100 * harris / pres_total_votes,
         trump_pct   = 100 * trump  / pres_total_votes,
         harris_share_2party = harris / (harris + trump))

chicago_2024_ward <- left_join(elec_ward, ward_acs, by = "ward")
stopifnot(nrow(chicago_2024_ward) == 50, !anyNA(chicago_2024_ward$pop))
write.csv(chicago_2024_ward, file.path(proj, "chicago_2024_ward_demographics_citytable.csv"),
          row.names = FALSE)
cat("Wrote ward-level file from City ACS table (50 wards)\n")

# ======================================================================
# PART 2: Block -> precinct crosswalk (2020 blocks, by block interior point)
# ======================================================================
precincts <- st_read(file.path(proj, "raw/precincts_2023_2024.geojson"), quiet = TRUE) %>%
  transmute(ward = as.integer(as.numeric(ward)),
            precinct = as.integer(as.numeric(precinct)))
blocks <- st_read(file.path(proj, "raw/cook_blocks_2020.gpkg"), quiet = TRUE) %>%
  st_drop_geometry() %>%
  transmute(block = GEOID20, bg = substr(GEOID20, 1, 12),
            pop20 = POP20, hu20 = HOUSING20,
            lon = as.numeric(INTPTLON20), lat = as.numeric(INTPTLAT20))

block_pts <- st_as_sf(blocks, coords = c("lon", "lat"), crs = 4269) %>%
  st_transform(st_crs(precincts))
xwalk <- st_join(block_pts, precincts, join = st_within) %>%
  st_drop_geometry() %>%
  filter(!is.na(ward))

# Block-group totals are over ALL blocks (incl. those outside Chicago), so a
# BG straddling the city line is correctly split.
bg_tot <- blocks %>% group_by(bg) %>%
  summarise(bg_pop20 = sum(pop20), bg_hu20 = sum(hu20), .groups = "drop")
xwalk <- xwalk %>% left_join(bg_tot, by = "bg") %>%
  mutate(w_pop = ifelse(bg_pop20 > 0, pop20 / bg_pop20, 0),
         w_hu  = ifelse(bg_hu20  > 0, hu20  / bg_hu20,  0))
write.csv(xwalk, file.path(proj, "block_precinct_crosswalk.csv"), row.names = FALSE)

prec_pop <- xwalk %>% group_by(ward, precinct) %>%
  summarise(pop20 = sum(pop20), hu20 = sum(hu20), .groups = "drop")
cat("Crosswalk: ", nrow(xwalk), "blocks ->", nrow(prec_pop), "precincts;",
    "2020 pop assigned =", sum(prec_pop$pop20), "(Chicago 2020 census: 2,746,388)\n")

# ======================================================================
# PART 3: ACS 2019-2023 block groups -> precincts (needs CENSUS_API_KEY)
# ======================================================================
# Counts are apportioned by 2020 block population (person variables) or
# housing units (household variables), then summed to precincts. Shares are
# computed from apportioned counts. Medians can't be apportioned, so mean
# household income = aggregate income / households is used instead.
readRenviron("~/.Renviron")
vars <- c(
  pop        = "B01003_001",
  re_tot     = "B03002_001", white_nh = "B03002_003", black_nh = "B03002_004",
  asian_nh   = "B03002_006", hispanic = "B03002_012",
  ed_tot     = "B15003_001", ba = "B15003_022", ma = "B15003_023",
  prof       = "B15003_024", phd = "B15003_025",
  ten_tot    = "B25003_001", renter = "B25003_003",
  hh         = "B19001_001", agg_inc = "B19025_001",
  pov_tot    = "C17002_001", pov_lt1 = "C17002_002", pov_1_125 = "C17002_003",
  age_tot    = "B01001_001",
  m65_66 = "B01001_020", m67_69 = "B01001_021", m70_74 = "B01001_022",
  m75_79 = "B01001_023", m80_84 = "B01001_024", m85p = "B01001_025",
  f65_66 = "B01001_044", f67_69 = "B01001_045", f70_74 = "B01001_046",
  f75_79 = "B01001_047", f80_84 = "B01001_048", f85p = "B01001_049"
)
hh_vars <- c("ten_tot", "renter", "hh", "agg_inc")   # weight by housing units

acs <- tryCatch(
  get_acs(geography = "block group", state = "IL", county = "Cook",
          variables = vars, year = 2023, survey = "acs5", output = "wide"),
  error = function(e) { message("ACS pull failed: ", conditionMessage(e)); NULL })

if (is.null(acs)) {
  cat("\n*** Skipping precinct demographics: Census API key not working yet.",
      "\n*** Activate the key via the emailed link, then re-run this script.\n")
} else {
  acs_long <- acs %>%
    select(bg = GEOID, ends_with("E")) %>% select(-any_of("NAME")) %>%
    rename_with(~ sub("E$", "", .x), -bg) %>%
    pivot_longer(-bg, names_to = "var", values_to = "est")

  prec_acs <- xwalk %>%
    select(ward, precinct, bg, w_pop, w_hu) %>%
    inner_join(acs_long, by = "bg", relationship = "many-to-many") %>%
    mutate(val = est * ifelse(var %in% hh_vars, w_hu, w_pop)) %>%
    group_by(ward, precinct, var) %>%
    summarise(val = sum(val, na.rm = TRUE), .groups = "drop") %>%
    pivot_wider(names_from = var, values_from = val)

  # Shares from apportioned counts; applied to precincts and (summed) wards
  make_shares <- function(x) {
    x %>% mutate(
      acs_pop        = pop,
      pct_white_nh   = 100 * white_nh / re_tot,
      pct_black_nh   = 100 * black_nh / re_tot,
      pct_asian_nh   = 100 * asian_nh / re_tot,
      pct_hispanic   = 100 * hispanic / re_tot,
      pct_ba_plus    = 100 * (ba + ma + prof + phd) / ed_tot,
      pct_renter     = 100 * renter / ten_tot,
      mean_hh_income = agg_inc / hh,
      pct_below_125pov = 100 * (pov_lt1 + pov_1_125) / pov_tot,
      pct_age_65p    = 100 * (m65_66 + m67_69 + m70_74 + m75_79 + m80_84 + m85p +
                              f65_66 + f67_69 + f70_74 + f75_79 + f80_84 + f85p) / age_tot
    ) %>%
    select(any_of(c("ward", "precinct")), acs_pop, starts_with("pct_"), mean_hh_income)
  }

  prec_demo <- make_shares(prec_acs) %>% left_join(prec_pop, by = c("ward", "precinct"))
  chicago_2024_precinct <- elec %>%
    left_join(prec_demo, by = c("ward", "precinct")) %>%
    mutate(reg_per_capita = registered / acs_pop)   # registrants per ACS resident
  write.csv(chicago_2024_precinct,
            file.path(proj, "chicago_2024_precinct_demographics.csv"), row.names = FALSE)
  cat("Wrote precinct-level file:", nrow(chicago_2024_precinct), "precincts;",
      sum(is.na(chicago_2024_precinct$acs_pop)), "with no demographic match\n")

  # Ward level built from the same apportioned counts (replaces City table,
  # whose income buckets cover only ~half of Chicago households)
  ward_demo <- prec_acs %>% select(-precinct) %>%
    group_by(ward) %>% summarise(across(everything(), sum), .groups = "drop") %>%
    make_shares()
  chicago_2024_ward <- left_join(elec_ward, ward_demo, by = "ward")
  write.csv(chicago_2024_ward, file.path(proj, "chicago_2024_ward_demographics.csv"),
            row.names = FALSE)
  cat("Rewrote ward-level file from ACS block groups (50 wards)\n")
}
