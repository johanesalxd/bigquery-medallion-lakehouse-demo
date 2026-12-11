output "cloudsql_instance_name" {
  description = "Cloud SQL instance identifier."
  value       = google_sql_database_instance.booking_oltp.name
}

output "cloudsql_public_ip" {
  description = "Public IP address of Cloud SQL instance."
  value       = google_sql_database_instance.booking_oltp.public_ip_address
}

output "cloudsql_connection_name" {
  description = "Connection name for Cloud SQL instance (project:region:instance)."
  value       = google_sql_database_instance.booking_oltp.connection_name
}

output "postgres_password" {
  description = "Admin password for postgres superuser."
  value       = random_password.postgres_password.result
  sensitive   = true
}

output "datastream_password" {
  description = "Replication password for datastream_user."
  value       = random_password.datastream_password.result
  sensitive   = true
}

output "datastream_stream_name" {
  description = "Resource name of the Datastream CDC stream."
  value       = google_datastream_stream.tide_cdc_stream.name
}

output "bigquery_bronze_dataset" {
  description = "BigQuery Bronze dataset ID."
  value       = google_bigquery_dataset.bronze_cdc.dataset_id
}

output "bigquery_silver_dataset" {
  description = "BigQuery Silver dataset ID."
  value       = google_bigquery_dataset.silver_conformed.dataset_id
}

output "bigquery_gold_dataset" {
  description = "BigQuery Gold dataset ID."
  value       = google_bigquery_dataset.gold_marts.dataset_id
}

output "pubsub_topic_id" {
  description = "Pub/Sub topic ID for demurrage alerts."
  value       = google_pubsub_topic.demurrage_alerts.id
}
