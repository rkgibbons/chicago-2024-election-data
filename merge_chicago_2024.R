# Merge Chicago 2024 general election turnout and presidential results
# at the ward-precinct level.
# Source files: Chicago Board of Elections exports (stacked by ward).

library(readxl)
library(dplyr)

data_dir <- "~/Downloads"

# The exports stack one block per ward:
#   "Ward N" row, a header row, one row per precinct, then a "Total" row.
# This parses that into a tidy precinct-level data frame.
parse_ward_blocks <- function(path, col_names) {
  raw <- read_excel(path, col_names = FALSE, col_types = "text",
                    .name_repair = "minimal")
  first <- trimws(raw[[1]])
  ward  <- suppressWarnings(as.integer(sub("^Ward\\s+", "", first)))
  ward[!grepl("^Ward\\s+\\d+$", first)] <- NA
  ward  <- cumsum_fill(ward)
  is_precinct <- grepl("^\\d+$", first) & !is.na(ward)
  out <- raw[is_precinct, seq_along(col_names)]
  names(out) <- col_names
  out$ward <- ward[is_precinct]
  out %>%
    mutate(across(everything(), ~ as.numeric(gsub("[,%]", "", .x)))) %>%
    select(ward, everything())
}

# Carry the last non-NA ward number forward
cumsum_fill <- function(x) {
  for (i in seq_along(x)[-1]) if (is.na(x[i])) x[i] <- x[i - 1]
  x
}

turnout <- parse_ward_blocks(
  file.path(data_dir, "chicago_2024_turnout.xls"),
  c("precinct", "registered", "ballots_cast", "turnout_pct")
)

pres <- parse_ward_blocks(
  file.path(data_dir, "chicago_2024_presidential.xls"),
  c("precinct", "pres_total_votes",
    "harris", "harris_pct", "trump", "trump_pct", "rfk", "rfk_pct")
)

# Percent columns come in as e.g. 84.60 -> keep as percentage points
stopifnot(!anyDuplicated(turnout[c("ward", "precinct")]),
          !anyDuplicated(pres[c("ward", "precinct")]))

chicago_2024 <- full_join(turnout, pres, by = c("ward", "precinct")) %>%
  arrange(ward, precinct) %>%
  mutate(
    ward_precinct = sprintf("%02d%03d", ward, precinct),
    pres_rolloff  = ballots_cast - pres_total_votes,   # ballots w/o a pres vote
    harris_share_2party = harris / (harris + trump)
  ) %>%
  select(ward_precinct, ward, precinct, everything())

# ---- Checks ----------------------------------------------------------
cat("Turnout precincts:", nrow(turnout), "| Presidential precincts:", nrow(pres),
    "| Merged:", nrow(chicago_2024), "\n")
cat("Unmatched rows:",
    sum(is.na(chicago_2024$registered) | is.na(chicago_2024$pres_total_votes)), "\n")
cat("City totals - registered:", sum(chicago_2024$registered, na.rm = TRUE),
    " ballots:", sum(chicago_2024$ballots_cast, na.rm = TRUE),
    " pres votes:", sum(chicago_2024$pres_total_votes, na.rm = TRUE),
    " Harris:", sum(chicago_2024$harris, na.rm = TRUE),
    " Trump:", sum(chicago_2024$trump, na.rm = TRUE),
    " RFK:", sum(chicago_2024$rfk, na.rm = TRUE), "\n")

write.csv(chicago_2024, "~/chicago_2024_election/chicago_2024_precinct_merged.csv",
          row.names = FALSE)
