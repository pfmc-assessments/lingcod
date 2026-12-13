# IPHC data exploration
# I went to https://www.iphc.int/data/fiss-survey-raw-survey-data/ and selected Lingcod only and IPHC regulatory areas 2A, 2B and 2C.
# 

# Libraries ------------------------------------------------------------------------------------
library(tidyverse)

# Load data ------------------------------------------------------------------------------------
 iphc_lingcod <- read_csv(file = "data-raw/IPHC/Non-Pacific halibut data.csv") # includes data from 2A, 2B, 2C
set_data <- read_csv(file = "data-raw/IPHC/Set and Pacific halibut data.csv") # this can be used to get further info about sets
# Stlkey is the unique key for a set; can be used to join set table (set_data) to non-halibut catch table (iphc)

# Set up data ----------------------------------------------------------------------------------
# Trim down the columns needed from the set data table
set_data <- set_data |>
  select(-(c(`Row number`, `O32 Pacific halibut count`:`Effective skates hauled`)))

# Make a full df with IPHC lingcod catch data including set info
iphc <- iphc_lingcod |>
  left_join(set_data, by = c("Stlkey", "Year", "Station", "Setno"))

# Plots and summaries --------------------------------------------------------------------------
iphc_summary <- iphc |> 
  group_by(`IPHC Reg Area`, Year) |>
  count() |>
  ungroup() |>
  group_by(`IPHC Reg Area`) |>
  mutate(mean_n = mean(n),
        max_n = max(n)) |> 
  ungroup()


p1 <- iphc_summary |>
  ggplot(aes(x = Year, y = n)) +
  geom_col(fill = "#235789") +
  geom_hline(aes(yintercept = mean_n), linetype = "dashed", color = "firebrick") +
  scale_y_continuous(expand = c(0,0)) +
  facet_wrap(~`IPHC Reg Area`) +
   geom_text(
    data = \(df) distinct(df, `IPHC Reg Area`, mean_n, max_n), # subsets just to distinct rows w/r/t IPHC area
    aes(x = -Inf, y = Inf,
      label = paste0("Mean: ", round(mean_n, 1), "\nMax: ", max_n)),
    hjust = -0.1, vjust = 1.1, size = 3
  ) +
  ggsidekick::theme_sleek(base_size = 12)

ggsave(p1, filename = "figures_explore/lingcod_sample_sizes.png",
  width = 6, height = 2.5, units = 'in')
