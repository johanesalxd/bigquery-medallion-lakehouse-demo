resource "google_pubsub_topic" "demurrage_alerts" {
  name = var.pubsub_topic_name
}

resource "google_pubsub_subscription" "demurrage_alerts_sub" {
  name  = "${var.pubsub_topic_name}-sub"
  topic = google_pubsub_topic.demurrage_alerts.name

  # Retain messages for 7 days
  message_retention_duration = "604800s"
  retain_acked_messages      = false
  ack_deadline_seconds       = 20

  expiration_policy {
    ttl = "2678400s" # 31 days
  }
}
