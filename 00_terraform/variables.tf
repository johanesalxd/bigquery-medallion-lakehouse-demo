variable "project_id" {
  description = "The Google Cloud Project ID where resources will be provisioned."
  type        = string
  default     = "example-project-id"
}

variable "region" {
  description = "Google Cloud region for Cloud SQL, Datastream, and BigQuery resources."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Google Cloud zone for primary Cloud SQL instance."
  type        = string
  default     = "us-central1-a"
}

variable "db_instance_name" {
  description = "Cloud SQL PostgreSQL instance identifier."
  type        = string
  default     = "acme-tide-oltp"
}

variable "db_tier" {
  description = "Machine tier for Cloud SQL PostgreSQL instance."
  type        = string
  default     = "db-custom-2-7680"
}

variable "authorized_network_cidr" {
  description = "Authorized external CIDR block allowed to connect to Cloud SQL for seeding/demo."
  type        = string
  default     = "0.0.0.0/0"
}

variable "datastream_stream_id" {
  description = "Datastream stream resource identifier."
  type        = string
  default     = "acme-tide-cdc-stream"
}

variable "pubsub_topic_name" {
  description = "Pub/Sub topic for streaming demurrage alerts."
  type        = string
  default     = "demurrage-alerts"
}
