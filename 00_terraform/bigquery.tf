resource "google_bigquery_dataset" "bronze_cdc" {
  dataset_id                  = "bronze_cdc"
  friendly_name               = "Bronze CDC Raw Data"
  description                 = "Raw append-only Change Data Capture stream landed directly by Google Cloud Datastream."
  location                    = var.region
  delete_contents_on_destroy  = true
}

resource "google_bigquery_dataset" "silver_conformed" {
  dataset_id                  = "silver_conformed"
  friendly_name               = "Silver Conformed Models"
  description                 = "Deduplicated, conformed, and cleansed maritime entities transformed via Dataform."
  location                    = var.region
  delete_contents_on_destroy  = true
}

resource "google_bigquery_dataset" "gold_marts" {
  dataset_id                  = "gold_marts"
  friendly_name               = "Gold Star-Schema Data Marts"
  description                 = "Aggregated, pre-partitioned, and clustered star-schema marts (strictly RLS-free in storage for BI Engine acceleration)."
  location                    = var.region
  delete_contents_on_destroy  = true
}

resource "google_bigquery_dataset" "looker_sim" {
  dataset_id                  = "looker_sim"
  friendly_name               = "Looker Simulation & Semantic Layer"
  description                 = "Simulated Looker Explores and legitimate PDT aggregation views querying Gold Marts."
  location                    = var.region
  delete_contents_on_destroy  = true
}

resource "google_bigquery_dataset" "dataform_assertions" {
  dataset_id                  = "dataform_assertions"
  friendly_name               = "Dataform Assertions"
  description                 = "Dataset for Dataform pipeline assertion checks and data quality validation tables."
  location                    = var.region
  delete_contents_on_destroy  = true
}

