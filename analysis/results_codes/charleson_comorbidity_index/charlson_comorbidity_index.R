#OpenSAFELY output directory
output_dir <- "output/charlson_comorbity_index"

if (!dir.exists(output_dir)) {
  dir.create(output_dir, recursive = TRUE)
}

library(readr)
library(dplyr)
library(tidyr)
library(ggplot2)
library(lubridate)
library(scales)

#df<- read_csv("output","dataset_patients_2022-02-01 (4).csv")
#df<- read_csv(here("output", "dataset_patients_combined.csv.gz"))
#df<- read_csv("dataset_patients_2022-02-01.csv")
df <- read_csv(
  "output/dataset_patients_2022-02-01.csv.gz",
  show_col_types = FALSE
)

#names(df)
#str(df)

## create charlson index
df$cancer_comor<- ifelse(df$cancer_comor == 1L, 2L, 0L)
df$cardiovascular_comor <- ifelse(df$cvd_comor == 1L, 1L, 0L)
df$chronic_obstructive_pulmonary_comor <- ifelse(df$copd_comor == 1L, 1L, 0)
df$heart_failure_comor <- ifelse(df$heart_failure_comor == 1L, 1L, 0L)
df$connective_tissue_comor <- ifelse(df$connective_tissue_comor == 1L, 1L, 0L)
df$dementia_comor <- ifelse(df$dementia_comor == 1L, 1L, 0L)
df$diabetes_comor <- ifelse(df$diabetes_comor == 1L, 1L, 0L)
df$diabetes_complications_comor <- ifelse(df$diabetes_complications_comor == 1L, 2L, 0L)
df$hemiplegia_comor <- ifelse(df$hemiplegia_comor == 1L, 2L, 0L)
df$hiv_comor <- ifelse(df$hiv_comor == 1L, 6L, 0L)
df$metastatic_cancer_comor <- ifelse(df$metastatic_cancer_comor == 1L, 6L, 0L)
df$mild_liver_comor <- ifelse(df$mild_liver_comor == 1L, 1L, 0L)
df$mod_severe_liver_comor <- ifelse(df$moderate_severe_liver_comor == 1L, 3L, 0L)
df$mod_severe_renal_comor <- ifelse(df$moderate_severe_renal_comor == 1L, 2L, 0L)
df$mi_comor <- ifelse(df$mi_comor == 1L, 1L, 0L)
df$peptic_ulcer_comor <- ifelse(df$peptic_ulcer_comor == 1L, 1L, 0L)
df$peripheral_vascular_comor <- ifelse(df$peripheral_vascular_comor == 1L, 1L, 0L)
## total charlson for each patient 
charlson=c("cancer_comor","cardiovascular_comor","chronic_obstructive_pulmonary_comor",
  "heart_failure_comor","connective_tissue_comor", "dementia_comor",
  "diabetes_comor","diabetes_complications_comor","hemiplegia_comor",
  "hiv_comor","metastatic_cancer_comor" ,"mild_liver_comor",
  "mod_severe_liver_comor", "mod_severe_renal_comor", "mi_comor",
  "peptic_ulcer_comor" , "peripheral_vascular_comor" )

df$charlson_score=rowSums(df[charlson])
table(df$charlson_score)
## Charlson - as a categorical group variable
df <- df %>%
  mutate(charlsonGrp = case_when(charlson_score >0 & charlson_score <=2 ~ 2,
    charlson_score >2 & charlson_score <=4 ~ 3,
    charlson_score >4 & charlson_score <=6 ~ 4,
    charlson_score >=7 ~ 5,
    charlson_score == 0 ~ 1))

df$charlsonGrp <- as.factor(df$charlsonGrp)
table(df$charlsonGrp)
#df$charlsonGrp <- factor(df$charlsonGrp,labels = c("zero", "low", "medium", "high", "very high"))

table(df$charlsonGrp, useNA = "ifany")
summary(df$charlsonGrp)
table(df$charlson_score> 0)
library(ggplot2)
library(tidyverse)
library(lubridate)
library(scales)
df<-df%>%
  mutate(year = year(index_date))
table(df$year)
names(df)
df_long <- df%>%
  select(
    patient_id,
    year,sex,
    age,imd,
    ethnicity,                                                           
    practice,                                                            
    stp,region, 
    age_band,
    charlson_score,
    charlsonGrp,
    starts_with("numerator_pf_medication_"),
    starts_with("numerator_gp_medication_")
  ) %>%
  pivot_longer(
    cols = matches("^numerator_(pf|gp)_medication_"),
    names_to = c("setting", "condition"),
    names_pattern = "^numerator_(pf|gp)_medication_(.+)$",
    values_to = "medication_count"
  ) %>%
  #filter(!is.na(charlson_score),!is.na(medication_count), medication_count > 0)%>%
  mutate(
    setting = recode(
      setting,
      pf = "PF",
      gp = "GP"
    )
  )

table(df_long$condition)
#
conditions_to_keep <- c(
  "impetigo",
  "insectbite",
  "otitismedia",
  "shingles",
  "sinusitis",
  "sorethroat",
  "uti"
)
#
df_long <- df_long %>%
  filter(condition %in% conditions_to_keep) %>%
  droplevels()

cci_comparison <- df_long %>%
  group_by(year,setting) %>%
  summarise(
    n = n_distinct(patient_id),
    mean_cci = mean(charlson_score, na.rm = TRUE),
    sd_cci = sd(charlson_score, na.rm = TRUE),
    median_cci = median(charlson_score, na.rm = TRUE),
    Q1 = quantile(charlson_score, 0.25, na.rm = TRUE),
    Q3 = quantile(charlson_score, 0.75, na.rm = TRUE),
    .groups = "drop"
  )
cci_comparison
#Save_summary_table
write.csv(cci_comparison,file.path(output_dir, "cci_comparison.csv"),row.names = FALSE)
library(ggplot2)
library(dplyr)
p_cci <- ggplot( cci_comparison,aes(x = year, y = mean_cci,colour = setting,group = setting)) +
  geom_line(linewidth = 1) +
  geom_point(size = 3) +
  geom_errorbar(aes(ymin = mean_cci - sd_cci,ymax = mean_cci + sd_cci),width = 0.15,linewidth = 0.7) +
  labs(
    title = "Charlson Comorbidity Index over time",
    subtitle = "Mean CCI with standard deviation",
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
#Displayplot
print(p_cci)  
ggsave( filename = file.path(output_dir,"cci_comparison.png"), plot = p_cci,width = 10,height = 6,dpi = 300)
#
cci_by_condition <- df_long %>%
  group_by(year,condition, setting) %>%
  summarise(
    n = n_distinct(patient_id),
    median_cci = median(charlson_score, na.rm = TRUE),
    Q1 = quantile(charlson_score, 0.25, na.rm = TRUE),
    Q3 = quantile(charlson_score, 0.75, na.rm = TRUE),
    mean_cci = mean(charlson_score, na.rm = TRUE),
    .groups = "drop"
  )
#
cci_by_condition
write.csv(cci_by_condition,file.path(output_dir,"cci_by_condition.csv"),row.names = FALSE)

p_cci_condition_plot<-ggplot(
  df_long,
  aes(x = setting, y = charlson_score, fill = setting)
) +
  geom_boxplot(
    width = 0.55,
    alpha = 0.75,
    outlier.shape = NA
  ) +
  geom_jitter(
    width = 0.12,
    alpha = 0.3,
    size = 1.5
  ) +
  labs(
    title = "Comorbidity severity among patients receiving medication",
    x = "Healthcare setting",
    y = "Charlson comorbidity index"
  ) +
  theme_minimal(base_size = 13) +
  theme(
    legend.position = "none",
    plot.title = element_text(face = "bold")
  )
#
ggsave( filename = file.path(output_dir,"cci_by_condition.png"),plot = p_cci_condition_plot,width = 14,height = 9,dpi = 300)
p_cci_box <-ggplot(df_long,aes(x = setting, y = charlson_score, fill = setting)) +
geom_boxplot(width = 0.6,
    alpha = 0.75,
    outlier.shape = NA
  ) +
  facet_wrap(~condition , scales = "free_y", ncol = 4) +
  labs(
    title = "Charlson comorbidity index by condition and Setting",
    x = "Healthcare setting",
    y = "Charlson Comorbidity Index"
  ) +
  theme_minimal(base_size = 12) +
  theme(
    legend.position = "none",
    strip.text = element_text(face = "bold"),
    plot.title = element_text(face = "bold")
  )
#
ggsave( filename = file.path(output_dir,"CCI_by_condition_setting.png"),plot = p_cci_box,width = 15, height = 10, dpi = 300)
#
cci_distribution <- df_long%>%
  distinct(patient_id, condition, setting, charlson_score) %>%
  count(condition, setting, charlson_score) %>%
  group_by(condition, setting) %>%
  mutate(
    percentage = n / sum(n) * 100
  ) %>%
  ungroup()
#
write.csv(cci_distribution,file.path(output_dir,"cci_distribution.csv"), row.names = FALSE)
p_cci_distribution<-ggplot(cci_distribution,aes(x = setting, y = percentage, fill = factor(charlson_score))) +
  geom_col(position = "stack", width = 0.7) +
  facet_wrap(~condition, ncol = 3) +
  scale_y_continuous(labels = scales::label_percent(scale = 1),limits = c(0, 100), breaks = seq(0, 100, 20)) +
  scale_fill_brewer(palette = "YlOrRd",name = "Charlson score") +
  labs(
    title = "Distribution of comorbidity severity by condition and setting",
    x = "Healthcare setting",
    y = "Percentage of patients"
  ) +
  theme_minimal(base_size = 12) +
  theme(plot.title = element_text(face = "bold"),strip.text = element_text(face = "bold"))
#
ggsave( filename = file.path(output_dir,"CCI_distribution_stacked.png"),p_cci_distribution,width = 15,height = 10,dpi = 300)
#--------------------------------------------------------------------------------------------------------------
ggplot(df, aes(x = charlson_score)) +
  geom_bar() +
  labs(
    title = "Distribution of Charlson Comorbidity score",
    x = "Charlson Comorbidity score",
    y = "Number of patients"
  ) +
  theme_minimal()
