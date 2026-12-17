# Provide a summary of the bds records without a landings fish ticket in Washington
# in recent years

devtools::load_all()

grep_pacfin <- "PacFIN.+FT.+RData"
load(dir_recent(
  dir = here::here("data-raw", "Commercial", "pacfin", "PacFIN bds"),
  pattern = "PacFIN.LCOD.bds.+RData"
))
load(
  dir_recent(
    dir = here::here("data-raw", "Commercial", "pacfin", "PacFIN landings"),
    pattern = grep_pacfin
  )
)

bds_clean <- pacfintools::cleanPacFIN(
  Pdata = bds.pacfin,
  # Keep commercial on-board (C), market (M), and blank samples based on SAMPLE_TYPE
  # C: there are records in WA from 1978-1984
  # S: majority of these records are from OR all collected in 1994 and after
  keep_sample_type = c("C", "M"),
  # Filtering out samples from MSC (5)
  keep_gears = c("HKL", "MID", "NET", "POT", "TWL", "TWS", "TLS"),
  # remove the limited apical (336) and total lengths (664)
  keep_length_type = c("F", "U"),
  # there are some limited ages that are only BB (59) or BB-T (489) cross read
  # all of these samples occur in CA which has limited ages, so consider
  # keeping them for now
  keep_age_method = c("B", "T"),
  clean = TRUE,
  verbose = TRUE
)

# Define the areas and fleets
bds_clean <- bds_clean |>
  dplyr::mutate(
    area = dplyr::if_else(
      !is.na(port_latitude) & port_latitude < 40.1667,
      "South",
      "North"
    ),
    fleet = use_fleetabb(geargroup),
    stratification = paste(state, fleet, sep = ".")
  )

# Filter down to Washington only for records without trip weights
bds_clean$Trip_Sampled_Lbs <- dplyr::coalesce(
  bds_clean[["EXPANDED_SAMPLE_WEIGHT"]],
  bds_clean[["WEIGHT_OF_LANDING_LBS"]]
)

landings_by_fish_ticket <- catch.pacfin |>
  dplyr::filter(AGENCY_CODE == "W") |>
  dplyr::summarise(
    # the year and agency code is not necessary but I wanted to 
    # confirm unique ftid across all years and states
    .by = c(LANDING_YEAR, AGENCY_CODE, FTID),
    trip_weight_lbs = sum(LANDED_WEIGHT_LBS)
  ) |>
  dplyr::rename(
    year = LANDING_YEAR,
  ) |>
  dplyr::mutate(
    state = "WA"
  ) |>
  dplyr::select(-AGENCY_CODE)

bds_catch_joined <- dplyr::left_join(
  x = bds_clean |> dplyr::filter(year >= 1981, state == "WA", !is.na(FTID)),
  y = landings_by_fish_ticket,
  by = c("FTID", "state", "year")
) |>
  dplyr::mutate(
    WEIGHT_OF_LANDING_LBS_original = WEIGHT_OF_LANDING_LBS,
    WEIGHT_OF_LANDING_LBS = dplyr::if_else(
      !is.na(WEIGHT_OF_LANDING_LBS_original), WEIGHT_OF_LANDING_LBS_original,
      trip_weight_lbs
    )
  )

bds_catch_na_records <- bds_catch_joined |>
  dplyr::filter(is.na(WEIGHT_OF_LANDING_LBS)) |>
  dplyr::summarise(
    .by = c(SAMPLE_YEAR, SAMPLE_MONTH, SAMPLE_DAY, AGENCY_PORT_CODE, FTID),
    n_sample = sum(!is.na(lengthcm))
  )
write.csv(
  bds_catch_na_records,
  file = here::here("data_output", "Commercial", "washington_bds_records_missing_landings_ftid.csv"),
  row.names = FALSE
)
