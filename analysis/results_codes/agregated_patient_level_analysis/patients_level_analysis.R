
# ============================================================
# PHARMACY FIRST: MONTHLY AND ANNUAL DATA AGGREGATION
# Individual datasets: 2022, 2023, 2024 and 2025
# ============================================================

# 1. Load packages
library(readr)
library(dplyr)
library(lubridate)
library(purrr)


# 2. Define folders
#input_folder <- "C:/Users/arnau/Downloads"
input_folder <- "output"

output_folder <- file.path(
  input_folder,
  "aggregated_results"
)

dir.create(
  output_folder,
  showWarnings = FALSE,
  recursive = TRUE
)


# 3. Identify individual monthly datasets
# Exclude combined datasets and 2026 files

files <- list.files(
  input_folder,
  pattern = "^dataset_patients_(2022|2023|2024|2025)-[0-9]{2}-[0-9]{2}.*\\.csv(\\.gz)?$",
  full.names = TRUE,
  recursive = TRUE,
  ignore.case = TRUE
)

cat("Number of individual datasets detected:", length(files), "\n")

print(basename(files))

if (length(files) == 0) {
  stop("No individual monthly datasets found.")
}


# 4. Define conditions

conditions <- c(
  "uti",
  "sinusitis",
  "insectbite",
  "otitismedia",
  "sorethroat",
  "shingles",
  "impetigo",
  "all_conditions"
)


# 5. Define demographic variables

required_variables <- c(
  "sex",
  "age_band",
  "imd",
  "region",
  "has_consultation",
  "has_medication",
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
# 6.Function to process one monthly dataset
process_file <- function(file) {
  
  cat("\nProcessing:", basename(file), "\n")
  
  # Read demographic variables and index_date
  data <- read_csv(
    file,
    show_col_types = FALSE,
    col_select = any_of(c(
      "index_date",
      required_variables
    ))
  )
  
  # Identify relevant outcome variables
  all_names <- names(
    read_csv(
      file,
      n_max = 0,
      show_col_types = FALSE
    )
  )
  
  outcome_variables <- grep(
    paste0(
      "^(numerator_pf_consultation|numerator_gp_consultation|",
      "numerator_pf_medication|numerator_gp_medication)_(",
      paste(conditions, collapse = "|"),
      ")$"
    ),
    all_names,
    value = TRUE
  )
  
  if (!"index_date" %in% names(data)) {
    stop("index_date missing in: ", basename(file))
  }
  
  # Read outcome variables
  outcome_data <- read_csv(
    file,
    show_col_types = FALSE,
    col_select = all_of(outcome_variables)
  )
  
  # Combine selected columns
  data <- bind_cols(data, outcome_data)
  
  # Convert dates robustly
  date_raw <- as.character(data$index_date)
  
  parsed_date <- suppressWarnings(
    as.Date(parse_date_time(
      date_raw,
      orders = c(
        "ymd",
        "ymd HMS",
        "ymd HM",
        "dmy",
        "dmy HMS",
        "dmy HM",
        "mdy",
        "mdy HMS",
        "mdy HM"
      ),
      quiet = TRUE
    ))
  )
  
  # Check invalid dates
  if (any(is.na(parsed_date))) {
    bad_dates <- unique(date_raw[is.na(parsed_date)])
    
    stop(
      "Unparsed index_date in ",
      basename(file),
      ": ",
      paste(head(bad_dates, 5), collapse = ", ")
    )
  }
  
  data$index_date <- parsed_date
  
  # Rename and create year/month
  data <- data %>%
    rename_with(~ sub("^numerator_", "", .x)) %>%
    rename_with(~ sub("_consultation_", "_cons_", .x)) %>%
    rename_with(~ sub("_medication_", "_med_", .x)) %>%
    mutate(
      year = year(index_date),
      month = month(index_date)
    )
  
  # Aggregate monthly data by demographics
  monthly <- data %>%
    group_by(
      year,
      month,
      sex,
      age_band,
      imd,
      region
    ) %>%
    summarise(
      across(
        where(is.numeric),
        ~ sum(.x, na.rm = TRUE)
      ),
      .groups = "drop"
    )
  
  return(monthly)
}


# 7. Process files sequentially
# Each original patient-level dataset is processed individually

monthly_results <- map(files, process_file)


# 8. Combine monthly aggregated datasets

monthly_data <- bind_rows(monthly_results) %>%
  arrange(
    year,
    month,
    sex,
    age_band,
    imd,
    region
  )


# 9. Check monthly coverage

monthly_coverage <- monthly_data %>%
  distinct(year, month) %>%
  arrange(year, month)

cat("\nMonthly coverage:\n")
print(monthly_coverage)

cat("\nNumber of distinct months:", nrow(monthly_coverage), "\n")


# 10. Export monthly dataset

write_csv(
  monthly_data,
  file.path(
    output_folder,
    "monthly_aggregated_data.csv"
  )
)


# 11. Aggregate monthly results by year

annual_data <- monthly_data %>%
  group_by(
    year,
    sex,
    age_band,
    imd,
    region
  ) %>%
  summarise(
    across(
      where(is.numeric) & !any_of("month"),
      ~ sum(.x, na.rm = TRUE)
    ),
    .groups = "drop"
  ) %>%
  arrange(year, sex, age_band, imd, region)


# 12. Export annual dataset

write_csv(
  annual_data,
  file.path(
    output_folder,
    "annual_aggregated_data.csv"
  )
)


# 13. Final quality checks

cat("\n========================================\n")
cat("AGGREGATION COMPLETED\n")
cat("========================================\n")

cat("Files processed:", length(files), "\n")

cat("Monthly observations:", nrow(monthly_data), "\n")

cat("Annual observations:", nrow(annual_data), "\n")

cat("\nYears included:\n")
print(sort(unique(monthly_data$year)))

cat("\nMonthly observations per year:\n")
print(
  monthly_data %>%
    distinct(year, month) %>%
    count(year, name = "number_of_months")
)

cat("\nOutput folder:\n")
print(output_folder)

cat("\nGenerated files:\n")
print(list.files(output_folder))






# ============================================================
# PUBLICATION-READY TABLE 1 USING GT
# GP consultations vs Pharmacy First consultations
# ============================================================

library(dplyr)
library(tidyr)
library(gt)
library(purrr)
library(readr)
library(scales)

# Output folder
output_folder <- "C:/Users/arnau/Downloads/aggregated_results"

dir.create(output_folder, showWarnings = FALSE, recursive = TRUE)

# Demographic variables
demographic_vars <- c(
  "sex",
  "age_band",
  "imd",
  "region"
)

# Labels for table rows
demographic_labels <- c(
  sex = "Sex",
  age_band = "Age group",
  imd = "IMD quintile",
  region = "Region"
)

# Labels for infection columns
condition_labels <- c(
  uti = "UTI",
  sinusitis = "Acute rhinosinusitis",
  insectbite = "Insect bites",
  otitismedia = "Acute otitis media",
  sorethroat = "Acute sore throat",
  shingles = "Shingles",
  impetigo = "Impetigo",
  all_conditions = "All conditions"
)


# ============================================================
# FUNCTION TO GENERATE TABLE 1
# ============================================================

make_table1 <- function(data, setting, table_title, file_name) {

  # Identify consultation variables
  outcome_cols <- grep(
    paste0("^", setting, "_cons_"),
    names(data),
    value = TRUE
  )

  if (length(outcome_cols) == 0) {
    stop("No consultation variables found for: ", setting)
  }

  # Convert data into long format
  long_data <- data %>%
    select(
      all_of(demographic_vars),
      all_of(outcome_cols)
    ) %>%
    pivot_longer(
      cols = all_of(outcome_cols),
      names_to = "outcome",
      values_to = "n"
    ) %>%
    mutate(
      condition = sub(
        paste0("^", setting, "_cons_"),
        "",
        outcome
      ),
      n = as.numeric(n)
    )

  # ----------------------------------------------------------
  # A. Total number of consultations
  # ----------------------------------------------------------

  total_row <- long_data %>%
    group_by(condition) %>%
    summarise(
      n = sum(n, na.rm = TRUE),
      .groups = "drop"
    ) %>%
    mutate(
      characteristic = "Number of consultations",
      category = "",
      display = comma(n),
      dimension_order = 0
    )

  # ----------------------------------------------------------
  # B. Patient characteristics: n (%)
  # ----------------------------------------------------------

  demographic_rows <- map2_dfr(
    demographic_vars,
    seq_along(demographic_vars),

    function(variable, i) {

      long_data %>%
        mutate(
          category = as.character(.data[[variable]]),
          category = if_else(
            is.na(category) | category == "",
            "Missing",
            category
          )
        ) %>%
        group_by(condition, category) %>%
        summarise(
          n = sum(n, na.rm = TRUE),
          .groups = "drop"
        ) %>%
        group_by(condition) %>%
        mutate(
          percentage = if_else(
            sum(n, na.rm = TRUE) > 0,
            100 * n / sum(n, na.rm = TRUE),
            0
          )
        ) %>%
        ungroup() %>%
        mutate(
          characteristic = demographic_labels[[variable]],
          display = paste0(
            comma(n),
            " (",
            sprintf("%.1f", percentage),
            "%)"
          ),
          dimension_order = i
        )
    }
  )

  # ----------------------------------------------------------
  # C. Combine rows
  # ----------------------------------------------------------

  table_data <- bind_rows(
    total_row,
    demographic_rows
  ) %>%
    mutate(
      row_label = if_else(
        dimension_order == 0,
        characteristic,
        paste0("   ", category)
      )
    ) %>%
    arrange(dimension_order, category)

  # ----------------------------------------------------------
  # D. Convert to publication table format
  # ----------------------------------------------------------

  wide_table <- table_data %>%
    select(
      dimension_order,
      category,
      row_label,
      condition,
      display
    ) %>%
    pivot_wider(
      names_from = condition,
      values_from = display
    ) %>%
    arrange(dimension_order, category) %>%
    select(-dimension_order, -category)

  # Condition column labels
  conditions_present <- setdiff(
    names(wide_table),
    "row_label"
  )

  labels <- setNames(
    conditions_present,
    conditions_present
  )

  available_labels <- condition_labels[
    intersect(names(condition_labels), conditions_present)
  ]

  labels[names(available_labels)] <- available_labels

  # ----------------------------------------------------------
  # E. Generate GT table
  # ----------------------------------------------------------

  gt_table <- wide_table %>%
    gt(rowname_col = "row_label") %>%
    tab_header(
      title = md("**Table 1**"),
      subtitle = md(table_title)
    ) %>%
    cols_label(
      .list = as.list(labels)
    ) %>%
    tab_options(
      table.font.size = px(12),
      heading.title.font.size = px(16),
      heading.subtitle.font.size = px(12),
      column_labels.font.weight = "bold",
      table.border.top.style = "solid",
      table.border.bottom.style = "solid",
      data_row.padding = px(4),
      heading.align = "left"
    ) %>%
    opt_table_lines(extent = "default")

  # ----------------------------------------------------------
  # F. Export table
  # ----------------------------------------------------------

  gtsave(
    gt_table,
    filename = file.path(
      output_folder,
      paste0(file_name, ".html")
    )
  )

  # Export underlying summary data
  write_csv(
    wide_table,
    file.path(
      output_folder,
      paste0(file_name, ".csv")
    )
  )

  return(
    list(
      table = gt_table,
      data = wide_table
    )
  )
}


# ============================================================
# 1. GP CONSULTATIONS
# ============================================================

gp_table1 <- make_table1(
  data = monthly_data,
  setting = "gp",
  table_title = paste(
    "Patient characteristics for GP consultations",
    "for new episodes of common infections"
  ),
  file_name = "Table1_GP_consultations"
)


# ============================================================
# 2. PHARMACY FIRST CONSULTATIONS
# ============================================================

pf_table1 <- make_table1(
  data = monthly_data,
  setting = "pf",
  table_title = paste(
    "Patient characteristics for Pharmacy First consultations",
    "for common infections"
  ),
  file_name = "Table1_Pharmacy_First_consultations"
)


# ============================================================
# 3. DISPLAY TABLES
# ============================================================

gp_table1$table

pf_table1$table


# ============================================================
# 4. CONFIRM OUTPUTS
# ============================================================

cat("\nTables successfully generated!\n")

print(
  list.files(
    output_folder,
    pattern = "Table1"
  )
)

