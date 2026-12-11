#!/usr/bin/env python3
"""
alert_subscriber.py - Downstream Operational Application Demurrage Alert Consumer.

Demonstrates how external operational systems (port dispatchers, carrier operations,
customer service portals) consume real-time reverse ETL events emitted by BigQuery.

Usage:
  python3 alert_subscriber.py --dry-run
  python3 alert_subscriber.py --verify
  python3 alert_subscriber.py --project-id example-project-id --subscription demurrage-alerts-sub --max-messages 5
"""

import argparse
import json
import sys


def process_alert_payload(data: dict):
    print("-----------------------------------------------------------------")
    print(f"🚨 [OPERATIONAL ALERT] Container: {data.get('container_no')} | Bkg: {data.get('booking_no')}")
    print(f"   Customer:        {data.get('customer_legal_name')} ({data.get('customer_id')})")
    print(f"   Port:            {data.get('port_of_discharge')} | Category: {data.get('container_category_desc')}")
    print(f"   Overdue Days:    {data.get('overdue_days')} days")
    print(f"   Demurrage Net:   ${data.get('net_billed_amount', 0.0):,.2f}")
    print(f"   Escalation:      {data.get('alert_reason')}")
    print("-----------------------------------------------------------------")


def run_subscriber(project_id: str, subscription_name: str, max_messages: int = 5, dry_run: bool = False):
    if dry_run:
        from sandbox_alert_publisher import generate_mock_alerts
        mock_alerts = generate_mock_alerts()
        print(f"Executing dry-run consumer processing {len(mock_alerts)} simulated messages...")
        for alert in mock_alerts:
            process_alert_payload(alert)
        return len(mock_alerts)

    try:
        from google.cloud import pubsub_v1
        subscriber = pubsub_v1.SubscriberClient()
        sub_path = subscriber.subscription_path(project_id, subscription_name)

        print(f"Listening for operational alerts on {sub_path} (max: {max_messages})...")
        response = subscriber.pull(request={"subscription": sub_path, "max_messages": max_messages}, timeout=15.0)

        ack_ids = []
        for msg in response.received_messages:
            payload = json.loads(msg.message.data.decode("utf-8"))
            process_alert_payload(payload)
            ack_ids.append(msg.ack_id)

        if ack_ids:
            subscriber.acknowledge(request={"subscription": sub_path, "ack_ids": ack_ids})
            print(f"✓ Acknowledged {len(ack_ids)} alert messages.")
        else:
            print("No active alert messages currently pending in subscription.")

        return len(ack_ids)
    except ImportError:
        print("google-cloud-pubsub not installed. Run with --dry-run or install via `pip install google-cloud-pubsub`.")
        sys.exit(1)
    except Exception as e:
        print(f"ERROR reading subscription: {e}")
        sys.exit(1)


def main():
    parser = argparse.ArgumentParser(description="Operational Demurrage Alert Consumer for ACME Reverse ETL")
    parser.add_argument("--project-id", default="example-project-id", help="Google Cloud Project ID")
    parser.add_argument("--subscription", default="demurrage-alerts-sub", help="Pub/Sub subscription name")
    parser.add_argument("--max-messages", type=int, default=5, help="Maximum messages to pull")
    parser.add_argument("--dry-run", action="store_true", help="Process simulated mock alerts")
    parser.add_argument("--verify", action="store_true", help="Run self-verification test")
    args = parser.parse_args()

    if args.verify:
        run_subscriber(args.project_id, args.subscription, dry_run=True)
        print("✓ Self-verification passed: Consumer successfully formatted simulated payloads.")
        return

    run_subscriber(args.project_id, args.subscription, max_messages=args.max_messages, dry_run=args.dry_run)


if __name__ == "__main__":
    main()
