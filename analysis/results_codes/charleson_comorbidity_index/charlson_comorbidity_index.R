
# ============================================================
# CHARLSON COMORBIDITY INDEX (CCI)
# Memory-efficient, chunk-based OpenSAFELY analysis
# ============================================================

library(readr)
library(dplyr)
library(tidyr)
library(ggplot2)
library(lubridate)
library(scales)
library(purrr)
library(here)
# ------------------------------------------------------------
# 1. File paths and settings
# ------------------------------------------------------------

#input_file <- "output/dataset_patients_2022-02-01.csv.gz"
#input_file <- "output/dataset_patients_2026-01-01.csv.gz"
input_file <- "output/patients_by_year/patients_2025_2026.csv"

output_dir <- "output/charlson_comorbity_index"

dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)

# Process 100,000 rows at a time.
# If memory is still an issue, try 25,000 or 50,000.
chunk_size <- 100000

if (!file.exists(input_file)) {
  stop("Input file not found: ", input_file)
}

# ------------------------------------------------------------
# 2. Define the 17 Charlson comorbidity indicators and weights
# ------------------------------------------------------------

cci_weights <- c(
  cancer_comor = 2,
  cvd_comor = 1,
  copd_comor = 1,
  heart_failure_comor = 1,
  connective_tissue_comor = 1,
  dementia_comor = 1,
  diabetes_comor = 1,
  diabetes_complications_comor = 2,
  hemiplegia_comor = 2,
  hiv_comor = 6,
  metastatic_cancer_comor = 6,
  mild_liver_comor = 1,
  moderate_severe_liver_comor = 3,
  moderate_severe_renal_comor = 2,
  mi_comor = 1,
  peptic_ulcer_comor = 1,
  peripheral_vascular_comor = 1
)

cci_vars <- names(cci_weights)
# ------------------------------------------------------------#
# 3. Define the seven conditions and medication columns
# ------------------------------------------------------------
conditions <- c(
  "impetigo",
  "insectbite",
  "otitismedia",
  "shingles",
  "sinusitis",
  "sorethroat",
  "uti"
)

pf_columns <- paste0(
  "numerator_pf_medication_",
  conditions
)

gp_columns <- paste0(
  "numerator_gp_medication_",
  conditions
)

medication_columns <- c(pf_columns, gp_columns)

# ------------------------------------------------------------
# 4. Define the columns required from the input dataset
# ------------------------------------------------------------

required_vars <- c(
  "patient_id",
  "index_date",
  "age",
  cci_vars,
  medication_columns
)

# ------------------------------------------------------------
# 5. Function to calculate Charlson score
# ------------------------------------------------------------

calculate_cci <- function(data) {

  # Preserve missingness:
  # if any component is missing, the total score is NA.
  weighted_components <- Map(
    function(variable, weight) {

      x <- data[[variable]]

      ifelse(
        is.na(x),
        NA_real_,
        ifelse(x == 1, weight, 0)
      )

    },
    names(cci_weights),
    as.numeric(cci_weights)
  )

  data$charlson_score <- Reduce(
    `+`,
    weighted_components
  )

  data$charlsonGrp <- case_when(
    is.na(data$charlson_score) ~ NA_character_,
    data$charlson_score == 0 ~ "zero",
    data$charlson_score <= 2 ~ "low",
    data$charlson_score <= 4 ~ "medium",
    data$charlson_score <= 6 ~ "high",
    data$charlson_score >= 7 ~ "very high"
  )

  data$charlsonGrp <- factor(
    data$charlsonGrp,
    levels = c(
      "zero",
      "low",
      "medium",
      "high",
      "very high"
    )
  )

  data
}

# ------------------------------------------------------------
# 6. Initialise small aggregated tables
# ------------------------------------------------------------

# These objects contain aggregated counts only,
# not patient-level records.

all_counts <- tibble()

all_patient_counts <- tibble()

# ------------------------------------------------------------
# 7. Process each CSV chunk
# ------------------------------------------------------------

process_chunk <- function(data, pos) {

  message(
    "Processing chunk starting at row: ",
    pos
  )

  # Derive calendar year
  data <- data %>%
    mutate(
      year = lubridate::year(as.Date(index_date))
    )

  # Calculate CCI
  data <- calculate_cci(data)

  # ----------------------------------------------------------
  # 7a. Count patients by year, condition, setting and CCI
  # ----------------------------------------------------------

  chunk_counts <- list()

  for (med_col in medication_columns) {

    condition <- sub(
      "^numerator_(pf|gp)_medication_",
      "",
      med_col
    )

    setting <- ifelse(
      grepl("^numerator_pf_", med_col),
      "PF",
      "GP"
    )

    # Important:
    # Do not filter medication numerator > 0.
    # This preserves the original eligible population.

   temp_counts <- data %>%
   filter(
    !is.na(.data[[med_col]]),
    .data[[med_col]] > 0
  ) %>%
  group_by(
    year,
    charlson_score
  ) %>%
  summarise(
    n = n(),
    .groups = "drop"
  ) %>%
  mutate(
    condition = condition,
    setting = setting
    )

    chunk_counts[[med_col]] <- temp_counts
  }

  chunk_counts <- bind_rows(chunk_counts)

  # Append only the aggregated counts
  all_counts <<- bind_rows(
    all_counts,
    chunk_counts
  )

  # ----------------------------------------------------------
  # 7b. Count distinct patients by year
  # ----------------------------------------------------------

  #chunk_patients <- data %>%
   # distinct(year, patient_id) %>%
   # count(
    #  year,
     # name = "n_patients"
    #)
    #
  chunk_patients <- data %>%
  distinct(year, patient_id) %>%
  count(year, name = "n_patients")

  all_patient_counts <<- bind_rows(
    all_patient_counts,
    chunk_patients
  )

  # Release temporary objects
  rm(data, chunk_counts, chunk_patients, temp_counts)

  invisible(NULL)
}

# ------------------------------------------------------------
# 8. Read the CSV in chunks
# Chunked reading
# ------------------------------------------------------------

callback <- DataFrameCallback$new(
  function(x, pos) {

    # Select only the variables required for CCI
    x <- x %>%
      select(all_of(required_vars))%>%
      filter(age >=18)  

    process_chunk(x, pos)
  }
)

read_csv_chunked(
  file = input_file,
  callback = callback,
  chunk_size = chunk_size,
  col_types = cols(.default = col_guess()),
  progress = TRUE
)

message("Finished processing all chunks.")

# ------------------------------------------------------------
# 9. Combine aggregated counts across chunks
# ------------------------------------------------------------

cci_counts <- all_counts %>%
  group_by(
    year,
    setting,
    condition,
    charlson_score
  ) %>%
  summarise(
    n = sum(n),
    .groups = "drop"
  )

patient_counts <- all_patient_counts %>%
  group_by(year) %>%
  summarise(
    n_patients = sum(n_patients),
    .groups = "drop"
  )

rm(all_counts, all_patient_counts)

# ------------------------------------------------------------
# 10. Add Charlson score categories
# ------------------------------------------------------------

cci_counts <- cci_counts %>%
  mutate(
    charlsonGrp = case_when(
      is.na(charlson_score) ~ NA_character_,
      charlson_score == 0 ~ "zero",
      charlson_score <= 2 ~ "low",
      charlson_score <= 4 ~ "medium",
      charlson_score <= 6 ~ "high",
      charlson_score >= 7 ~ "very high"
    ),
    charlsonGrp = factor(
      charlsonGrp,
      levels = c(
        "zero",
        "low",
        "medium",
        "high",
        "very high"
      )
    )
  )

# ------------------------------------------------------------
# 11. Weighted quantile function
# Reconstructs R's type = 7 quantiles from frequency counts
# ------------------------------------------------------------

weighted_quantile <- function(score, count, probability) {

  valid <- !is.na(score) & count > 0

  score <- score[valid]
  count <- count[valid]

  if (length(score) == 0) {
    return(NA_real_)
  }

  ordering <- order(score)

  score <- score[ordering]
  count <- count[ordering]

  total_n <- sum(count)

  if (total_n == 1) {
    return(score[1])
  }

  h <- (total_n - 1) * probability + 1

  lower_position <- floor(h)
  upper_position <- ceiling(h)

  cumulative <- cumsum(count)

  lower_index <- which(
    cumulative >= lower_position
  )[1]

  upper_index <- which(
    cumulative >= upper_position
  )[1]

  lower_value <- score[lower_index]
  upper_value <- score[upper_index]

  lower_value +
    (h - lower_position) *
    (upper_value - lower_value)
}

# ------------------------------------------------------------
# 12. Summary statistics from aggregated counts
# ------------------------------------------------------------

summarise_cci_counts <- function(data, grouping_vars) {

  data %>%
    group_by(
      across(all_of(grouping_vars))
    ) %>%
    group_modify(~ {

      total_n <- sum(.x$n)

      valid_data <- .x %>%
        filter(
          !is.na(charlson_score),
          n > 0
        )

      scored_n <- sum(valid_data$n)

      if (scored_n == 0) {

        return(
          tibble(
            n = total_n,
            n_scored = 0,
            mean_cci = NA_real_,
            sd_cci = NA_real_,
            median_cci = NA_real_,
            q1 = NA_real_,
            q3 = NA_real_
          )
        )
      }

      weighted_mean <- sum(
        valid_data$charlson_score *
          valid_data$n
      ) / scored_n

      weighted_variance <- if (scored_n > 1) {
        sum(
          valid_data$n *
            (valid_data$charlson_score - weighted_mean)^2
        ) / (scored_n - 1)
      } else {
        NA_real_
      }

      tibble(
        n = total_n,
        n_scored = scored_n,
        mean_cci = weighted_mean,
        sd_cci = sqrt(weighted_variance),
        median_cci = weighted_quantile(
          valid_data$charlson_score,
          valid_data$n,
          0.50
        ),
        q1 = weighted_quantile(
          valid_data$charlson_score,
          valid_data$n,
          0.25
        ),
        q3 = weighted_quantile(
          valid_data$charlson_score,
          valid_data$n,
          0.75
        )
      )

    }) %>%
    ungroup()
}

# ------------------------------------------------------------
# 13. CCI comparison by year and setting
# ------------------------------------------------------------

# Pool the seven condition-specific records, as in the
# original long-format comparison.

comparison_counts <- cci_counts %>%
  group_by(
    year,
    setting,
    charlson_score
  ) %>%
  summarise(
    n = sum(n),
    .groups = "drop"
  )

cci_comparison <- summarise_cci_counts(
  comparison_counts,
  c("year", "setting")
)

# Add the number of distinct patients per year.
# This assumes one input row per patient.

cci_comparison <- cci_comparison %>%
  left_join(
    patient_counts,
    by = "year"
  )

# ------------------------------------------------------------
# 14. CCI by year, condition and setting
# ------------------------------------------------------------

cci_by_condition <- summarise_cci_counts(
  cci_counts,
  c("year", "condition", "setting")
)

# ------------------------------------------------------------
# 15. CCI score distribution
# ------------------------------------------------------------

cci_distribution <- cci_counts %>%
  group_by(
    year,
    condition,
    setting
  ) %>%
  mutate(
    total_n = sum(n),
    percent = ifelse(
      total_n > 0,
      100 * n / total_n,
      NA_real_
    )
  ) %>%
  ungroup()

# ------------------------------------------------------------
# 16. Save CSV outputs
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
# 17. Plot 1: Mean CCI by year and prescribing setting
# ------------------------------------------------------------
p_comparison <- ggplot(cci_comparison,aes(x = year,y = mean_cci,colour = setting,group = setting)) +
  geom_line(linewidth = 1) +
  geom_point(size = 4) +
  geom_errorbar(aes(ymin = mean_cci - sd_cci,ymax = mean_cci + sd_cci),width = 0.15) +
  labs(
    title = "Mean Charlson comorbidity Index by year",
    x = "Year",
    y = "Mean Charlson score",
    colour = "Setting"
  ) +
  theme_minimal()

ggsave(
  filename = file.path(
    output_dir,
    "cci_comparison.png"
  ),
  plot = p_comparison,
  width = 12,
  height = 7,
  dpi = 300
)


# ------------------------------------------------------------
# 17. NEW PLOT: CCI boxplot with mean by year and setting
# ------------------------------------------------------------
# The input is already aggregated into score frequencies. Therefore,
# calculate the boxplot statistics directly from the frequency table.
# This avoids uncount() and does not recreate patient-level rows.
# Whiskers use the standard Tukey rule: the most extreme observed scores
# within 1.5 * IQR of Q1 and Q3. The mean is overlaid as a white diamond.

# Calculate Tukey whisker endpoints from the aggregated score counts.
cci_boxplot_whiskers <- comparison_counts %>%
  filter(
    !is.na(charlson_score),
    n > 0
  ) %>%
  group_by(year, setting) %>%
  group_modify(~ {
    q1 <- weighted_quantile(
      .x$charlson_score,
      .x$n,
      0.25
    )
    q3 <- weighted_quantile(
      .x$charlson_score,
      .x$n,
      0.75
    )
    iqr <- q3 - q1

    lower_fence <- q1 - 1.5 * iqr
    upper_fence <- q3 + 1.5 * iqr

    tibble(
      lower_whisker = min(
        .x$charlson_score[.x$charlson_score >= lower_fence],
        na.rm = TRUE
      ),
      upper_whisker = max(
        .x$charlson_score[.x$charlson_score <= upper_fence],
        na.rm = TRUE
      )
    )
  }) %>%
  ungroup()

cci_boxplot_data <- cci_comparison %>%
  left_join(
    cci_boxplot_whiskers,
    by = c("year", "setting")
  ) %>%
  filter(
    !is.na(q1),
    !is.na(q3),
    !is.na(mean_cci)
  ) %>%
  mutate(
    year_factor = factor(year)
  )

p_comparison <- ggplot(
  cci_boxplot_data,
  aes(
    x = year_factor,
    fill = setting,
    group = interaction(year_factor, setting)
  )
) +
  geom_boxplot(
    aes(
      ymin = lower_whisker,
      lower = q1,
      middle = median_cci,
      upper = q3,
      ymax = upper_whisker
    ),
    stat = "identity",
    position = position_dodge(width = 0.75),
    width = 0.6,
    alpha = 0.45,
    colour = "grey25"
  ) +
  geom_point(
    aes(
      y = mean_cci,
      colour = setting,
      group = setting
    ),
    position = position_dodge(width = 0.75),
    shape = 23,
    fill = "white",
    size = 3.5,
    stroke = 1
  ) +
  labs(
    title = "Charlson comorbidity score distribution and mean by year",
    subtitle = "Boxes show the interquartile range; centre line shows the median; diamonds show the mean",
    x = "Year",
    y = "Charlson comorbidity score",
    fill = "Setting",
    colour = "Setting"
  ) +
  theme_minimal() +
  theme(
    legend.position = "bottom",
    plot.title = element_text(face = "bold")
  )

ggsave(
  filename = file.path(
    output_dir,
    "cci_comparison_boxplot_mean.png"
  ),
  plot = p_comparison,
  width = 12,
  height = 7,
  dpi = 300
)


# ------------------------------------------------------------
# 18. Plot 2: Mean CCI by condition, year and setting
# ------------------------------------------------------------

p_condition <- ggplot(
  cci_by_condition,
  aes(
    x = year,
    y = mean_cci,
    colour = setting,
    group = setting
  )
) +
  geom_line(linewidth = 0.9) +
  geom_point(size = 4) +
  geom_errorbar(
    aes(
      ymin = mean_cci - sd_cci,
      ymax = mean_cci + sd_cci
    ),
    width = 0.15
  ) +
  facet_wrap(
    ~ condition,
    scales = "free_y"
  ) +
  labs(
    title = "Charlson comorbidity Index by condition and setting",
    x = "Year",
    y = "Mean Charlson score",
    colour = "Setting"
  ) +
  theme_minimal()

ggsave(
  filename = file.path(
    output_dir,
    "CCI_by_condition_setting.png"
  ),
  plot = p_condition,
  width = 15,
  height = 10,
  dpi = 300
)

# ------------------------------------------------------------
# 19. Plot 3: Distribution of CCI categories
# ------------------------------------------------------------

distribution_plot_data <- cci_distribution %>%
  filter(
    !is.na(charlsonGrp),
    !is.na(percent)
  )

if (nrow(distribution_plot_data) > 0) {
  
  p_distribution <- ggplot(distribution_plot_data,aes(x = factor(year),y = percent,fill = charlsonGrp)) + #x = factor(year)
    #geom_col(position = "stack") + 
    geom_col(position = position_dodge(width = 0.9))+
    #geom_text(aes(label = paste0(round(percent, 1), "%")), position = position_dodge(width = 0.9),vjust = -0.5,size = 3.5) +
    facet_grid(condition ~ setting) +
    scale_y_continuous(labels = function(x) paste0(x, "%"),expand = expansion(mult = c(0, 0.15))) +
    #scale_y_continuous(labels = label_percent(scale = 1)) +
    labs(
      title = "Distribution of Charlson comorbidity categories",
      x = "Year",
      y = "Percentage of patients",
      fill = "CCI category"
    ) +
    theme_minimal() +
    theme(axis.text.x = element_text(angle = 45, hjust = 1))

  ggsave(
    filename = file.path(
      output_dir,
      "CCI_distribution_stacked.png"
    ),
    plot = p_distribution,
    width = 15,
    height = 12,
    dpi = 300
  )

} else {

  message(
    "CCI distribution plot skipped: no non-missing CCI categories."
  )

}

# ------------------------------------------------------------
# 20. Final checks
# ------------------------------------------------------------

message("CCI analysis completed.")

message(
  "Number of rows in CCI comparison: ",
  nrow(cci_comparison)
)

message(
  "Number of rows in CCI by condition: ",
  nrow(cci_by_condition)
)

message(
  "Number of rows in CCI distribution: ",
  nrow(cci_distribution)
)

message(
  "Outputs saved in: ",
  output_dir
)
