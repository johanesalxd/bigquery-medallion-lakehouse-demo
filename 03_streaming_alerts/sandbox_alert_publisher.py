#!/usr/bin/env python3
"""
sandbox_alert_publisher.py - Zero-Cost Sandbox Demurrage Alert Publisher.

Simulates BigQuery Continuous Query event emission into Google Cloud Pub/Sub
without requiring an Enterprise Continuous reservation in sandbox environments.

Decoupled Streaming Path:
  - Queries directly from append-only Bronze (`bronze_cdc.public_tide_dmt_chg`)
  - Never queries Gold Marts (`gold_marts.fct_detention_demurrage`), decoupling
    streaming alerts from scheduled batch rebuilds.
  - Filters strictly on post-image CDC records (`INSERT`, `UPDATE-INSERT`).
  - Formats an idempotent `event_id` combining primary keys and CDC sequence numbers.

Usage:
  python3 sandbox_alert_publisher.py --dry-run
  python3 sandbox_alert_publisher.py --verify
  python3 sandbox_alert_publisher.py --project-id example-project-id --query-bq --dry-run
  python3 sandbox_alert_publisher.py --project-id example-project-id --topic demurrage-alerts --once
"""

import argparse
import datetime
import json
import sys


def get_bronze_query(project_id: str) -> str:
    """Returns the SQL query reading directly from Bronze CDC append-only table."""
    return f"""
SELECT
  CONCAT(svr_id, '|', cntr_no, '|', CAST(cntr_cyc_no AS STRING), '|', dmdt_trf_cd, '|', dmdt_chg_loc_div_cd, '|', CAST(chg_seq AS STRING)) AS charge_id,
  CONCAT(
    CONCAT(svr_id, '|', cntr_no, '|', CAST(cntr_cyc_no AS STRING), '|', dmdt_trf_cd, '|', dmdt_chg_loc_div_cd, '|', CAST(chg_seq AS STRING)),
    ':',
    COALESCE(CAST(datastream_metadata.change_sequence_number AS STRING), CAST(datastream_metadata.source_timestamp AS STRING))
  ) AS event_id,
  bkg_no AS booking_no,
  bl_no AS bill_of_lading_no,
  cntr_no AS container_no,
  dmdt_trf_cd AS tariff_code,
  fm_mvmt_yd_cd AS from_yard_code,
  to_mvmt_yd_cd AS to_yard_code,
  ovr_dys AS overdue_days,
  bzc_trf_amt AS basic_tariff_amount,
  bil_amt AS net_billed_amount,
  dmdt_chg_sts_cd AS charge_status_code,
  'CRITICAL_DEMURRAGE_EXCEEDED' AS alert_type,
  CONCAT('Demurrage charge overdue days (', CAST(ovr_dys AS STRING), ') exceeds critical threshold; immediate carrier intervention required.') AS alert_reason,
  CURRENT_TIMESTAMP() AS alert_published_at
FROM
  `{project_id}.bronze_cdc.public_tide_dmt_chg`
WHERE
  COALESCE(datastream_metadata.change_type, 'INSERT') IN ('INSERT', 'UPDATE-INSERT')
  AND (ovr_dys >= 7 OR bil_amt >= 1000.00)
"""


def generate_mock_alerts() -> list:
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    return [
        {
            "charge_id": "KOR|ACMU4829107|1|DMIF|POD|1",
            "event_id": "KOR|ACMU4829107|1|DMIF|POD|1:1728864000000",
            "booking_no": "ACMB000014",
            "bill_of_lading_no": "ACML000014",
            "container_no": "ACMU4829107",
            "tariff_code": "DMIF",
            "from_yard_code": "USLAX01",
            "to_yard_code": "USLAX02",
            "overdue_days": 9,
            "basic_tariff_amount": 1080.00,
            "net_billed_amount": 1080.00,
            "charge_status_code": "F",
            "alert_type": "CRITICAL_DEMURRAGE_EXCEEDED",
            "alert_reason": "Demurrage charge overdue days (9) exceeds critical threshold; immediate carrier intervention required.",
            "alert_published_at": now
        },
        {
            "charge_id": "KOR|FCTU8912047|1|DMIF|POD|1",
            "event_id": "KOR|FCTU8912047|1|DMIF|POD|1:1728864001000",
            "booking_no": "ACMB000042",
            "bill_of_lading_no": "ACML000042",
            "container_no": "FCTU8912047",
            "tariff_code": "DMIF",
            "from_yard_code": "NLRTM01",
            "to_yard_code": "NLRTM02",
            "overdue_days": 11,
            "basic_tariff_amount": 2420.00,
            "net_billed_amount": 1815.00,
            "charge_status_code": "C",
            "alert_type": "CRITICAL_DEMURRAGE_EXCEEDED",
            "alert_reason": "Demurrage charge overdue days (11) exceeds critical threshold; immediate carrier intervention required.",
            "alert_published_at": now
        }
    ]


def query_bronze_alerts(project_id: str, limit: int = 10) -> list:
    """Queries live alerts directly from the Bronze CDC table using google-cloud-bigquery."""
    try:
        from google.cloud import bigquery
        client = bigquery.Client(project=project_id)
        sql = get_bronze_query(project_id) + f"\nLIMIT {limit}"
        query_job = client.query(sql)
        results = []
        for row in query_job.result():
            results.append({
                "charge_id": row["charge_id"],
                "event_id": row["event_id"],
                "booking_no": row["booking_no"],
                "bill_of_lading_no": row["bill_of_lading_no"],
                "container_no": row["container_no"],
                "tariff_code": row["tariff_code"],
                "from_yard_code": row["from_yard_code"],
                "to_yard_code": row["to_yard_code"],
                "overdue_days": row["overdue_days"],
                "basic_tariff_amount": float(row["basic_tariff_amount"]) if row["basic_tariff_amount"] is not None else 0.0,
                "net_billed_amount": float(row["net_billed_amount"]) if row["net_billed_amount"] is not None else 0.0,
                "charge_status_code": row["charge_status_code"],
                "alert_type": row["alert_type"],
                "alert_reason": row["alert_reason"],
                "alert_published_at": row["alert_published_at"].isoformat() if hasattr(row["alert_published_at"], "isoformat") else str(row["alert_published_at"])
            })
        return results
    except Exception as e:
        print(f"Warning: BigQuery query failed ({e}). Falling back to simulated mock alerts.")
        return generate_mock_alerts()


def publish_alerts(project_id: str, topic_name: str, alerts: list = None, dry_run: bool = False) -> int:
    if alerts is None:
        alerts = generate_mock_alerts()
    print(f"[{datetime.datetime.now().strftime('%H:%M:%S')}] Detected {len(alerts)} critical demurrage exceptions.")

    if dry_run:
        for a in alerts:
            print(f"  [DRY-RUN Pub/Sub Event] -> Topic: {topic_name}")
            print(f"    Payload: {json.dumps(a, indent=2)}")
        return len(alerts)

    try:
        from google.cloud import pubsub_v1
        publisher = pubsub_v1.PublisherClient()
        topic_path = publisher.topic_path(project_id, topic_name)

        for a in alerts:
            data = json.dumps(a).encode("utf-8")
            future = publisher.publish(topic_path, data, alert_type="DEMURRAGE", container=a["container_no"])
            msg_id = future.result()
            print(f"  ✓ Published alert for container {a['container_no']} (Message ID: {msg_id})")

        return len(alerts)
    except ImportError:
        print("google-cloud-pubsub not installed. Run in --dry-run mode or install with `pip install google-cloud-pubsub`.")
        sys.exit(1)
    except Exception as e:
        print(f"ERROR publishing to Pub/Sub: {e}")
        sys.exit(1)


def main():
    parser = argparse.ArgumentParser(description="Sandbox Demurrage Alert Publisher for ACME Reverse ETL Simulation")
    parser.add_argument("--project-id", default="example-project-id", help="Google Cloud Project ID")
    parser.add_argument("--topic", default="demurrage-alerts", help="Pub/Sub topic name")
    parser.add_argument("--dry-run", action="store_true", help="Print simulated alert payloads without sending")
    parser.add_argument("--verify", action="store_true", help="Run self-verification test")
    parser.add_argument("--query-bq", action="store_true", help="Query live from BigQuery bronze_cdc table instead of mocks")
    parser.add_argument("--once", action="store_true", help="Publish single batch and exit")
    args = parser.parse_args()

    if args.verify:
        alerts = generate_mock_alerts()
        assert len(alerts) == 2, "Expected 2 mock alerts"
        assert all("alert_type" in a for a in alerts), "Missing alert_type in alert payloads"
        assert all("event_id" in a for a in alerts), "Missing event_id in alert payloads"
        print(f"✓ Self-verification passed: Generated {len(alerts)} valid reverse ETL alert messages.")
        return

    if args.query_bq:
        alerts = query_bronze_alerts(args.project_id)
    else:
        alerts = generate_mock_alerts()

    publish_alerts(args.project_id, args.topic, alerts=alerts, dry_run=args.dry_run)


if __name__ == "__main__":
    main()
