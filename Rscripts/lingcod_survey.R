## Fishery-independent data

###############################################################################
# Setup
###############################################################################
#### Load packages
devtools::load_all() #lingcod
library(nwfscSurvey)
library(pacfintools)

#### Pull fresh data, or load existing data from your local data-raw dir?
pull_fresh <- FALSE

# North model: north base
# 2021.n.023.001_fixWAreccatchhistory   | 2021 north base used throughout report
ling_inputs <- get_inputs_ling(
  area = "n",
  dir = "models/models from previous years/2021.n.023.001_fixWAreccatchhistory"
)

# South model: south base
# 2021.s.018.001_fixTri3 | 2021 south base used throughout report
ling_inputs <- get_inputs_ling(
  area = "s", 
  dir = "models/models from previous years/2021.s.018.001_fixTri3")

#### Helper objects
strata_lat <- c("WA-OR" = 46.0, "Conception" = 34.5)
breaks_lat <- c(
  "CAN-US" = 49.0,
  "40-10" = round(40 + 10 / 60, 6),
  "US-MX" = 32.0
)

# Globally set whether you want composition data formatted for a stock synthesis 2-sex model
# Acts the same way as in nwfscSurvey; if FALSE, comps will be formatted for a single-sex model.
two_sex_comps_choice <- TRUE

###############################################################################
# Survey data
###############################################################################

if (!pull_fresh) {
  load(file.path(
    "data-raw",
    "NOAA surveys",
    "catch_lingcod_Triennial_2026-11-04.rdata"
  ))
  catch.Triennial <- x

  load(file.path(
    "data-raw",
    "NOAA surveys",
    "catch_lingcod_NWFSC.Combo_2026-11-04.rdata"
  ))
  catch.WCGBTS <- x

  load(file.path(
    "data-raw",
    "NOAA surveys",
    "bio_lingcod_Triennial_2026-11-04.rdata"
  ))
  bio.Triennial <- x

  load(file.path(
    "data-raw",
    "NOAA surveys",
    "bio_lingcod_NWFSC.Combo_2026-11-04.rdata"
  ))
  bio.WCGBTS <- x

  load(file.path(
    "data-raw",
    "NOAA surveys",
    "nwfsc_hkl_catch_and_bio_data_2026-11-06.rdata"
  ))
  bio.HKL <- x
}

if (pull_fresh) {
  #### Catch data ##############################################################
  # Triennial catch data -------------------------------------------------------
  catch.Triennial <- nwfscSurvey::pull_catch(
    common_name = utils_name("common"),
    years = c(1980, 2004),
    survey = "Triennial",
    dir = "data-raw/NOAA surveys"
  )

  # WCGBTS catch data ----------------------------------------------------------
  catch.WCGBTS <- nwfscSurvey::pull_catch(
    common_name = utils_name("common"),
    survey = "NWFSC.Combo",
    dir = "data-raw/NOAA surveys"
  )

  #### Bio data ##################################################################
  # Triennial bio data -----------------------------------------------------------
  bio.Triennial <- nwfscSurvey::pull_bio(
    common_name = utils_name("common"),
    survey = "Triennial",
    years = c(1980, 2004),
    dir = "data-raw/NOAA surveys",
    standard_filtering = TRUE
  )

  # WCGBTS bio data ---------------------------------------------------------------
  bio.WCGBTS <- nwfscSurvey::pull_bio(
    common_name = utils_name(),
    survey = "NWFSC.Combo",
    years = c(2003, 2026),
    dir = "data-raw/NOAA surveys",
    standard_filtering = TRUE
  )

  # Hook and line bio data ---------------------------------------------------------
  bio.HKL <- nwfscSurvey::pull_hkl_cache(
    common_name = utils_name(),
    years = c(2003, 2026),
    dir = "data-raw/NOAA surveys"
  )
} #/ data download

# Little colname edits specific to hook and line survey --
# The bio data column names from nwfscSurvey::pull_hkl_cache() are in snake case; update data colnames so plotting functions will work:

# Change col names for age and length
names(bio.HKL$bio_data)[names(bio.HKL$bio_data) == "age_years"] <- "Age_years"
names(bio.HKL$bio_data)[names(bio.HKL$bio_data) == "length_cm"] <- "Length_cm"

# Make new columns for Latitude and depth so plotting functions will work for HKL data
bio.HKL$bio_data$Latitude_dd <- bio.HKL$bio_data$drop_latitude_degrees
bio.HKL$bio_data$Depth_m <- bio.HKL$bio_data$drop_depth_meters

## 
# Calculate LW data from WCGBTS data pull for use throughout package -----------
##
lw_ests <- bio.WCGBTS |>
  dplyr::filter(!is.na(Weight_kg), !is.na(Length_cm)) |>
  dplyr::mutate(
    area = dplyr::if_else(Latitude_dd < 40.16667, "South", "North")
  ) |>
  dplyr::group_by(area) |>
  dplyr::group_modify(
    ~ nwfscSurvey::estimate_weight_length(
      data = .x,
      col_length = "Length_cm",
      col_weight = "Weight_kg"
    )
  ) |>
  dplyr::ungroup() |>
  as.data.frame()

lw_WCGBTS = lw_ests
usethis::use_data(lw_WCGBTS, overwrite = TRUE)

# Plot old and new relationships
#Old
load("2021data/lw.WCGBTS.rda")
L <- 0:120
groups <- grep('^(North|South)_NWFSC\\.Combo_[FM]$', names(lw.WCGBTS), value = TRUE)
old_lw <- do.call(rbind, lapply(groups, function(group) {
  data.frame(
    length_cm = L,
    weight_kg = lw.WCGBTS[[group]][['a']] * L^lw.WCGBTS[[group]][['b']],
    region = sub('_NWFSC\\.Combo_[FM]$', '', group),
    sex = sub('^(North|South)_NWFSC\\.Combo_', '', group)
  )
})) |>
  dplyr::mutate(cycle = 2021)

#New
new_lw <- do.call(rbind, lapply(seq_len(nrow(lw_ests)), function(i) {
  row <- lw_ests[i,]
  data.frame(
    length_cm = L,
    weight_kg = row$A * L^row$B,
    region = row$area,
    sex = row$sex
  )
})) |> 
  dplyr::mutate(cycle = 2027) |>
  dplyr::filter(sex != "all")

#Plot of both. M and F are from 2021, whereas male and female are from 2027
ggplot(rbind(old_lw, new_lw), aes(x = length_cm, y = weight_kg, colour = sex, linetype = region)) +
  geom_line(linewidth = 1.2) +
  labs(
    title = 'North and South NWFSC.Combo weight-length relationships',
    x = 'Length (cm)',
    y = 'Weight (kg)',
    colour = 'Sex',
    linetype = 'Region'
  ) +
  theme_bw()


###############################################################################
# Strata for index calculation and length/age comps ---------------------------
###############################################################################
# New suggested strata for 2027
# From north to south: *_wa, *_n, *_pc, *_s. The first two are 'north' and the latter two are 'south':
(strata_wcgbts <- nwfscSurvey::create_strata(
  names = c(
    "shallow_s",
    "deep_s",
    "shallow_pc",
    "deep_pc",
    "shallow_n",
    "deep_n",
    "shallow_wa",
    "deep_wa"
  ),
  depths_shallow = rep(c(55, 183), 4),
  depths_deep = rep(c(183, 400), 4),
  lats_south = c(32, 32, 34.5, 34.5, 40.166667, 40.166667, 46, 46),
  lats_north = c(34.5, 34.5, 40.166667, 40.166667, 46, 46, 49, 49)
))

# Split triennial survey into an "early" and a "late" period. 
(strata_triennial_early <- nwfscSurvey::create_strata(
  names = c(
    "shallow_pc",
    "deep_pc",
    "shallow_n",
    "deep_n",
    "shallow_wa",
    "deep_wa"
  ),
  depths_shallow = rep(c(55, 183), 3),
  depths_deep = rep(c(183, 350), 3), # depth difference
  lats_south = c(37, 37, 40.166667, 40.166667, 46, 46),
  lats_north = c(40.166667, 40.166667, 46, 46, 49, 49)
))

(strata_triennial_late <- nwfscSurvey::create_strata(
  names = c(
    "shallow_s",
    "deep_s",
    "shallow_pc",
    "deep_pc",
    "shallow_n",
    "deep_n",
    "shallow_wa",
    "deep_wa"
  ),
  depths_shallow = rep(c(55, 183), 4),
  depths_deep = rep(c(183, 350), 4), # depth difference
  lats_south = c(32, 32, 34.5, 34.5, 40.166667, 40.166667, 46, 46),
  lats_north = c(34.5, 34.5, 40.166667, 40.166667, 46, 46, 49, 49)
))

# Plot depth by cpue for triennial to assess whether an additional strata would be worthwhile
# (this is also from Brian but it might help show the cutoff options for the deepest stratum)
grDevices::png(
  filename = file.path(
    "data_output",
    "NOAA surveys",
    "Triennial_cpueXdepth.png"
  )
)
plot(
  x = catch.Triennial[which(catch.Triennial$cpue_kg_km2 != 0), ]$Depth_m,
  y = log(
    catch.Triennial[which(catch.Triennial$cpue_kg_km2 != 0), ]$cpue_kg_km2
  ),
  xlab = "Depth (m)",
  ylab = expression(Triennial ~ log[e] ~ CPUE ~ (kg %*% km^2))
)
abline(v = 183) #Previous assessments used this. Seems to be a break. Use again.
abline(v = 350, col = "red") #Cut off data
grDevices::dev.off()


grDevices::png(
  filename = file.path(
    "data_output",
    "NOAA surveys",
    "Triennial_cpueXlatitude.png"
  )
)
par(mfrow = c(2, 1))
plot(
  x = catch.Triennial[
    which(catch.Triennial$cpue_kg_km2 != 0 & catch.Triennial$Year < 1989),
  ]$Latitude_dd,
  y = log(
    catch.Triennial[
      which(catch.Triennial$cpue_kg_km2 != 0 & catch.Triennial$Year < 1989),
    ]$cpue_kg_km2
  ),
  xlab = "Latitude (dd)",
  ylab = expression(Triennial ~ log[e] ~ CPUE ~ (kg %*% km^2)),
  xlim = c(34, 48.5),
  main = "Triennial early (1980-1986)"
)
abline(v = 37, col = 'red')

plot(
  x = catch.Triennial[
    which(catch.Triennial$cpue_kg_km2 != 0 & catch.Triennial$Year >= 1989),
  ]$Latitude_dd,
  y = log(
    catch.Triennial[
      which(catch.Triennial$cpue_kg_km2 != 0 & catch.Triennial$Year >= 1989),
    ]$cpue_kg_km2
  ),
  xlab = "Latitude (dd)",
  ylab = expression(Triennial ~ log[e] ~ CPUE ~ (kg %*% km^2)),
  xlim = c(34, 48.5),
  main = "Triennial late (1989-2004)"
)
abline(v = 34.5, col = 'red')
grDevices::dev.off()

###############################################################################
# Length and age comps --------------------------------------------------------
###############################################################################
# Adapted from Brian's 2021 script.
##There are a few remaining tasks (Brian's notes in 2021, can remove later)
#1. Need to redefine depth strata and latitude strata (right now WCGBTS and Triennial specific). DONE
#2. Need to define length bins (currently set to min/max of each dataset with binsize of 2). DONE
#3. Will need to specify survey timing (month 7), sex (currently 3 and 0), fleet number (triennial = 6, WCGBTS = 7) DONE
#4. For CAAL, nwfscSurvey functions dont do unsexed. Do we ignore unsexed? Yes DONE
#5. For CAAL can do expanded comps, but Im not doing (not standard to do so). Do we want to use expanded CAAL? No DONE
#6. Combine unsexed into sexed, using minimum sizes below which to assume 50:50 sex ratio based on L-A and L-W relationships

# Strata are defined above. survey_comps() function now does age and length comps.

# Setup areas and datasets for length and age comps
comps_setup <- data.frame(
  area = c("north", "north", "south", "south", "south"),
  dataset = c("WCGBTS", "Triennial", "WCGBTS", "Triennial", "HKL"),
  expand_length = c(TRUE, TRUE, TRUE, TRUE, FALSE),
  expand_age = c(TRUE, TRUE, TRUE, TRUE, FALSE),
  expand_caal = c(FALSE, FALSE, FALSE, FALSE, FALSE)
)

all_comps_combined <- survey_comps(
  setup = comps_setup,
  strata_wcgbts = strata_wcgbts,
  strata_triennial_early = strata_triennial_early,
  strata_triennial_late = strata_triennial_late,
  len_bins = info_bins$length,
  age_bins = info_bins$age,
  lat_cutoff = breaks_lat["40-10"],
  month = 7,
  ageerr = 1,
  input_n_method = "stewart_hamel",
  base_dir = "data_output/NOAA surveys"
)

# Give the comps data objects specific names and freeze them as data objects internal to lingcod pkg:
# These have both 'combined_sexes' and 'two_sex' as list elements, so you will have to select one.
# I believe the 2021 assessment combines the sexes using sex = 3, and so these too have that style.
# These output both sexed and unsexed comps where both exist. 

ageCAAL_N_WCGBTS <- all_comps_combined$WCGBTS$north$caal$raw
ageCAAL_S_WCGBTS <- all_comps_combined$WCGBTS$south$caal$raw
ageCAAL_N_Triennial <- all_comps_combined$Triennial$north$caal$raw
ageCAAL_S_Triennial <- all_comps_combined$Triennial$south$caal$raw
ageCAAL_S_HKL <- all_comps_combined$HKL$south$caal$raw

ageCompN_WCGBTS <- all_comps_combined$WCGBTS$north$age$expanded
ageCompS_WCGBTS <- all_comps_combined$WCGBTS$south$age$expanded
ageCompN_Triennial <- all_comps_combined$Triennial$north$age$expanded
ageCompS_Triennial <- all_comps_combined$Triennial$south$age$expanded
ageCompS_HKL <- all_comps_combined$HKL$south$age$raw

lenCompN_WCGBTS <- all_comps_combined$WCGBTS$north$length$expanded
lenCompS_WCGBTS <- all_comps_combined$WCGBTS$south$length$expanded
lenCompN_Triennial <- all_comps_combined$Triennial$north$length$expanded
lenCompS_Triennial <- all_comps_combined$Triennial$south$length$expanded
lenCompS_HKL <- all_comps_combined$HKL$south$length$raw

# Save datasets to package with usethis:
usethis::use_data(
  ageCAAL_N_WCGBTS,
  ageCAAL_S_WCGBTS,
  ageCAAL_N_Triennial,
  ageCAAL_S_Triennial,
  ageCAAL_S_HKL,
  
  ageCompN_WCGBTS,
  ageCompS_WCGBTS,
  ageCompN_Triennial,
  ageCompS_Triennial,
  ageCompS_HKL,
  
  lenCompN_WCGBTS,
  lenCompS_WCGBTS,
  lenCompN_Triennial,
  lenCompS_Triennial,
  lenCompS_HKL,
  
  overwrite = TRUE
)

###############################################################################
# Exploratory figures ---------------------------------------------------------
###############################################################################
# save to base_dir = "data_output/NOAA surveys"

# CPUE vs depth ---------------------------------------------------------------
# North
# * Triennial
nwfscSurvey::plot_cpue(
  data = catch.Triennial[catch.Triennial$Latitude_dd >= breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys"
)

f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^cpue_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_Triennial_", basename(f)))
)

# * WCGBTS
nwfscSurvey::plot_cpue(
  data = catch.WCGBTS[catch.WCGBTS$Latitude_dd >= breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys"
)
# rename files with north_WCGBTS prefix:
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^cpue_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_WCGBTS_", basename(f)))
)

# South
# * Triennial
nwfscSurvey::plot_cpue(
  data = catch.Triennial[catch.Triennial$Latitude_dd < breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^cpue_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_Triennial_", basename(f)))
)

# * WCGBTS
nwfscSurvey::plot_cpue(
  data = catch.WCGBTS[catch.WCGBTS$Latitude_dd < breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^cpue_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_WCGBTS_", basename(f)))
)

# CPUE maps ---------------------------------------------------------------------
# --------------------------------- NORTH --------------------------------------
# * Triennial
nwfscSurvey::plot_cpue_map(
  data = catch.Triennial[catch.Triennial$Latitude_dd >= breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys",
  main = "north_Triennial"
)

# * WCGBTS
nwfscSurvey::plot_cpue_map(
  data = catch.WCGBTS[catch.WCGBTS$Latitude_dd >= breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys",
  main = "north_WCGBTS"
)

# --------------------------------- SOUTH --------------------------------------
# * Triennial
nwfscSurvey::plot_cpue_map(
  data = catch.Triennial[catch.Triennial$Latitude_dd < breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys",
  main = "south_Triennial"
)

# * WCGBTS
nwfscSurvey::plot_cpue_map(
  data = catch.WCGBTS[catch.WCGBTS$Latitude_dd < breaks_lat["40-10"], ],
  dir = "data_output/NOAA surveys",
  main = "south_WCGBTS"
)


# Bio patterns -------------------------------------------------------------------
# --------------------------------- NORTH --------------------------------------

# * WCGBTS
# Length
nwfscSurvey::plot_bio_patterns(
  data = bio.WCGBTS[
    bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400,
  ],
  col_name = "Length_cm",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Length_cm_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_WCGBTS_", basename(f)))
)

# Age
nwfscSurvey::plot_bio_patterns(
  data = bio.WCGBTS[
    bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400,
  ],
  col_name = "Age",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Age_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_WCGBTS_", basename(f)))
)

# * Triennial
# Length
nwfscSurvey::plot_bio_patterns(
  data = bio.Triennial$length_data[
    bio.Triennial$length_data$Latitude_dd >= breaks_lat["40-10"] &
      bio.Triennial$length_data$Depth_m < 350,
  ],
  col_name = "Length_cm",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Length_cm_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_Triennial_", basename(f)))
)

# Age
nwfscSurvey::plot_bio_patterns(
  data = bio.Triennial$age_data[
    bio.Triennial$age_data$Latitude_dd >= breaks_lat["40-10"] &
      bio.Triennial$age_data$Depth_m < 350,
  ],
  col_name = "Age",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Age_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_Triennial_", basename(f)))
)

# No hook and line survey info for north.

# --------------------------------- SOUTH --------------------------------------

# * WCGBTS
# * * Length
nwfscSurvey::plot_bio_patterns(
  data = bio.WCGBTS[
    bio.WCGBTS$Latitude_dd < breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400,
  ],
  col_name = "Length_cm",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Length_cm_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_WCGBTS_", basename(f)))
)

# * * Age
nwfscSurvey::plot_bio_patterns(
  data = bio.WCGBTS[
    bio.WCGBTS$Latitude_dd < breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400,
  ],
  col_name = "Age",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Age_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_WCGBTS_", basename(f)))
)

# * Triennial
# * * Length
nwfscSurvey::plot_bio_patterns(
  data = bio.Triennial$length_data[
    bio.Triennial$length_data$Latitude_dd < breaks_lat["40-10"] &
      bio.Triennial$length_data$Depth_m < 350,
  ],
  col_name = "Length_cm",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Length_cm_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_Triennial_", basename(f)))
)

# * * Age
nwfscSurvey::plot_bio_patterns(
  data = bio.Triennial$age_data[
    bio.Triennial$age_data$Latitude_dd < breaks_lat["40-10"] &
      bio.Triennial$age_data$Depth_m < 350,
  ],
  col_name = "Age",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Age_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_Triennial_", basename(f)))
)

# * Hook and Line (south only)
# * * Length
nwfscSurvey::plot_bio_patterns(
  data = bio.HKL$bio_data[
    which(
      bio.HKL$bio_data$Latitude_dd < breaks_lat["40-10"] &
        bio.HKL$bio_data$Depth_m < 400
    ),
  ],
  col_name = "Length_cm",
  dir = "data_output/NOAA surveys"
)

f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Length_cm_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_HKL_", basename(f)))
)

# * * Age
nwfscSurvey::plot_bio_patterns(
  data = bio.HKL$bio_data[which(
      bio.HKL$bio_data$Latitude_dd < breaks_lat["40-10"] &
      bio.HKL$bio_data$Depth_m < 400 &
      !is.na(bio.HKL$bio_data$age)
  ),
  ],
  col_name = "Age",
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^Age_by_",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_HKL_", basename(f)))
)

# Length_age plots -------------------------------------------------------------
# --------------------------------- NORTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_length_age(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  two_sex = FALSE,
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^length_at_age",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_WCGBTS_", basename(f)))
)

# * Triennial
nwfscSurvey::plot_length_age(
  data = bio.Triennial$age_data[
    which(
      bio.Triennial$age_data$Latitude_dd >= breaks_lat["40-10"] &
        bio.Triennial$age_data$Depth_m < 350
    ),
  ],
  two_sex = FALSE,
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^length_at_age",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("north_Triennial_", basename(f)))
)


# --------------------------------- SOUTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_length_age(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd < breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  two_sex = FALSE,
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^length_at_age",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_WCGBTS_", basename(f)))
)

# * Triennial
nwfscSurvey::plot_length_age(
  data = bio.Triennial$age_data[
    which(
      bio.Triennial$age_data$Latitude_dd < breaks_lat["40-10"] &
        bio.Triennial$age_data$Depth_m < 350
    ),
  ],
  two_sex = FALSE,
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^length_at_age",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_Triennial_", basename(f)))
)


# * Hook and line
nwfscSurvey::plot_length_age(
  data = bio.HKL$bio_data[
    which(
      bio.HKL$bio_data$Latitude_dd < breaks_lat["40-10"] &
        bio.HKL$bio_data$Depth_m < 400
    ),
  ],
  two_sex = FALSE,
  dir = "data_output/NOAA surveys"
)
f <- list.files(
  "data_output/NOAA surveys",
  pattern = "^length_at_age",
  full.names = TRUE
)
file.rename(
  f,
  file.path("data_output/NOAA surveys", paste0("south_HKL_", basename(f)))
)

# Sex ratio plots -------------------------------------------------------------
# --------------------------------- NORTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_sex_ratio(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  dir = "data_output/NOAA surveys",
  main = "north_WCGBTS"
)

# * Triennial
nwfscSurvey::plot_sex_ratio(
  data = bio.Triennial$length_data[
    which(
      bio.Triennial$length_data$Latitude_dd >= breaks_lat["40-10"] &
        bio.Triennial$length_data$Depth_m < 350
    ),
  ],
  dir = "data_output/NOAA surveys",
  main = "north_Triennial"
)

# --------------------------------- SOUTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_sex_ratio(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd < breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  dir = "data_output/NOAA surveys",
  main = "south_WCGBTS"
)


# * Triennial
nwfscSurvey::plot_sex_ratio(
  data = bio.Triennial$length_data[
    which(
      bio.Triennial$length_data$Latitude_dd < breaks_lat["40-10"] &
        bio.Triennial$length_data$Depth_m < 350
    ),
  ],
  dir = "data_output/NOAA surveys",
  main = "south_Triennial"
)

# * Hook and line
nwfscSurvey::plot_sex_ratio(
  data = bio.HKL$bio_data[
    which(
      bio.HKL$bio_data$Latitude_dd < breaks_lat["40-10"] &
        bio.HKL$bio_data$Depth_m < 400
    ),
  ],
  dir = "data_output/NOAA surveys",
  main = "south_HKL"
)

# Var length at age plots -------------------------------------------------------
# --------------------------------- NORTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_var_length_at_age(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  age_bins = info_bins$age,
  dir = "data_output/NOAA surveys",
  main = "north_WCGBTS"
)

# * Triennial
nwfscSurvey::plot_var_length_at_age(
  data = bio.Triennial$age_data[
    which(
      bio.Triennial$age_data$Latitude_dd >= breaks_lat["40-10"] &
        bio.Triennial$age_data$Depth_m < 350
    ),
  ],
  age_bins = info_bins$age,
  dir = "data_output/NOAA surveys",
  main = "north_Triennial"
)

# --------------------------------- SOUTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_var_length_at_age(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd < breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  age_bins = info_bins$age,
  dir = "data_output/NOAA surveys",
  main = "south_WCGBTS"
)

# * Triennial
nwfscSurvey::plot_var_length_at_age(
  data = bio.Triennial$age_data[
    which(
      bio.Triennial$age_data$Latitude_dd < breaks_lat["40-10"] &
        bio.Triennial$age_data$Depth_m < 350
    ),
  ],
  age_bins = info_bins$age,
  dir = "data_output/NOAA surveys",
  main = "south_Triennial"
)

# * Hook and line
nwfscSurvey::plot_var_length_at_age(
  data = bio.HKL$bio_data[
    which(
      bio.HKL$bio_data$Latitude_dd < breaks_lat["40-10"] &
        bio.HKL$bio_data$Depth_m < 400
    ),
  ],
  age_bins = info_bins$age,
  dir = "data_output/NOAA surveys",
  main = "south_HKL"
)

# Weight length plots -------------------------------------------------------
# --------------------------------- NORTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_weight_length(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  dir = "data_output/NOAA surveys",
  add_save_name = "north_WCGBTS"
)

# * Triennial (weights are recorded in age_data)
nwfscSurvey::plot_weight_length(
  data = bio.Triennial$age_data[
    which(
      bio.Triennial$age_data$Latitude_dd >= breaks_lat["40-10"] &
        bio.Triennial$age_data$Depth_m < 350
    ),
  ],
  dir = "data_output/NOAA surveys",
  add_save_name = "north_Triennial"
)

# --------------------------------- SOUTH --------------------------------------
# * WCGBTS
nwfscSurvey::plot_weight_length(
  data = bio.WCGBTS[
    which(
      bio.WCGBTS$Latitude_dd < breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400
    ),
  ],
  dir = "data_output/NOAA surveys",
  add_save_name = "south_WCGBTS"
)

# * Triennial (weights are recorded in age_data)
nwfscSurvey::plot_weight_length(
  data = bio.Triennial$age_data[
    which(
      bio.Triennial$age_data$Latitude_dd < breaks_lat["40-10"] &
        bio.Triennial$age_data$Depth_m < 350
    ),
  ],
  dir = "data_output/NOAA surveys",
  add_save_name = "south_Triennial"
)

# * Hook and line
nwfscSurvey::plot_weight_length(
  data = bio.HKL$bio_data[
    which(
      bio.HKL$bio_data$Latitude_dd < breaks_lat["40-10"] &
        bio.HKL$bio_data$Depth_m < 400
    ),
  ],
  dir = "data_output/NOAA surveys",
  add_save_name = "south_HKL"
)

# Sex ratio STRATA plots -------------------------------------------------------
# --------------------------------- NORTH --------------------------------------
# * WCGBTS
# nwfscSurvey::plot_sex_ratio_strata(data = bio.WCGBTS[
#     which(bio.WCGBTS$Latitude_dd >= breaks_lat["40-10"] & bio.WCGBTS$Depth_m < 400),],
#   strata = strata_wcgbts,
#   comp_column_name = "Age",
#   main = "north_WCGBTS")
