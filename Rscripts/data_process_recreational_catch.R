############################################################################################-
#	Recreational data-processing for lingcod 2027
#
# Components copied from \doc\catch.Rmd from 2021 and moved here. 
# These were then Updated based on recfintools package for 2027 cycle. 
#
# Created by Brian Langseth
############################################################################################-

#Notable changes from last assessment
#1. Work from recfintools package, though use same historical catch recon for
# CA from 2021. What this means is that recent WA catch is now in weight, and 
# calculations for converting OR to weight differ from previous. 
#2. Simplify the processing for catch, which was previously all in doc/catch.rmd
#3. Filled in gaps for sampling PC in 1993-1995 for CA.
#4. Added COVID era additions to 2020 for CA.
#5. Used 1974-1978 OR landings directly from Ali, which are slightly different
# from those pulled from the 2021 model
#6. Apply discard estimates as ratios of reatined fish for historical years. 

###############################################################################-
# Set up objects and file paths -----------------------
###############################################################################-

#Install the recfintools package from github
remotes::install_github("pfmc-assessments/recfintools@v0.1.1")
library(recfintools)

#Load all lingcod package files
devtools::load_all()

#Folder where the lingcod git repository is on computer
dir = getwd()


###############################################################################-
#	Load Data -----------------------
###############################################################################-

#Load all rec catch and comp data. This script uses only catches, so focus on files 
#with catch in them: 
# catch_hist - CTE503, CTE507, CTE508 (historical reconstructions for WA, OR, and CA), 
# catch_mrfss - CTE008 (mrfss era catches), and
# catch_recent - CTE501 (recent years of catch).
recfintools::readData(path = file.path(dir, "data-raw", "Recreational"), species = "LINGCOD", verbose = TRUE)
rm(list = c("bds_recent_len", "bds_recent_age")) #keep bds_mrfss for avgW calcs

#California does not have a historical catch reconstruction for lingcod in RecFIN
#so remove the catch_hist$CA element of the list which is empty so that clean_catch()
#can work
catch_hist <- catch_hist[-3]

#Clean each file - but keep in records flagged for removal (using clean = FALSE)
#so can see what records clean_catch suggests should be removed. 
catch_recent <- recfintools::clean_catch(data = catch_recent, clean = TRUE, verbose = TRUE)
catch_mrfss <- recfintools::clean_catch(data = catch_mrfss, clean = TRUE, verbose = TRUE)
catch_hist <- recfintools::clean_catch(data = catch_hist, clean = TRUE, verbose = TRUE)


#Pull in CA historical rec catch data from last assessment:
#Do so for each of the north and south models. 
#Set year prior to and including 1980

ling_inputs_n <- get_inputs_ling(
  dir = "models/models from previous years/2021.n.023.001_fixWAreccatchhistory")
ca_hist_n <- ling_inputs_n$dat$catch |>
  dplyr::filter(fleet == get_fleet("Rec_CA")$num,
                year <= 1980) |>
  dplyr::select(year, catch) |>
  dplyr::mutate(fleet = "CA_rec", 
                stock = "north",
                source = "2021_model")
  
ling_inputs_s <- get_inputs_ling(
  dir = "models/models from previous years/2021.s.018.001_fixTri3")
ca_hist_s <- ling_inputs_s$dat$catch |>
  dplyr::filter(fleet == get_fleet("Rec_CA")$num,
                year <= 1980) |>
  dplyr::select(year, catch) |>
  dplyr::mutate(fleet = "CA_rec", 
                stock = "south",
                source = "2021_model")


#Pull in SEBS (shore and estuarine) data estimates for Oregon from Ali
or_sebs <- readxl::read_excel(
  file.path(dir,"data-raw", "Recreational", "Lingcod_Shore and Estuary Estimates_updated_2026.xlsx"), 
  sheet = "FINAL", na = "NULL") |>
  dplyr::rename(year = "YEAR")
or_sebs$stock = "north"
or_sebs$fleet = "OR_rec"
or_sebs$source = "sebs"


#Pull in California Covid corrections. Only need to fill the gaps in 2020 since
#reallocated rockfish genus estimates for 2020 and 2021 do not include lingcod
#These are total (kept + dead discard).
ca_covid <- readxl::read_excel(
  file.path(dir,"data-raw", "Recreational", "MortProxy_Apr-Jun2020_LingcodRedbandedYellowtail.xlsx"), 
  sheet = "Lingcod", skip = 1, na = "NULL")
ca_covid$total_mt <- rowSums(ca_covid[,-1])
ca_covid$stock <- c("north", "south")
ca_covid$year <- 2020
ca_covid$fleet <- "CA_rec"
ca_covid$source <- "covid"


#Pull in 1974-1978 estimates of landings for Oregon from Ali. Note this differs
#slightly from 2021 model values, and we are not sure why. 2021 model obtained these
#from 2017 model. 
or_74to78 <- read.csv(
  file.path(dir,"data-raw", "Recreational", "OR_Lingcod_1974_1978_sportlandings.csv")) |>
  dplyr::rename(year = "X", retained_mt = "Final.Landings..mt.")
or_74to78$stock = "north"
or_74to78$fleet = "OR_rec"
or_74to78$source = "earlyhistOR"



############################################################################################-
#	Data Processing ------------
############################################################################################-

## Recent recfin processing ---------------------------------------------------

##
#Add area splits at 40`10` based on Port Name (which is really CRFS district)
##

catch_recent <- catch_recent |>
  dplyr::mutate(
    stock = dplyr::case_when(
      grepl("REDWOOD", RECFIN_PORT_NAME) ~ "north",
      state == "CA" ~ "south",
      TRUE ~ "north"
    )
  )

##
#Check records with numbers reported but with weight equal to 0. 
##

#clean_catch() says there are 10 retained records, and 6 released dead records 
#where this happens. All occur in California, all south of 40'10, all PR.
missW <- which(catch_recent$TOTAL_MORTALITY_MT == 0 & 
                 catch_recent$TOTAL_MORTALITY_NUM > 0)
temp <- catch_recent[missW,]
table(temp$year, temp$state, temp$stock)

#Given the sample size, use a simple average weight of the total mortality 
#for samples not missing weight in these years, state, stock, and mode
avgW <- catch_recent |>
  dplyr::group_by(year, state, mode, stock) |>
  dplyr::filter(!(TOTAL_MORTALITY_MT == 0 & TOTAL_MORTALITY_NUM > 0)) |>
  dplyr::summarize("mt" = sum(TOTAL_MORTALITY_MT),
                   "n" = sum(TOTAL_MORTALITY_NUM),
                   "avgw" = mt/n) |> 
  data.frame() |>
  dplyr::filter(year %in% temp$year, 
                state %in% temp$state, 
                stock %in% temp$stock,
                mode %in% temp$mode)

#Use these average weights to adjust missing total MT for these records
temp <- dplyr::left_join(catch_recent[missW,], 
                         avgW |> dplyr::select(-mt, -n),
                         by = dplyr::join_by(year, state, mode, stock))
catch_recent[missW,"TOTAL_MORTALITY_MT"] <- catch_recent[missW,"TOTAL_MORTALITY_NUM"] * temp$avgw

##
#Aggregate catches by category
##

#Summarize by year, state, stock, and mode (even though mode will be combined)
rec_catch <- catch_recent |> 
  dplyr::group_by(year, state, mode, stock) |>
  dplyr::summarize("total_mt" = sum(TOTAL_MORTALITY_MT, na.rm = TRUE),
                   "retain_mt" = sum(RETAINED_MT, na.rm = TRUE),
                   "dead_discard_mt" = sum(RELEASED_DEAD_MT, na.rm = TRUE)) |>
  dplyr::mutate(source = "recfin", 
                fleet = paste0(state,"_rec")) |>
  data.frame()

#Summarize by year, state, and stock
rec_catch <- catch_recent |> 
  dplyr::group_by(year, state, stock) |>
  dplyr::summarize("total_mt" = sum(TOTAL_MORTALITY_MT, na.rm = TRUE),
                   "retain_mt" = sum(RETAINED_MT, na.rm = TRUE),
                   "dead_discard_mt" = sum(RELEASED_DEAD_MT, na.rm = TRUE)) |>
  dplyr::mutate(source = "recfin",
                fleet = paste0(state,"_rec")) |>
  data.frame()


##
#Explore ratios of dead discards to retained to approximate a historical dead 
#discard proportion.
##
#Ended up using MRFSS values (see below)
discard_ratios_recfin <- rec_catch |>
  dplyr::mutate(dd_to_retain_ratio = dead_discard_mt/retain_mt,
                stock_state = paste0(state, "_", stock))
ggplot(discard_ratios_recfin, aes(x = year, y = dd_to_retain_ratio, color = stock_state)) +
  geom_line() +
  geom_point() +
  ylab("Ratio of dead discards to retained") + 
  ggtitle("RecFIN estimates to approximate a past discard amount")


## MRFSS processing --------------------------------------------------

##
#Add area splits at 40`10`
##

#MRFSS doesn't have an easy way to split at 40'10. Thus we plan to use the same
#approach as in 2021, and use Albin et al. 1993 to determine a proportion
#that splits MRFSS catch in California to North and South of 40'10
data_albin <- read.csv(file = file.path(dir, "data-raw", "Recreational", 
                                        "Albin_et_al_1993_Lingcod_rows.csv"),
                       skip = 1, header = TRUE, check.names = FALSE)
names(data_albin) <- c("Year", paste0(names(data_albin)[-1], "_", data_albin[1,-1]))
data_albin <- data_albin |>
  dplyr::slice(-1) |>
  dplyr::select(Year, dplyr::contains("Est")) |>
  dplyr::mutate(across(everything(), as.numeric))

#Weighted mean across years (ie sum total in North and divide by sum total of all)
albin_prop <- sum(data_albin$`Del Norte / Humboldt_Est`) / sum(data_albin$Total_Est)


##
#Aggregate catches by category
##

#Summarize by year, state, and mode (even though mode will be combined)
#and add stock split
mrfss_catch <- catch_mrfss |>
  dplyr::group_by(year, state, mode) |>
  dplyr::summarize("total_mt" = sum(WGT_AB1, na.rm = TRUE) / 1000) |>
  dplyr::mutate(
    total_mt_north = dplyr::case_when(
      state == "CA" ~ total_mt * albin_prop,
      TRUE ~ total_mt),
    total_mt_south = dplyr::case_when(
      state == "CA" ~ total_mt * (1 - albin_prop),
      TRUE ~ NA),
    source = dplyr::case_when(
      state == "CA" ~ "mrfss_albin",
      TRUE ~ "mrfss"),
    fleet = paste0(state, "_rec")
  ) |>
  data.frame()

#--------------------------------------------------------#
#Fill in gaps in PC sampling - Use aggregate dataframe with modes
#--------------------------------------------------------#
#1. Convert to long dataframe so can plot
mrfss_catch_long <- mrfss_catch |> 
  dplyr::select(-total_mt) |> #need to remove this so that can pivot longer with stock specific values
  tidyr::pivot_longer(
    cols = c(total_mt_north, total_mt_south),
    names_to = "stock",
    names_prefix = "total_mt_",
    values_to = "total_mt"
  ) |>
  dplyr::mutate(fleet = paste0(state, "_rec")) |>
  data.frame()

#2. Plot catches to highlight any gaps in 1990-1992 or 1993-1995. Also in 2004
#See https://github.com/pfmc-assessments/CA_quillback_rockfish_2025/issues/25
ggplot(mrfss_catch_long, aes(x = year, y = total_mt, fill = mode)) +
  geom_bar(stat = "identity") +
  facet_wrap(~fleet + stock)

#There are gaps in 1990-1992 for all modes, and in 1993-1995 for PC (though there 
#is some sampling). Sampling started in 1996 north of San Luis Obispo in 1996, 
#and 1993 south, though not sure why there are some estimates in north for 1993-1995. 
#Main point is, need to correct. One choice is to replace existing PC estimates
#in 1993-1995, and like for Canary 2023, apply a ratio of PC:PR based on all
#years and fill. Then use interpolation for 1990-1992. 

#3. Convert to wide dataframe so can calculate PC:PR ratio to apply to 1993-1995.
#When calculating the ratio, dont include 1993-1995 because those are the odd
#years we are trying to correct. 
mrfss_catch_wide <- mrfss_catch |>
  dplyr::select(year, state, mode, total_mt) |>
  tidyr::pivot_wider(
    id_cols = c(year, state),
    names_from = mode,
    values_from = total_mt
  ) |>
  dplyr::mutate(pcpr_ratio = PC/PR)
mean_ratio <- mean(mrfss_catch_wide[!mrfss_catch_wide$year %in% c(1993:1995), ]$pcpr_ratio, na.rm = TRUE)

plot(y = mrfss_catch_wide$pcpr_ratio, x = mrfss_catch_wide$year,
     xlab = "Year", ylab = "Ratio of PC to PR removals",
     type = "b")
abline(h = mean_ratio, lwd = 2)
text(x = 1990, y = 0.8, "Overall average excludes 1993-1995 low points")

#4. Add adjusted PC estimates for 1993-1995 based on PR estimates times the PC:PR ratio
adj_pc_rows <- which(mrfss_catch$year %in% c(1993:1995) & mrfss_catch$mode %in% c("PC"))
adj_pr_rows <- which(mrfss_catch$year %in% c(1993:1995) & mrfss_catch$mode %in% c("PR"))

newPC <- mrfss_catch[adj_pr_rows, c("total_mt", "total_mt_north", "total_mt_south")] * mean_ratio
mrfss_catch[adj_pc_rows, c("total_mt", "total_mt_north", "total_mt_south")] <- newPC
mrfss_catch[adj_pc_rows, "mode"] <- "PCadj"
mrfss_catch[adj_pc_rows, "source"] <- "mrfss_albin_ratio"

#5. Interpolate 1990-1992 estimates and add to dataframe
interp_x <- c(1989, 1993)
interp_y <- c(sum(mrfss_catch[which(mrfss_catch$year == 1989), "total_mt"]),
              sum(mrfss_catch[which(mrfss_catch$year == 1993), "total_mt"]))
interp_vals <- stats::approx(x = interp_x, y = interp_y, xout = c(1990:1992))
interp_df <- data.frame(year = interp_vals$x,
                          state = "CA",
                          mode = "Interp",
                          total_mt = interp_vals$y,
                          total_mt_north = interp_vals$y * albin_prop,
                          total_mt_south = interp_vals$y * (1 - albin_prop),
                          source = "mrfss_albin_interp",
                          fleet = "CA_rec")
mrfss_catch <- dplyr::bind_rows(mrfss_catch, interp_df)

#6. Convert new database to long so can replot with adjustment
mrfss_catch_long_updated <- mrfss_catch |> 
  dplyr::select(-total_mt) |> #need to remove this so that can pivot longer with stock specific values
  tidyr::pivot_longer(
    cols = c(total_mt_north, total_mt_south),
    names_to = "stock",
    names_prefix = "total_mt_",
    values_to = "total_mt"
  ) |>
  dplyr::mutate(fleet = paste0(state, "_rec")) |>
  data.frame()

ggplot(mrfss_catch_long_updated, aes(x = year, y = total_mt, fill = mode)) +
  geom_bar(stat = "identity") +
  facet_wrap(~fleet + stock)
ggplot2::ggsave(gg, filename = file.path(dir, "data_output", "Recreational", "mrfss_catch_gaps_fill.png"),
                  height = 4, width = 6)

#--------------------Done with filling in MRFSS gaps---------------------------#


#Summarize across the modes, accounting for gaps filled in the above and make long
mrfss_catch <- mrfss_catch |>
  dplyr::group_by(year, state) |>
  dplyr::summarize("total_mt" = sum(total_mt, na.rm = TRUE),
                   "total_mt_north" = sum(total_mt_north, na.rm = TRUE),
                   "total_mt_south" = sum(total_mt_south, na.rm = TRUE)) |>
  dplyr::mutate(
    source = dplyr::case_when(
      year %in% c(1990:1992) ~ "interpolate",
      year %in% c(1993:1995) ~ "mrfss_albin_ratio",
      TRUE ~ "mrfss_albin"),
    fleet = "CA_rec"
  ) |>
  data.frame()

mrfss_catch <- mrfss_catch |> 
  dplyr::select(-total_mt) |> #need to remove this so that can pivot longer with stock specific values
  tidyr::pivot_longer(
    cols = c(total_mt_north, total_mt_south),
    names_to = "stock",
    names_prefix = "total_mt_",
    values_to = "total_mt"
  ) |>
  dplyr::mutate(fleet = paste0(state, "_rec")) |>
  data.frame()


##
#Explore ratios of dead discards to retained to approximate a historical dead 
#discard proportion.
##
#Need to get original data that includes Oregon and Washington so repull and 
#set clean = TRUE
mrfss_discard_dat <- get(load(file.path(dir, "data-raw", "Recreational", "RecFIN.LINGCOD.Catch.MRFSS.15.Oct.2026.Rdata")))
mrfss_discard_dat <- recfintools::clean_catch(data = mrfss_discard_dat, clean = FALSE, verbose = TRUE)
mrfss_discard_dat <- mrfss_discard_dat |>
  dplyr::filter(!remove %in% c("area"))

mrfss_discard_dat_agg <- mrfss_discard_dat |>
  dplyr::group_by(year, state) |>
  dplyr::summarize("total_mt" = sum(WGT_AB1, na.rm = TRUE) / 1000,
                   "B1" = sum(ESTHARV, na.rm = TRUE),
                   "A" = sum(ESTCLAIM, na.rm = TRUE),
                   "Landing" = sum(LANDING, na.rm = TRUE),
                   "B2" = sum(ESTREL, na.rm = TRUE),
                   "AB1" = A+B1,
                   "B1_A" = B1 / A,
                   "B2_A" = B2 / A)

mean_ratio80_89 <- mrfss_discard_dat_agg |>
  dplyr::filter(year < 1990) |>
  dplyr::group_by(state) |>
  dplyr::summarize("ratio" = mean(B1_A))

ggplot(mrfss_discard_dat_agg, aes(x = year, y = B1_A, color = state)) +
  geom_line() +
  geom_point() +
  geom_segment(data = mean_ratio80_89, aes(x = 1980, xend = 1989, y = ratio, color = state)) +
  scale_color_manual(values = c("#F8766D", "#00BFC4", "#C77CFF")) +
  ylab("B1 / A")  + 
  ggtitle("MRFSS estimates to approximate a past discard amount") +
  annotate(geom = "text", x = 1990, y = mean_ratio80_89$ratio, 
           label = round(mean_ratio80_89$ratio, 2),
           color = c("#F8766D", "#00BFC4", "#C77CFF"))
ggplot2::ggsave(filename = file.path(dir, "data_output", "Recreational", "mrfss_discard_ratios.png"),
                height = 4, width = 6)



## Historical reconstruction processing ---------------------------------------

##
#Washington
##

mean_len_wa = 65.76 #Hard coded from data_recreational_comps.R

#Summarize by year, and state and add stock split. Note the mode is UNK here
hist_wa_catch <- catch_hist$WA |>
  dplyr::group_by(year, state, mode) |>
  dplyr::summarize("total_n" = sum(RETAINED_NUM, na.rm = TRUE)) |>
  dplyr::mutate(
    calc_w_mt = lw_WCGBTS[lw_WCGBTS$sex == "all" & lw_WCGBTS$area == "North", "A"] * 
      (mean_len_wa)^(lw_WCGBTS[lw_WCGBTS$sex == "all" & lw_WCGBTS$area == "North", "B"]) / 1000,
    retained_mt = total_n * calc_w_mt,
    source = "histWA",
    stock = "north",
    fleet = paste0(state, "_rec")
  ) |>
  data.frame()


##
#Oregon
##

#Use recfintools::getWeightHist() for pulling in Oregon MRFSS data to use as
#weight calculations. Provides weights in kg by year and mode. When mode isn't
#available, aggregates across all records. When weight data isn't available,
#takes overall average across all records. 

catch_hist$OR <- recfintools::getWeightHist(
  catch_data = catch_hist$OR,
  bds_data = bds_mrfss,
  figure = TRUE,
  state = "OR",
  verbose = TRUE
)

#Summarize by year, state, and mode and add stock split. Historical estimates 
#are retained only. 
hist_or_catch <- catch_hist$OR |>
  dplyr::group_by(year, state, mode) |>
  dplyr::mutate(retained_mt = NUMBER_OF_FISH * calc_wgt_kg/1000) |>
  dplyr::summarize("total_n" = sum(NUMBER_OF_FISH, na.rm = TRUE),
                   "retained_mt" = sum(retained_mt, na.rm = TRUE)) |>
  dplyr::mutate(source = "histOR",
                stock = "north",
                fleet = paste0(state, "_rec")) |>
  data.frame()

#Now combine over mode since total in weight is provided. Historical estimates 
#are retained only.
hist_or_catch <- hist_or_catch |>
  dplyr::group_by(year, state) |>
  dplyr::summarize("retained_mt" = sum(retained_mt, na.rm = TRUE)) |>
  dplyr::mutate(source = "histOR",
                stock = "north",
                fleet = paste0(state, "_rec")) |>
  data.frame()


############################################################################################-
#	Get into model format, fill gaps, and discard amounts, and then output as .rda and .csv ------------
############################################################################################-

##
#Combine all the various datasets into a single dataset. For the .rda, use only
#a subset of the variables. Convert the columns names for catch in weight to a 
#single "catch" term
#Note that we exclude the 1980 MRFSS estimate for CA here, and instead use the 1980
#estimate from the 2021 model for CA
##
var_names <- c("year", "stock", "fleet", "catch", "source")

catch_rec <- dplyr::bind_rows(
  ca_hist_n[,var_names],
  ca_hist_s[,var_names],
  hist_wa_catch |> 
    dplyr::rename(catch = retained_mt) |>
    dplyr::select(all_of(var_names)),
  hist_or_catch |> 
    dplyr::rename(catch = retained_mt) |>
    dplyr::select(all_of(var_names)),
  or_74to78 |>
    dplyr::rename(catch = retained_mt) |>
    dplyr::select(all_of(var_names)),
  mrfss_catch |> 
    dplyr::filter(year > 1980) |> 
    dplyr::rename(catch = total_mt) |>
    dplyr::select(all_of(var_names)),
  rec_catch |> 
    dplyr::rename(catch = total_mt) |>
    dplyr::select(all_of(var_names)),
  ca_covid |>
    dplyr::rename(catch = total_mt) |>
    dplyr::select(all_of(var_names)),
  or_sebs |>
    dplyr::rename(catch = TOTAL) |>
    dplyr::select(all_of(var_names))
) |>  
  dplyr::arrange(stock, fleet, year)

#Now add across sources that have the same year
out <- catch_rec %>%
  dplyr::group_by(year, stock, fleet) %>%
  dplyr::summarise(
    catch = sum(catch, na.rm = TRUE),
    source = paste(unique(source), collapse = "_")
  ) |>
  dplyr::arrange(stock, fleet, year) |>
  data.frame()


##
#Fill in any remaining gaps
##

#Replace the 2004 estimates from MRFSS with an interpolated estimate from 2003 and 2005
#The reason is that the MRFSS 2004 estimate is not complete. This is also what was
#done for 2021 cycle
out[which(out$year == 2004 & out$fleet == "CA_rec"), "catch"] <- out |>
  dplyr::filter(year %in% c(2003, 2005), fleet == "CA_rec") |>
  dplyr::group_by(stock) |>
  dplyr::summarize(interp = mean(catch)) |>
  dplyr::select(interp)
out[which(out$year == 2004 & out$fleet == "CA_rec"), "source"] <- "interpolate"


##
#Add discards
##
#Use ratios of dead discards to retained for historical California (1929-1980),
#historical Oregon (1974-2000), and historical Washington (1967-1989), and years
#from recfin in Washington where released information is not available (1990-2004).
out[which(out$year %in% c(1929:1980) & out$fleet == "CA_rec"), "catch"] <- 
  as.numeric(1 + round(mean_ratio80_89[which(mean_ratio80_89$state %in% "CA"), "ratio"], 2)) *
  out[which(out$year %in% c(1929:1980) & out$fleet == "CA_rec"), "catch"]

out[which(out$year %in% c(1974:2000) & out$fleet == "OR_rec"), "catch"] <- 
  as.numeric(1 + round(mean_ratio80_89[which(mean_ratio80_89$state %in% "OR"), "ratio"], 2)) *
  out[which(out$year %in% c(1974:2000) & out$fleet == "OR_rec"), "catch"]

out[which(out$year %in% c(1967:2004) & out$fleet == "WA_rec"), "catch"] <- 
  as.numeric(1 + round(mean_ratio80_89[which(mean_ratio80_89$state %in% "WA"), "ratio"], 2)) * 
  out[which(out$year %in% c(1967:2004) & out$fleet == "WA_rec"), "catch"] 


##
#Save the overall catch file as an .rda and .csv
##
data_recreational_catch <- out
usethis::use_data(data_recreational_catch, overwrite = TRUE)

write.csv(data_recreational_catch, file.path(dir, "data_output", "Recreational", "catch_recreational.csv"))


############################################################################################-
#
# Compare amounts with previous (2021) assessment----------------
#
############################################################################################-

#Obtain catch time series from previous assessment
baseN <- get_inputs_ling(
  area = "n",
  dir = "models/models from previous years/2021.n.023.001_fixWAreccatchhistory"
)
baseS <- ling_inputs <- get_inputs_ling(
  area = "s", 
  dir = "models/models from previous years/2021.s.018.001_fixTri3")

wa_2021 <- baseN$dat$catch[baseN$dat$catch$fleet == get_fleet("Rec_WA")$num, c("year", "catch")]
or_2021 <- baseN$dat$catch[baseN$dat$catch$fleet == get_fleet("Rec_OR")$num, c("year", "catch")]
caN_2021 <- baseN$dat$catch[baseN$dat$catch$fleet == get_fleet("Rec_CA")$num, c("year", "catch")]
caS_2021 <- baseS$dat$catch[baseS$dat$catch$fleet == get_fleet("Rec_CA")$num, c("year", "catch")]

#Set up individual values for 2027 by fleet
wa_2027 <- out |> dplyr::filter(fleet == "WA_rec")
or_2027 <- out |> dplyr::filter(fleet == "OR_rec")
caN_2027 <- out |> dplyr::filter(fleet == "CA_rec", stock == "north")
caS_2027 <- out |> dplyr::filter(fleet == "CA_rec", stock == "south")

#Plot differences
ggplot(data = out, aes(x = year, y = catch, color = paste0(stock, "_", fleet))) +
  geom_line(lty = 2) + 
  labs(color = "Fleet") +
  geom_line(data = caN_2021, aes(x = year, y = catch, color = "north_CA_rec"), lty = 1) +
  geom_line(data = caS_2021, aes(x = year, y = catch, color = "south_CA_rec"), lty = 1) +
  geom_line(data = or_2021, aes(x = year, y = catch, color = "north_OR_rec"), lty = 1) +
  geom_line(data = wa_2021, aes(x = year, y = catch, color = "north_WA_rec"), lty = 1)
ggplot2::ggsave(filename = file.path(dir, "data_output", "Recreational", "rec_catch_comparisons.png"),
                height = 4, width = 6)

#Calculate so can exact differences
or_comb <- dplyr::left_join(or_2027, or_2021, by = "year") |>
  dplyr::rename(catch_2027 = "catch.x", catch_2021 = "catch.y") |>
  dplyr::mutate(diff = catch_2027-catch_2021)
wa_comb <- dplyr::left_join(wa_2027, wa_2021, by = "year") |>
  dplyr::rename(catch_2027 = "catch.x", catch_2021 = "catch.y")  |>
  dplyr::mutate(diff = catch_2027-catch_2021)
caN_comb <- dplyr::left_join(caN_2027, caN_2021, by = "year") |>
  dplyr::rename(catch_2027 = "catch.x", catch_2021 = "catch.y") |>
  dplyr::mutate(diff = catch_2027-catch_2021)
caS_comb <- dplyr::left_join(caS_2027, caS_2021, by = "year") |>
  dplyr::rename(catch_2027 = "catch.x", catch_2021 = "catch.y") |>
  dplyr::mutate(diff = round(catch_2027-catch_2021,2))


#------------------------------------------------------------------------------#
#  EVERYTHING BELOW THIS IS COPIED FROM catch.RMD FROM 2021 and NO LONGER NEEDED
#  SAVING IN CASE WE NEED TO COMPARE AMOUNTS AND MATCH PROCESS FROM 2021
#  ONCE CONFIRM A MATCH CAN DELETE WHAT IS BELOW
#------------------------------------------------------------------------------#

###############################################################################
# Recreational data
###############################################################################
catch_rec_2000 <- RecFIN::read_cte501(
  file = dir(file.path("..", "data-raw"), pattern = grep_rec_501, full.names = TRUE, recursive = TRUE)
) %>%
  dplyr::mutate(Source = "RecFIN") %>%
  dplyr::filter(!grepl("CAN|MEX|PUG", WATER_AREA_NAME)) %>%
  dplyr::mutate(
    area = dplyr::case_when(
      grepl("REDWOOD", PORT_NAME) ~ "North",
      state == "CA" ~ "South",
      TRUE ~ "North"
    ),
    source = "CRFS"
  )

catch_rec_1980 <- RecFIN::read_mrfss(
  file = dir(file.path("..", "data-raw"), pattern = grep_rec_mrfss, full.names = TRUE, recursive = TRUE)
) %>%
  dplyr::filter(
    SPECIES_NAME == lingcod::utils_name(type = "Common"),
    Year > min(Year)
  ) %>%
  dplyr::mutate(Source = "RecFIN")

bio_rec_recfin <- utils::read.csv(
  file = dir_recent(file.path("..", "data-raw"), pattern = grep_recweightfile),
  header = TRUE
) %>% dplyr::rename(Year = "RECFIN_YEAR") %>%
  dplyr::mutate(
    AGENCY_WEIGHT_KG = dplyr::case_when(
      grepl("^G", AGENCY_WEIGHT_UNITS) ~ AGENCY_WEIGHT / 1000,
      TRUE ~ AGENCY_WEIGHT,
    ),
    sex = dplyr::case_when(
      FISH_SEX %in% c(2, "F") ~ "F",
      FISH_SEX %in% c(1, "M") ~ "M",
      FISH_SEX %in% c(3, 8, "U") ~ "U"
    )
  ) %>%
  # Remove bad sample for lingcod, already emailed Jason and Theresa T.
  dplyr::filter(!(RECFIN_DATE == "07/25/2007" & RECFIN_LENGTH_MM > 7499))

# Mean length to convert numbers to weight
bio_rec_recfin_meanlength <- bio_rec_recfin %>%
  dplyr::group_by(STATE_NAME, IS_RETAINED) %>%
  dplyr::summarize(
    mean_length = mean(RECFIN_LENGTH_MM, na.rm = TRUE),
    n = dplyr::n(),
    .groups = "keep"
  )

# Washington recreational data
catch_rec_WA <- suppressWarnings(suppressMessages(
  dplyr::bind_rows(.id = "Type", mapply(readxl::read_excel,
                                        MoreArgs = list(
                                          col_names = FALSE,
                                          col_types = "numeric",
                                          .name_repair = "minimal",
                                          path = dir(
                                            file.path("..", "data-raw"),
                                            pattern = grep_rec_wa,
                                            full.names = TRUE,
                                            recursive = TRUE
                                          )
                                        ),
                                        sheet = c(OSP = 1, PSSP = 2, historical = 3),
                                        skip = c(2, 1, 1),
                                        n_max = c(Inf, 15, Inf),
                                        SIMPLIFY = FALSE
  )) %>%
    dplyr::rename(Year = 2, LINGCOD = 3, RELEASED = 4)
) %>%
  dplyr::select(1:4)
) %>%
  dplyr::filter(!is.na(Year)) %>%
  dplyr::group_by(Year) %>%
  dplyr::summarize(.groups = "keep",
                   num = sum(LINGCOD + ifelse(is.na(RELEASED), 0, RELEASED) * 0.07),
                   numdeaddiscard = sum(ifelse(is.na(RELEASED), 0, RELEASED) * 0.07),
                   numretained = sum(LINGCOD)
  ) %>%
  dplyr::ungroup() %>%
  dplyr::mutate(interpolate = 0) %>%
  tidyr::complete(Year = tidyr::full_seq(Year, 1), fill = list(interpolate = 999)) %>%
  dplyr::mutate(
    num = stats::approx(Year, num, n = length(Year))$y,
    interpolate = dplyr::case_when(
      interpolate == 999 ~ num,
      TRUE ~ interpolate
    ),
    mean_length = bio_rec_recfin_meanlength %>% dplyr::filter(STATE_NAME == "WASHINGTON") %>% dplyr::pull(mean_length),
    mean_weight = lw.WCGBTS[["all"]][["a"]] * (mean_length / 10)^(lw.WCGBTS[["all"]][["b"]]),
    mt = mean_weight / 1000 * num,
    state = "WA",
    mtdeaddiscard = mean_weight / 1000 * numdeaddiscard,
    mtretained = mean_weight / 1000 * numretained,
  )

gg <- ggplot2::ggplot(catch_rec_WA, ggplot2::aes(Year, mtretained)) +
  ggplot2::geom_line() +
  ggplot2::geom_line(ggplot2::aes(y = mtdeaddiscard), col = "red") +
  ggplot2::geom_line(ggplot2::aes(y = mt), col = "green") +
  ggplot2::labs(ylab = "mt") +
  ggplot2::theme_bw() + 
  ggplot2::xlim(c(2000, 2020)) +
  ggplot2::ylab("mt")
ggplot2::ggsave(gg, filename = file.path("..", "figures", "catch_rec_WA_retainedvdead.png"))

# Oregon recreational data
catch_rec_OR <- dplyr::full_join(by = c("Year", "mt"), .id = "dataset",
                                 # OR data from Ali
                                 readxl::read_excel(
                                   path = dir(
                                     file.path("..", "data-raw"),
                                     pattern = grep_rec_or,
                                     full.names = TRUE,
                                     recursive = TRUE
                                   ),
                                   sheet = 2
                                 ) %>%
                                   dplyr::rename(Year = YEAR) %>%
                                   dplyr::group_by(Year) %>%
                                   dplyr::mutate(mt = sum(`TOTAL MORTALITY_MT`)) %>%
                                   dplyr::select(!dplyr::matches("RET|REL")) %>%
                                   tidyr::spread(key = MODE, value = `TOTAL MORTALITY_MT`),
                                 # 2017 dat file from Northern model
                                 last_ssdat[[1]][["catch"]] %>%
                                   dplyr::filter(
                                     fleet == grep("OR", ignore.case = TRUE, last_ssdat[[1]][["fleetnames"]]),
                                     catch > 0
                                   ) %>%
                                   dplyr::rename(Year = year, mt = catch) %>%
                                   dplyr::select(Year, mt)
) %>%
  dplyr::distinct(Year, .keep_all = TRUE) %>%
  dplyr::arrange(Year) %>%
  dplyr::mutate(area = "North", state = "OR")

# California recreational data
# albin
# 2020-11-06 E.J. Dick, M. Monk, C. Wetzel, J. Budrick, I. Taylor
# engaged in an email conversation but it pertained to Point Reyes, i.e.,
# split between Mendocino/Sonoma and San Francisco, around 38.25
#
# 2021-04-14 E.J. Dick, M. Monk, I. Taylor, and K.F. Johnson
# engaged in a video chat regarding how to split at 40-10 because
# Redwood includes Humboldt County with Shelter Cove rather than
# Humboldt County without Shelter Cove, which is what we want.
# E.J. does not know of any other way to partition MRFSS data that has
# two groups, Northern and Southern, for SUB_REGION_NAME == CA
#   * 1990-1992 San Luis Obispo County in Southern region
#   * 1993-.... San Luis Obispo County in Northern region
#
# csv is group = "35. LINGCOD" of Table 1 in Albin et al. 1993 which
# contains county-specific catch estimates for 1981-1986
data_albin <- read.csv(file = file.path("..", "data-raw", file_albin),
                       skip = 2, header = TRUE, check.names = FALSE
) %>%
  rlang::set_names(paste(sep = "_",
                         read.csv(
                           file = file.path("..", "data-raw", file_albin),
                           skip = 1, header = FALSE, check.names = FALSE, nrows = 1
                         ),
                         colnames(.))
  ) %>%
  dplyr::rename(Year = "NA_Year") %>%
  tidyr::gather("type", "value", -Year) %>%
  tidyr::separate(type, into = c("Area", "type"), sep = "_") %>%
  tidyr::spread(key = "type", value = "value") %>%
  dplyr::arrange(Area) %>%
  dplyr::mutate(Source = "albinetal1993") %>%
  dplyr::filter(Area != "Total") %>%
  dplyr::group_by(Year) %>%
  dplyr::mutate(sum = sum(Est)) %>%
  dplyr::group_by(Area, Year) %>%
  dplyr::mutate(prop_source = Est / sum) %>%
  dplyr::ungroup()

albinmeanpropN <- data_albin %>%
  dplyr::group_by(Year) %>%
  dplyr::mutate(YearT = sum(Est)) %>%
  dplyr::ungroup() %>% dplyr::group_by(Area) %>%
  dplyr::summarize(wm = stats::weighted.mean(prop_source, w = YearT)) %>%
  dplyr::filter(grepl("Del", Area)) %>% dplyr::pull(wm)
catch_rec_CA <- catch_rec_1980 %>%
  dplyr::filter(state == "CA") %>%
  dplyr::group_by(Year, state) %>%
  dplyr::summarize(
    mt = sum(WGT_AB1, na.rm = TRUE) / 1000,
    .groups = "keep"
  ) %>%
  dplyr::ungroup() %>%
  dplyr::mutate(source = "MRFSS") %>%
  dplyr::full_join(
    by = c("Year", "state", "mt", "source"),
    x = .,
    y = dplyr::anti_join(
      by = c("Year", "mt", "state", "source"),
      y = .,
      x = last_ssdat[[2]][["catch"]] %>%
        dplyr::mutate(state = "CA", source = "old SS") %>%
        dplyr::filter(
          fleet == grep("CA_REC", last_ssdat[[2]][["fleetnames"]]),
          catch > 0,
          year < min(catch_rec_1980$Year)
        ) %>%
        dplyr::select(-seas, -catch_se, -fleet) %>%
        dplyr::rename(Year = year, mt = catch)
    )) %>%
  tidyr::crossing(area = get_groups(info_groups)) %>%
  dplyr::mutate(
    mt = dplyr::case_when(
      state == "CA" & area == "North" ~ mt * albinmeanpropN,
      state == "CA" & area == "South" ~ mt * (1 - albinmeanpropN),
      TRUE ~ mt
    )
  ) %>%
  dplyr::full_join(
    by = c("Year", "state", "mt", "source", "area"),
    x = .,
    y = catch_rec_2000 %>%
      dplyr::group_by(area, state, Year, source) %>%
      dplyr::summarize(mt = sum(TOTAL_MORTALITY_MT), .groups = "keep") %>%
      dplyr::filter(state == "CA") %>%
      dplyr::ungroup()
  ) %>%
  dplyr::group_by(area) %>%
  tidyr::complete(
    Year = tidyr::full_seq(Year, 1),
    fill = list(source = "interpolate", state = "CA")
  ) %>%
  dplyr::mutate(mt = stats::approx(Year, mt, n = length(Year))$y) %>%
  dplyr::ungroup()

###############################################################################
# Summarize recreational catches
# 1 For use in the stock assessment
# 2 For Table 1 in the document
###############################################################################

#### # 1
data_catch_rec <- dplyr::full_join(
  by = c("Year", "mt", "state"),
  catch_rec_WA,
  catch_rec_OR,
) %>%
  dplyr::select(Year, mt, state) %>%
  dplyr::mutate(area = "North") %>%
  dplyr::full_join(
    y = catch_rec_CA,
    by = c("Year", "area", "state", "mt"),
  )

# 2021-07-13 Day 2 STAR requests to fix a mistake in WA rec landings
# gg <- catch_rec %>%
#   dplyr::filter(area=="North") %>%
#   ggplot2::ggplot(ggplot2::aes(Year, mt,group=state,col=state)) +
#   ggplot2::geom_line(size = 1.1) +
#   ggplot2::theme_bw() +
#   ggplot2::theme(legend.position = c(0.1, 0.87)) +
#   ggplot2::scale_color_manual(values = c(rev(get_fleet("Rec", col = "col.n")), "black"))
# ggplot2::ggsave(plot = gg, filename = file.path("..", "figures", "catch_rec_WA_correcttotallandings.png"))

#### # 2
catch_fordoc <- dplyr::full_join(
  x = catch_comm_fordoc %>%
    dplyr::mutate(state = paste0(fleet, "-", state)) %>%
    dplyr::select(-fleet) %>%
    tidyr::spread("state", "mt"),
  y = catch_rec %>%
    # dplyr::mutate(state = paste0("rec-", state)) %>%
    dplyr::select(-source) %>%
    tidyr::spread("state", "mt"),
  by = c("Year", "area")
) %>%
  dplyr::mutate_if(is.numeric, tidyr::replace_na, 0) %>%
  dplyr::mutate(Total = purrr::reduce(dplyr::select(., !dplyr::matches("Year|area")), `+`)) %>%
  dplyr::rename_with(~ gsub("FG-", "  ", .x)) %>%
  dplyr::rename_with(~ gsub("TW-", " ", .x)) %>%
  dplyr::filter(Total != 0, Year < as.numeric(substr(Sys.Date(), 1, 4))) %>%
  dplyr::mutate_at(3:NCOL(.), ~ sprintf("%.2f", .x))

catchcaption <- "Commercial (by fleet and state) and recreational (by state) landings (mt) with yearly totals. Commercial landings were modeled as gear-specific landings and separated here by state for information purposes only."
catchlabel <- "table-catchbystate"
kableExtra::kbl(catch_fordoc %>% dplyr::filter(area == "North") %>% dplyr::select(-area),
                booktabs = TRUE, longtable = TRUE,
                caption = catchcaption, label = catchlabel, format = "latex",
                align = "r",
) %>%
  kableExtra::kable_styling(latex_options = c("repeat_header")) %>%
  kableExtra::add_header_above(c(" ", "Fixed gear" = 3, "Trawl" = 3, "Recreational" = 3, "")) %>%
  kableExtra::save_kable(file = file.path("..", "tables", paste0(catchlabel, "-n-", ".tex")))
kableExtra::kbl(catch_fordoc %>% dplyr::filter(area == "South") %>% dplyr::select(-area),
                booktabs = TRUE, longtable = TRUE,
                caption = catchcaption, label = catchlabel, format = "latex",
                align = "r",
) %>%
  kableExtra::add_header_above(c(" ", "Fixed gear" = 3, "Trawl" = 3, "Recreational" = 3, "")) %>%
  kableExtra::kable_styling(latex_options = c("repeat_header")) %>%
  kableExtra::save_kable(file = file.path("..", "tables", paste0(catchlabel, "-s-", ".tex")))

###############################################################################
# Save the data
###############################################################################
save.image(file = file.path("..", "data-raw", "catch_data_rec.RData"))
usethis::use_data(data_catch_rec, overwrite = TRUE)

gg <- bio_rec_recfin %>%
  dplyr::group_by(Year, STATE_NAME, AGENCY_WEIGHT_UNITS, IS_RETAINED, sex) %>%
  dplyr::summarize(.groups = "keep",
                   mean = mean(RECFIN_LENGTH_MM, na.rm = TRUE)
  ) %>%
  ggplot2::ggplot(ggplot2::aes(Year, mean, col = STATE_NAME, lty = STATE_NAME)) +
  ggplot2::geom_point(cex = 5, alpha = 0.5) +
  ggplot2::geom_smooth(method = "lm", se = FALSE) +
  ggplot2::scale_color_manual(
    values = get_fleet(value="rec")[,c("col.n")]
  ) +
  ggplot2::ylab("Mean length (mm)") +
  ggplot2::labs(col = "", lty = "") +
  ggplot2::theme_bw() +
  ggplot2::theme(
    legend.position = c(0.15, 0.90),
    strip.background = ggplot2::element_rect(fill = NA)
  ) +
  ggplot2::facet_grid(tolower(IS_RETAINED) ~ factor(sex, labels = c("female", "male", "unknown sex")))
ggsave2(
  gg,
  filename = file.path("..", "figures", "catch-rec-tsrecfinmeanlength.png"),
  caption = paste0(
    "Mean length (mm) of released (top panel) and retained (bottom panel) fish from the ",
    "recreational fishery for Washington (long dashes), ",
    "Oregon (short dashes), and California (solid line) ",
    " by sex (columns). ",
    "The average length of retained fish across all years was used to translate ",
    "numbers to weight for Washington."
  ),
  alttext = paste(
    ""
  )
)

gg <- ggplot2::ggplot(
  data_catch_rec %>%
    dplyr::group_by(Year, state) %>%
    dplyr::summarize(mt = sum(mt), .groups = "keep") %>%
    dplyr::ungroup(),
  ggplot2::aes(Year, mt)
) +
  ggplot2::geom_line(ggplot2::aes(col = state), lty = 2) +
  ggplot2::scale_color_manual(
    values = rev(get_fleet(value="rec")[,c("col.n")])
  ) +
  ggplot2::geom_line(
    lty = 1,
    col = get_fleet(value="CA")[,c("col.n")],
    data = last_ssdat[[2]][["catch"]] %>%
      dplyr::filter(fleet == grep("REC", last_ssdat[[2]][["fleetnames"]]), catch > 0),
    ggplot2::aes(year, catch)
  ) +
  ggplot2::geom_line(
    lty = 1,
    col = get_fleet(value="OR")[,c("col.n")],
    data = last_ssdat[[1]][["catch"]] %>%
      dplyr::filter(fleet == grep("OR", last_ssdat[[1]][["fleetnames"]]), catch > 0),
    ggplot2::aes(year, catch)
  ) +
  ggplot2::geom_line(
    lty = 1,
    col = get_fleet(value="WA")[,c("col.n")],
    data = last_ssdat[[1]][["catch"]] %>%
      dplyr::filter(fleet == grep("WA", last_ssdat[[1]][["fleetnames"]]), catch > 0),
    ggplot2::aes(year, catch)
  ) +
  ggplot2::theme_bw() +
  ggplot2::theme(legend.position = c(0.1, 0.8)) +
  ggplot2::ylab("Recreational landings (mt)")
ggsave2(
  gg,
  filename = file.path("..", "figures", "catch-rec-ca-oldts.png"),
  caption = paste0(
    "Comparison of recreational landings from this assessment (dashed line) versus ",
    "the previous assessment (solid line) for each state (colors). ",
    "The previous assessment used numbers for WA recreational landings, whereas this assessment used weight."
  ),
  alttext = paste(
    ""
  )
)

gg <- ggplot2::ggplot(
  catch_rec_CA,
  ggplot2::aes(Year, mt, col = area)
) +
  ggplot2::geom_point(ggplot2::aes(pch = source)) +
  ggplot2::geom_line() +
  ggplot2::scale_colour_manual(
    values = unlist(use.names = FALSE, get_fleet("CA", col = c("col.n", "col.s")))
  ) +
  ggplot2::theme_bw() +
  ggplot2::ylab("Recreational California landings (mt)")
ggsave2(
  gg,
  filename = file.path("..", "figures", "catch-rec-CA-ts.png"),
  caption = paste0(
    "Time series of California recreational landings (mt) for the ",
    "northern (darker color) and southern (lighter color) areas. ",
    "The shape of the points indicates the information source ",
    "(California Recreational Fisheries Survey, CRFS; linear interpolation, interpolate; ",
    "Marine Recreational Fisheries Statistics Survey, MRFSS; ",
    "old Stock Synthesis, SS, model)."
  ),
  alttext = paste(
    ""
  )
)

gg <- ggplot2::ggplot(
  data_catch_rec,
  ggplot2::aes(Year, mt, col = interaction(area, state, sep = " "))
) +
  ggplot2::geom_line(size=1.2) +
  ggplot2::scale_color_manual(
    values = unlist(use.names = FALSE, get_fleet(value="rec")[c(3,3,2,1), c("col.n", "col.s")])[c(1,5,3,4)]
  ) +
  ggplot2::labs(col = "fleet") +
  ggplot2::ylab("Recreational landings (mt)") +
  ggplot2::theme_bw()
ggsave2(
  gg,
  filename = file.path("..", "figures", "catch-rec-ts.png"),
  caption = paste0(
    "Time series of recreational landings by state and area."
  ),
  alttext = paste(
    ""
  )
)
