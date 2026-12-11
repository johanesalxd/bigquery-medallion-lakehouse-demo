resource "random_password" "postgres_password" {
  length  = 16
  special = false
}

resource "random_password" "datastream_password" {
  length  = 16
  special = false
}

resource "google_sql_database_instance" "booking_oltp" {
  name             = var.db_instance_name
  database_version = "POSTGRES_15"
  region           = var.region

  deletion_protection = false

  settings {
    tier = var.db_tier

    database_flags {
      name  = "cloudsql.logical_decoding"
      value = "on"
    }

    ip_configuration {
      ipv4_enabled = true

      authorized_networks {
        name  = "demo-client-access"
        value = var.authorized_network_cidr
      }
    }

    backup_configuration {
      enabled            = true
      binary_log_enabled = false
    }
  }
}

resource "google_sql_database" "booking_oltp" {
  name     = "booking_oltp"
  instance = google_sql_database_instance.booking_oltp.name
}

resource "google_sql_user" "postgres" {
  name     = "postgres"
  instance = google_sql_database_instance.booking_oltp.name
  password = random_password.postgres_password.result
}

resource "google_sql_user" "datastream_user" {
  name     = "datastream_user"
  instance = google_sql_database_instance.booking_oltp.name
  password = random_password.datastream_password.result
}
