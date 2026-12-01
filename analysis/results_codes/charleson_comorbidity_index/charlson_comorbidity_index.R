
# ============================================================
# OPENSAFELY: CHARLSON COMORBIDITY INDEX (CCI)
# Pharmacy First (PF) versus General Practice (GP)
# Memory-optimised implementation
# ============================================================

# ------------------------------------------------------------
# 1. PACKAGES AND OUTPUT DIRECTORY
# ------------------------------------------------------------

library(readr)
library(dplyr)
library(tidyr)
library(ggplot2)
library(lubridate)
library(scales)

output_dir <- "output/charlson_comorbity_index"

dir.create(
  output_dir,
  recursive = TRUE,
  showWarnings = FALSE
)

input_file <- "output/dataset_patients_2022-02-01.csv.gz"

# ------------------------------------------------------------
# 2. CONDITIONS AND VARIABLES
# ------------------------------------------------------------

conditions_to_keep <- c(
  "impetigo",
  "insectbite",
  "otitismedia",
  "shingles",
  "sinusitis",
  "sorethroat",
  "uti"
)

comorbidity_vars <- c(
  "cancer_comor",
  "cvd_comor",
  "copd_comor",
  "heart_failure_comor",
  "connective_tissue_comor",
  "dementia_comor",
  "diabetes_comor",
  "diabetes_complications_comor",
  "hemiplegia_comor",
  "hiv_comor",
  "metastatic_cancer_comor",
  "mild_liver_comor",
  "moderate_severe_liver_comor",
  "moderate_severe_renal_comor",
  "mi_comor",
  "peptic_ulcer_comor",
  "peripheral_vascular_comor"
)

medication_vars <- c(
  paste0(
    "numerator_pf_medication_",
    conditions_to_keep
  ),
  paste0(
    "numerator_gp_medication_",
    conditions_to_keep
  )
)

required_vars <- c(
  "patient_id",
  "index_date",
  comorbidity_vars,
  medication_vars
)

# ------------------------------------------------------------
# 3. READ ONLY REQUIRED COLUMNS
# ------------------------------------------------------------

df <- read_csv(
  input_file,
  col_select = all_of(required_vars),
  show_col_types = FALSE,
  progress = FALSE
)

# Check required variables
missing_vars <- setdiff(required_vars, names(df))

if (length(missing_vars) > 0) {
  stop(
    "Missing variables: ",
    paste(missing_vars, collapse = ", ")
  )
}

# ------------------------------------------------------------
# 4. CALCULATE CHARLSON COMORBIDITY INDEX
# ------------------------------------------------------------

# Original Charlson weights

df$charlson_score <- with(df,

  2L * (cancer_comor == 1L) +

  1L * (cvd_comor == 1L) +

  1L * (copd_comor == 1L) +

  1L * (heart_failure_comor == 1L) +

  1L * (connective_tissue_comor == 1L) +

  1L * (dementia_comor == 1L) +

  1L * (diabetes_comor == 1L) +

  2L * (diabetes_complications_comor == 1L) +

  2L * (hemiplegia_comor == 1L) +

  6L * (hiv_comor == 1L) +

  6L * (metastatic_cancer_comor == 1L) +

  1L * (mild_liver_comor == 1L) +

  3L * (moderate_severe_liver_comor == 1L) +

  2L * (moderate_severe_renal_comor == 1L) +

  1L * (mi_comor == 1L) +

  1L * (peptic_ulcer_comor == 1L) +

  1L * (peripheral_vascular_comor == 1L)
)

# ------------------------------------------------------------
# 5. CHARLSON CATEGORIES
# ------------------------------------------------------------

df$charlsonGrp <- cut(
  df$charlson_score,
  breaks = c(-Inf, 0, 2, 4, 6, Inf),
  labels = c(1, 2, 3, 4, 5)
)

df$year <- lubridate::year(df$index_date)

# Check score distribution
print(table(df$charlson_score, useNA = "ifany"))

print(table(df$charlsonGrp, useNA = "ifany"))

# ------------------------------------------------------------
# 6. PROCESS ONE CONDITION-SETTING COMBINATION
# ------------------------------------------------------------

# Instead of pivot_longer() across the entire dataset,
# process one medication variable at a time.

process_condition <- function(data, condition, setting) {

  medication_column <- paste0(
    "numerator_",
    tolower(setting),
    "_medication_",
    condition
  )

  # Retain only relevant patients for this combination
  temp <- data %>%
    filter(
      !is.na(.data[[medication_column]]),
      .data[[medication_column]] > 0
    ) %>%
    select(
      patient_id,
      year,
      charlson_score
    )

  # Aggregate CCI by year
  summary_year <- temp %>%
    group_by(year) %>%
    summarise(
      n = n_distinct(patient_id),
      mean_cci = mean(charlson_score, na.rm = TRUE),
      sd_cci = sd(charlson_score, na.rm = TRUE),
      median_cci = median(charlson_score, na.rm = TRUE),
      Q1 = quantile(charlson_score, 0.25, na.rm = TRUE),
      Q3 = quantile(charlson_score, 0.75, na.rm = TRUE),
      .groups = "drop"
    ) %>%
    mutate(
      condition = condition,
      setting = setting,
      .before = 1
    )

  # Aggregate distribution by CCI score
  summary_distribution <- temp %>%
    count(charlson_score, name = "n") %>%
    mutate(
      percentage = n / sum(n) * 100,
      condition = condition,
      setting = setting
    ) %>%
    select(
      condition,
      setting,
      charlson_score,
      n,
      percentage
    )

  # Return only aggregated outputs
  list(
    yearly = summary_year,
    distribution = summary_distribution
  )
}

# ------------------------------------------------------------
# 7. PROCESS ALL CONDITIONS AND SETTINGS
# ------------------------------------------------------------

results <- list()

for (condition in conditions_to_keep) {

  for (setting in c("PF", "GP")) {

    message(
      "Processing: ",
      condition,
      " - ",
      setting
    )

    results[[paste(condition, setting, sep = "_")]] <-
      process_condition(
        data = df,
        condition = condition,
        setting = setting
      )

    invisible(gc())
  }
}

# ------------------------------------------------------------
# 8. COMBINE AGGREGATED RESULTS
# ------------------------------------------------------------

cci_yearly <- bind_rows(
  lapply(results, function(x) x$yearly)
)

cci_distribution <- bind_rows(
  lapply(results, function(x) x$distribution)
)

# ------------------------------------------------------------
# 9. OVERALL PF VERSUS GP COMPARISON
# ------------------------------------------------------------

# Important:
# Each condition-setting combination is summarised separately.
# This is not a unique-patient overall cohort estimate.

cci_comparison <- cci_yearly %>%
  group_by(year, setting) %>%
  summarise(
    n_condition_records = sum(n, na.rm = TRUE),

    mean_cci = weighted.mean(
      mean_cci,
      w = n,
      na.rm = TRUE
    ),

    .groups = "drop"
  )

# ------------------------------------------------------------
# 10. CONDITION-SPECIFIC SUMMARY
# ------------------------------------------------------------

cci_by_condition <- cci_yearly %>%
  select(
    year,
    condition,
    setting,
    n,
    mean_cci,
    sd_cci,
    median_cci,
    Q1,
    Q3
  )

# ------------------------------------------------------------
# 11. SAVE CSV OUTPUTS
# ------------------------------------------------------------

write_csv(
  cci_comparison,
  file.path(output_dir, "cci_comparison.csv")
)

write_csv(
  cci_by_condition,
  file.path(output_dir, "cci_by_condition.csv")
)

write_csv(
  cci_distribution,
  file.path(output_dir, "cci_distribution.csv")
)

# ------------------------------------------------------------
# 12. PLOT: OVERALL CCI OVER TIME
# ------------------------------------------------------------

p_cci <- ggplot(
  cci_comparison,
  aes(
    x = year,
    y = mean_cci,
    colour = setting,
    group = setting
  )
) +

  geom_line(linewidth = 1) +

  geom_point(size = 3) +

  labs(
    title = "Charlson Comorbidity Index over time",
    subtitle = "Weighted mean CCI by healthcare setting",
    x = "Year",
    y = "Mean Charlson Comorbidity Index",
    colour = "Setting"
  ) +

  theme_minimal(base_size = 13) +

  theme(
    plot.title = element_text(face = "bold"),
    legend.position = "bottom",
    panel.grid.minor = element_blank()
  )

ggsave(
  filename = file.path(
    output_dir,
    "cci_comparison.png"
  ),
  plot = p_cci,
  width = 10,
  height = 6,
  dpi = 300
)

# ------------------------------------------------------------
# 13. PLOT: CCI BY CONDITION AND SETTING
# ------------------------------------------------------------

p_cci_box <- ggplot(
  cci_by_condition,
  aes(
    x = setting,
    y = median_cci,
    colour = setting
  )
) +

  geom_point(size = 2.5) +

  geom_errorbar(
    aes(
      ymin = Q1,
      ymax = Q3
    ),
    width = 0.15,
    linewidth = 0.7
  ) +

  facet_wrap(
    ~condition,
    scales = "free_y",
    ncol = 4
  ) +

  labs(
    title = "Charlson Comorbidity Index by condition and setting",
    subtitle = "Median and interquartile range",
    x = "Healthcare setting",
    y = "Charlson Comorbidity Index"
  ) +

  theme_minimal(base_size = 12) +

  theme(
    legend.position = "none",
    strip.text = element_text(face = "bold"),
    plot.title = element_text(face = "bold")
  )

ggsave(
  filename = file.path(
    output_dir,
    "CCI_by_condition_setting.png"
  ),
  plot = p_cci_box,
  width = 15,
  height = 10,
  dpi = 300
)

# ------------------------------------------------------------
# 14. PLOT: CCI DISTRIBUTION
# ------------------------------------------------------------

p_cci_distribution <- ggplot(
  cci_distribution,
  aes(
    x = setting,
    y = percentage,
    fill = factor(charlson_score)
  )
) +

  geom_col(
    position = "stack",
    width = 0.7
  ) +

  facet_wrap(
    ~condition,
    ncol = 3
  ) +

  scale_y_continuous(
    labels = scales::label_percent(scale = 1),
    limits = c(0, 100),
    breaks = seq(0, 100, 20)
  ) +

  scale_fill_brewer(
    palette = "YlOrRd",
    name = "Charlson score"
  ) +

  labs(
    title = "Distribution of comorbidity severity by condition and setting",
    x = "Healthcare setting",
    y = "Percentage of patients"
  ) +

  theme_minimal(base_size = 12) +

  theme(
    plot.title = element_text(face = "bold"),
    strip.text = element_text(face = "bold")
  )

ggsave(
  filename = file.path(
    output_dir,
    "CCI_distribution_stacked.png"
  ),
  plot = p_cci_distribution,
  width = 15,
  height = 10,
  dpi = 300
)

# ------------------------------------------------------------
# 15. FINAL CHECKS
# ------------------------------------------------------------

print(cci_comparison)

print(cci_by_condition)

print(cci_distribution)

message("CCI analysis completed successfully.")

# Release unused objects
rm(results)

invisible(gc())

# ============================================================
# END OF SCRIPT
# ============================================================
