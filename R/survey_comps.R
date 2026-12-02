#' Generate survey length and age comps for lingcod
#'
#' @details This function is a wrapper for get_raw_comps() and other similar functions from `nwfscSurvey`. It produces raw and expanded length and age comps plus CAAL for north and south lingcod stocks.
#' @param setup A dataframe of which sexes, areas, and datasets you want comps for.
#' @param strata_wcgbts Dataframe of stratum boundaries for WCGBTS
#' @param strata_triennial_early Dataframe of stratum boundaries for Triennial early period (1980-1986)
#' @param strata_triennial_late Dataframe of stratum boundaries for Triennial late period (1989-2004)
#' @param len_bins Numeric vector of length bins
#' @param age_bins Numeric vector of age bins
#' @param lat_cutoff Latitude cutoff between south and north; defaults to breaks_lat["40-10"] which is 40.166667 (four 6's!)
#' @param month Month for SS3 comps; default is 7 for lingcod
#' @param ageerr Number of ageing error vector to apply to the age data. Defaults to 1.
#' @param input_n_method Sample size method; defaults to "stewart_hamel"
#' @param base_dir Base directory to save CSVs (default: "data-raw"). Set to NULL for in-memory only.
#'
#' @return A nested list of comps: results[[dataset]][[area]]. Also creates image files of plots showing age and length comps in the same dir.
#'
#' @example
#' survey_comps(setup = comps_setup[1,]) # does comps just for the top row of the design dataframe (north, WCGBTS)

survey_comps <- function(
  setup = comps_setup,
  strata_wcgbts = NULL,
  strata_triennial_early = NULL,
  strata_triennial_late = NULL,
  len_bins = seq(10, 130, by = 2), # have to hard code these for the defaults
  age_bins = seq(0, 20, by = 1),
  lat_cutoff = breaks_lat["40-10"],
  month = 7,
  ageerr = 1,
  input_n_method = "stewart_hamel",
  base_dir = "data-raw"
) {
  if (
    is.null(strata_wcgbts) ||
      is.null(strata_triennial_early) ||
      is.null(strata_triennial_late)
  ) {
    stop(
      "Missing required strata: strata_wcgbts, strata_triennial_early, and strata_triennial_late must be provided."
    )
  }

  if (any(is.na(len_bins)) | any(is.na(age_bins))) {
    stop(
      "Some or all length or age bins are missing; please make sure they are defined and try again."
    )
  }

  results <- list()

  # Loop through surveys and comp types
  for (i in 1:nrow(setup)) {
    row_cfg <- setup[i, ]
    ds <- row_cfg$dataset
    ar <- row_cfg$area

    # within loop adjust the input_n_method;
    # should be "total_samples" if it's hook and line and "stewart_hamel" if anything else
    curr_input_n_method <- ifelse(ds == "HKL", "total_samples", input_n_method)

    cat("\n----------------------------------------\n")
    cat("Processing:", ds, "| Area:", ar, "\n")
    cat("----------------------------------------\n")

    # Prepare survey-specific bio data, catch, and fleet number
    if (ds == "WCGBTS") {
      fleet_num <- get_fleet("WC")$num
      bio_l <- bio.WCGBTS
      bio_a <- bio.WCGBTS
      catch_df <- catch.WCGBTS
      input_n_method <- curr_input_n_method
    } else if (ds == "Triennial") {
      fleet_num <- get_fleet("Tri")$num
      bio_l <- bio.Triennial$length_data[
        grepl(
          "lingcod",
          bio.Triennial$length_data$Common_name,
          ignore.case = TRUE
        ),
      ]
      bio_a <- bio.Triennial$age_data[
        grepl(
          "lingcod",
          bio.Triennial$age_data$Common_name,
          ignore.case = TRUE
        ),
      ]
      catch_df <- catch.Triennial[
        grepl("lingcod", catch.Triennial$Common_name, ignore.case = TRUE),
      ]
      input_n_method <- curr_input_n_method
    } else if (ds == "HKL") {
      fleet_num <- get_fleet("Hook")$num
      hkl_bio <- bio.HKL$bio_data
      hkl_bio$Latitude_dd <- hkl_bio$drop_latitude_degrees
      hkl_bio$trawl_id <- seq_len(nrow(hkl_bio))
      hkl_bio$year <- as.numeric(as.character(hkl_bio$year))
      bio_l <- hkl_bio
      bio_a <- hkl_bio
      catch_df <- NULL
      input_n_method <- curr_input_n_method
    }

    # Subset data to north or south
    if (ar == "north") {
      bio_l_sub <- bio_l[bio_l$Latitude_dd >= lat_cutoff, ]
      bio_a_sub <- bio_a[bio_a$Latitude_dd >= lat_cutoff, ]
      catch_sub <- if (!is.null(catch_df)) {
        catch_df[catch_df$Latitude_dd >= lat_cutoff, ]
      } else {
        NULL
      }
    } else {
      bio_l_sub <- bio_l[bio_l$Latitude_dd < lat_cutoff, ]
      bio_a_sub <- bio_a[bio_a$Latitude_dd < lat_cutoff, ]
      catch_sub <- if (!is.null(catch_df)) {
        catch_df[catch_df$Latitude_dd < lat_cutoff, ]
      } else {
        NULL
      }
    }

    if (nrow(bio_l_sub) == 0) {
      cat("No records found for", ds, "in", ar, "(skipping).\n")
      results[[ds]][[ar]] <- NULL
      next
    }

    # Setup directories
    len_dir <- if (!is.null(base_dir)) {
      file.path(base_dir, "lenComps", ds, ar)
    } else {
      NULL
    }
    age_dir <- if (!is.null(base_dir)) {
      file.path(base_dir, "ageComps", ds, ar)
    } else {
      NULL
    }
    if (!is.null(len_dir)) {
      dir.create(len_dir, recursive = TRUE, showWarnings = FALSE)
    }
    if (!is.null(age_dir)) {
      dir.create(age_dir, recursive = TRUE, showWarnings = FALSE)
    }

    sex_settings <- c(
      if (row_cfg$do_combined_sexes) FALSE,
      if (row_cfg$do_two_sex) TRUE
    )

    out <- list()

    # Length comps
    out$length <- list()
    for (two_sex in sex_settings) {
      lbl <- if (two_sex) "two_sex" else "combined_sexes"

      # Raw length comps
      out$length[[lbl]]$raw <- nwfscSurvey::get_raw_comps(
        data = bio_l_sub,
        comp_bins = len_bins,
        comp_column_name = "Length_cm",
        input_n_method = curr_input_n_method,
        two_sex_comps = two_sex,
        month = month,
        fleet = fleet_num,
        dir = len_dir,
        verbose = FALSE
      )

      # rename the sample counts file for raw comps - prevents overwrite by later calls to get_expanded_comps, etc.
      # time-consuming code-wise, but this is the way it has to be because of the split in the early vs late comps.
      n_file <- list.files(len_dir, pattern = "^length_cm_samples.*\\.csv$", full.names = TRUE)
      n_file <- n_file[!grepl("_raw\\.csv$", n_file)]
      file.rename(n_file, sub("\\.csv$", "_raw.csv", n_file))

      if (
        !is.null(out$length[[lbl]]$raw$sexed) &&
          nrow(out$length[[lbl]]$raw$sexed) > 0
      ) {
        nwfscSurvey::plot_comps(
          data = out$length[[lbl]]$raw$sexed,
          dir = len_dir
        )
      }
      if (
        !is.null(out$length[[lbl]]$raw$unsexed) &&
          nrow(out$length[[lbl]]$raw$unsexed) > 0
      ) {
        nwfscSurvey::plot_comps(
          data = out$length[[lbl]]$raw$unsexed,
          dir = len_dir
        )
      }

      # Expanded length comps
      if (row_cfg$expand_length && !is.null(catch_sub)) {
        if (ds == "Triennial") {
          b_early <- bio_l_sub[bio_l_sub$Year <= 1986, ]
          b_late <- bio_l_sub[bio_l_sub$Year >= 1989, ]

          # Expand early comps using early strata
          expanded_early <- if (nrow(b_early) > 0) {
            nwfscSurvey::get_expanded_comps(
              bio_data = b_early,
              catch_data = catch_sub[catch_sub$Year <= 1986, ],
              comp_bins = len_bins,
              comp_column_name = "Length_cm",
              input_n_method = curr_input_n_method,
              two_sex_comps = two_sex,
              month = month,
              fleet = fleet_num,
              strata = strata_triennial_early,
              dir = len_dir,
              verbose = FALSE
            )
          } else {
            NULL
          }
          # rename the sample counts file for expanded comps - prevents overwrite by later calls to get_expanded_comps, etc.
          if(!is.null(expanded_early)){
          n_file <- list.files(len_dir, pattern = "^length_cm_samples.*\\.csv$", full.names = TRUE)
          n_file <- n_file[!grepl("_expanded_early\\.csv$", n_file)]
          file.rename(n_file, sub("\\.csv$", "_expanded_early.csv", n_file))
          }

          # Expand late comps using late strata
          expanded_late <- if (nrow(b_late) > 0) {
            nwfscSurvey::get_expanded_comps(
              bio_data = b_late,
              catch_data = catch_sub[catch_sub$Year >= 1989, ],
              comp_bins = len_bins,
              comp_column_name = "Length_cm",
              input_n_method = curr_input_n_method,
              two_sex_comps = two_sex,
              month = month,
              fleet = fleet_num,
              strata = strata_triennial_late,
              dir = len_dir,
              verbose = FALSE
            )
          } else {NULL}

          if(!is.null(expanded_late)){
            # rename the sample counts file for expanded comps - prevents overwrite by later calls to get_expanded_comps, etc.
            n_file <- list.files(len_dir, pattern = "^length_cm_samples.*\\.csv$", full.names = TRUE)
            n_file <- n_file[!grepl("_expanded_late\\.csv$", n_file)]
            file.rename(n_file, sub("\\.csv$", "_expanded_late.csv", n_file))
          }

          # Bind together the early and late expansions
          out$length[[lbl]]$expanded <- list(
            sexed = rbind(expanded_early$sexed, expanded_late$sexed),
            unsexed = rbind(expanded_early$unsexed, expanded_late$unsexed)
          )
        } else if (ds == "WCGBTS") {
          out$length[[lbl]]$expanded <- nwfscSurvey::get_expanded_comps(
            bio_data = bio_l_sub,
            catch_data = catch_sub,
            comp_bins = len_bins,
            comp_column_name = "Length_cm",
            input_n_method = curr_input_n_method,
            two_sex_comps = two_sex,
            month = month,
            fleet = fleet_num,
            strata = strata_wcgbts,
            dir = len_dir,
            verbose = FALSE
          )
        }

        if (
          !is.null(out$length[[lbl]]$expanded$sexed) &&
            nrow(out$length[[lbl]]$expanded$sexed) > 0
        ) {
          nwfscSurvey::plot_comps(
            data = out$length[[lbl]]$expanded$sexed,
            dir = len_dir
          )
        }
        if (
          !is.null(out$length[[lbl]]$expanded$unsexed) &&
            nrow(out$length[[lbl]]$expanded$unsexed) > 0
        ) {
          nwfscSurvey::plot_comps(
            data = out$length[[lbl]]$expanded$unsexed,
            dir = len_dir
          )
        }
      }
    }

    # Age Compositions
    out$age <- list()
    bio_a_valid <- bio_a_sub[!is.na(bio_a_sub$Age_years), ]
    if (nrow(bio_a_valid) > 0) {
      for (two_sex in sex_settings) {
        lbl <- if (two_sex) "two_sex" else "combined_sexes"

        # Raw age comps
        out$age[[lbl]]$raw <- nwfscSurvey::get_raw_comps(
          data = bio_a_valid,
          comp_bins = age_bins,
          comp_column_name = "Age_years",
          input_n_method = curr_input_n_method,
          two_sex_comps = two_sex,
          month = month,
          fleet = fleet_num,
          ageerr = ageerr,
          dir = age_dir,
          verbose = FALSE
        )

        # Rename the raw comps file
        n_file <- list.files(age_dir, pattern = "^age_years_samples.*\\.csv$", full.names = TRUE)
        n_file <- n_file[!grepl("_raw\\.csv$", n_file)]
        file.rename(n_file, sub("\\.csv$", "_raw.csv", n_file))

        if (
          !is.null(out$age[[lbl]]$raw$sexed) &&
            nrow(out$age[[lbl]]$raw$sexed) > 0
        ) {
          nwfscSurvey::plot_comps(
            data = out$age[[lbl]]$raw$sexed,
            dir = age_dir
          )
        }
        if (
          !is.null(out$age[[lbl]]$raw$unsexed) &&
            nrow(out$age[[lbl]]$raw$unsexed) > 0
        ) {
          nwfscSurvey::plot_comps(
            data = out$age[[lbl]]$raw$unsexed,
            dir = age_dir
          )
        }

        # Expanded age comps
        if (row_cfg$expand_age && !is.null(catch_sub)) {
          if (ds == "Triennial") {
            b_early <- bio_a_valid[bio_a_valid$Year <= 1986, ]
            b_late <- bio_a_valid[bio_a_valid$Year >= 1989, ]

            exp_early <- if (nrow(b_early) > 0) {
              nwfscSurvey::get_expanded_comps(
                bio_data = b_early,
                catch_data = catch_sub[catch_sub$Year <= 1986, ],
                comp_bins = age_bins,
                comp_column_name = "Age_years",
                input_n_method = curr_input_n_method,
                two_sex_comps = two_sex,
                month = month,
                fleet = fleet_num,
                strata = strata_triennial_early,
                ageerr = ageerr,
                dir = age_dir,
                verbose = FALSE
              )
            } else {
              NULL
            }

            if(!is.null(exp_early)){
              n_file <- list.files(age_dir, pattern = "^age_years_samples.*\\.csv$", full.names = TRUE)
              n_file <- n_file[!grepl("_expanded_early\\.csv$", n_file)]
              file.rename(n_file, sub("\\.csv$", "_expanded_early.csv", n_file))
            }

            exp_late <- if (nrow(b_late) > 0) {
              nwfscSurvey::get_expanded_comps(
                bio_data = b_late,
                catch_data = catch_sub[catch_sub$Year >= 1989, ],
                comp_bins = age_bins,
                comp_column_name = "Age_years",
                input_n_method = curr_input_n_method,
                two_sex_comps = two_sex,
                month = month,
                fleet = fleet_num,
                strata = strata_triennial_late,
                ageerr = ageerr,
                dir = age_dir,
                verbose = FALSE
              )
            } else {
              NULL
            }
    if(!is.null(exp_late)){
              n_file <- list.files(age_dir, pattern = "^age_years_samples.*\\.csv$", full.names = TRUE)
              n_file <- n_file[!grepl("_expanded_late\\.csv$", n_file)]
              file.rename(n_file, sub("\\.csv$", "_expanded_late.csv", n_file))
            }
                       
            
            out$age[[lbl]]$expanded <- list(
              sexed = rbind(exp_early$sexed, exp_late$sexed),
              unsexed = rbind(exp_early$unsexed, exp_late$unsexed)
            )
          } else if (ds == "WCGBTS") {
            out$age[[lbl]]$expanded <- nwfscSurvey::get_expanded_comps(
              bio_data = bio_a_valid,
              catch_data = catch_sub,
              comp_bins = age_bins,
              comp_column_name = "Age_years",
              input_n_method = curr_input_n_method,
              two_sex_comps = two_sex,
              month = month,
              fleet = fleet_num,
              strata = strata_wcgbts,
              ageerr = ageerr,
              dir = age_dir,
              verbose = FALSE
            )
          }

          if (
            !is.null(out$age[[lbl]]$expanded$sexed) &&
              nrow(out$age[[lbl]]$expanded$sexed) > 0
          ) {
            nwfscSurvey::plot_comps(
              data = out$age[[lbl]]$expanded$sexed,
              dir = age_dir
            )
          }
          if (
            !is.null(out$age[[lbl]]$expanded$unsexed) &&
              nrow(out$age[[lbl]]$expanded$unsexed) > 0
          ) {
            nwfscSurvey::plot_comps(
              data = out$age[[lbl]]$expanded$unsexed,
              dir = age_dir
            )
          }
        }
      }
    }

    # Conditional age-at-length (CAAL)
    if (nrow(bio_a_valid) > 0) {
      out$caal$raw <- nwfscSurvey::get_raw_caal(
        data = bio_a_valid,
        len_bins = len_bins,
        age_bins = age_bins,
        length_column_name = "Length_cm",
        age_column_name = "Age_years",
        month = month,
        fleet = fleet_num,
        partition = 0,
        ageerr = ageerr,
        dir = age_dir,
        verbose = FALSE
      )
    }

    results[[ds]][[ar]] <- out
  } # /end loop through setup

  cat("\nAll comps generated.\n")
  results
}

# Individual surveys/settings, for checking outputs:
# # WCGBTS: marginal length
# north_raw_lcomps <- nwfscSurvey::get_raw_comps(
#   data = bio.WCGBTS[bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"],],
#   comp_bins = info_bins$length, # length bins by 2cm; seq(10, 130, 2)
#   input_n_method = "stewart_hamel", # same as 2021
#   two_sex_comps = FALSE, # This should be the same as Sex = 3(combined)
#   month = 7, # from 2021
#   fleet = get_fleet("WC")$num,
#   dir = file.path(
#     "data-raw",
#     "lenComps",
#     "WCGBTS")
#   )

# north_raw_lcomps_twosex <- nwfscSurvey::get_raw_comps(
#   data = bio.WCGBTS[bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"],],
#   comp_bins = info_bins$length, # length bins by 2cm; seq(10, 130, 2)
#   input_n_method = "stewart_hamel", # same as 2021
#   two_sex_comps = TRUE, # This should be the same as Sex = 3(combined)
#   month = 7, # from 2021
#   fleet = get_fleet("WC")$num,
#   dir = file.path(
#     "data-raw",
#     "lenComps",
#     "WCGBTS")
#   )

# # WCGBTS: expanded length
# north_expanded_lcomps <- nwfscSurvey::get_expanded_comps(
#   bio_data = bio.WCGBTS[bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"],],
#   catch_data = catch.WCGBTS[catch.WCGBTS$Latitude_dd >= breaks_lat["40-10"],],
#   comp_bins = info_bins$length,
#   input_n_method = "stewart_hamel",
#   two_sex_comps = FALSE,
#   month = 7,
#   fleet = get_fleet("WC")$num,
#   strata = strata,
#   dir = file.path(
#     "data-raw",
#     "lenComps",
#     "WCGBTS")
# )

# north_expanded_lcomps_twosex <- nwfscSurvey::get_expanded_comps(
#   bio_data = bio.WCGBTS[bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"],],
#   catch_data = catch.WCGBTS[catch.WCGBTS$Latitude_dd >= breaks_lat["40-10"],],
#   comp_bins = info_bins$length,
#   input_n_method = "stewart_hamel",
#   two_sex_comps = TRUE,
#   month = 7,
#   fleet = get_fleet("WC")$num,
#   strata = strata,
#   dir = file.path(
#     "data-raw",
#     "lenComps",
#     "WCGBTS")
# )

# # WCGBTS: cond'l age at length - no different sex settings
# north_raw_caal <- nwfscSurvey::get_raw_caal(
#   data = bio.WCGBTS[bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"],],
#   len_bins = info_bins$length,
#   age_bins = info_bins$age,
#   month = 7,
#   fleet = get_fleet("WC")$num,
#   partition = 0,
#   ageerr = 1, # ageerr = 1 # this came from 2021 survey_acomps()
#   dir = file.path(
#     "data-raw",
#     "lenComps",
#     "WCGBTS")
# )

# HKL: marginal lengths
# south_raw_comps <- nwfscSurvey::get_raw_comps(
#   data = bio.HKL$bio_data |> dplyr::mutate(trawl_id = dplyr::row_number()),
#   comp_bins = info_bins$length,
#   comp_column_name = "length_cm",
#   month = 7,
#   fleet = 3, #get_fleet("Hook")$num gives fleet 8
#   input_n_method = "total_samples",
#   partition = 0,
#   ageerr = 1, # ageerr = 1 # this came from 2021 survey_acomps()
#   dir = file.path(
#     "data-raw",
#     "lenComps",
#     "HKL"
#   )
# )
