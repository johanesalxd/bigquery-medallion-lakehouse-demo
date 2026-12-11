resource "google_datastream_connection_profile" "postgres_source" {
  display_name          = "Cloud SQL PostgreSQL TIDE Source"
  location              = var.region
  connection_profile_id = "tide-postgres-source"

  postgresql_profile {
    hostname = google_sql_database_instance.booking_oltp.public_ip_address
    port     = 5432
    username = google_sql_user.datastream_user.name
    password = random_password.datastream_password.result
    database = google_sql_database.booking_oltp.name
  }
}

resource "google_datastream_connection_profile" "bigquery_target" {
  display_name          = "BigQuery Bronze CDC Target"
  location              = var.region
  connection_profile_id = "bronze-bq-target"

  bigquery_profile {}
}

resource "google_datastream_stream" "tide_cdc_stream" {
  display_name = "TIDE OLTP to BigQuery Bronze CDC"
  location     = var.region
  stream_id    = var.datastream_stream_id

  # Start stream immediately upon provision
  desired_state = "RUNNING"

  backfill_all {}

  source_config {
    source_connection_profile = google_datastream_connection_profile.postgres_source.id

    postgresql_source_config {
      publication      = "datastream_publication"
      replication_slot = "datastream_slot"

      include_objects {
        postgresql_schemas {
          schema = "public"

          postgresql_tables {
            table = "tide_bkg_master"
          }
          postgresql_tables {
            table = "tide_ecm_bkg_master"
          }
          postgresql_tables {
            table = "tide_bkg_cntr"
          }
          postgresql_tables {
            table = "tide_dmt_pck"
          }
          postgresql_tables {
            table = "tide_dmt_chg"
          }
          postgresql_tables {
            table = "tide_dmt_mnu"
          }
          postgresql_tables {
            table = "tide_ar_his"
          }
          postgresql_tables {
            table = "tide_user_lm"
          }
          postgresql_tables {
            table = "master_countries"
          }
          postgresql_tables {
            table = "master_features"
          }
          postgresql_tables {
            table = "user_profiles"
          }
          postgresql_tables {
            table = "mob_user_actions"
          }
          postgresql_tables {
            table = "mob_app_downloads"
          }
          postgresql_tables {
            table = "dmc_period"
          }
        }
      }
    }
  }

  destination_config {
    destination_connection_profile = google_datastream_connection_profile.bigquery_target.id

    bigquery_destination_config {
      data_freshness = "0s"

      single_target_dataset {
        dataset_id = google_bigquery_dataset.bronze_cdc.id
      }

      # Mandatory Append-Only configuration preserving full transaction lifecycle
      append_only {}
    }
  }

  # Datastream depends on BigQuery dataset existing first
  depends_on = [
    google_bigquery_dataset.bronze_cdc
  ]
}
