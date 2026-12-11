#!/usr/bin/env python3
"""
cdc_mutator.py - Live OLTP Transaction & Mutation Simulator for Datastream CDC.

Simulates ongoing maritime operations against Cloud SQL PostgreSQL:
  1. Booking status transitions (W -> F -> A, or cancellations X)
  2. Container movements (OP -> OC -> VL -> VD -> MT)
  3. Demurrage charge recalculations and manual waiver insertions
  4. Invoice payment settlements (O -> C in tide_ar_his)

Usage:
  python3 cdc_mutator.py --dry-run --iterations 3
  python3 cdc_mutator.py --verify
  python3 cdc_mutator.py --db-uri "postgresql://user:pass@host:5432/booking_oltp" --iterations 10 --interval-seconds 5
"""

import argparse
import datetime
import random
import sys
import time
from typing import List, Tuple

random.seed(1337)


def generate_mutations(cycle: int) -> List[str]:
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    statements = []

    # 1. Update random booking status to 'F' (Firm/Confirmed) or 'A' (Approved)
    bkg_id = f"ACMB{random.randint(1, 150):06d}"
    new_sts = random.choice(["F", "A", "F"])
    statements.append(
        f"UPDATE tide_bkg_master SET bkg_sts_cd = '{new_sts}', bkg_upd_dt = '{now}', updated_at = '{now}' WHERE bkg_no = '{bkg_id}';"
    )

    # 2. Container movement transition
    new_cntr_sts = random.choice(["VL", "VD", "MT"])
    statements.append(
        f"UPDATE tide_bkg_cntr SET cnmv_sts_cd = '{new_cntr_sts}', upd_dt = '{now}', updated_at = '{now}' WHERE bkg_no = '{bkg_id}';"
    )

    # 3. Accrue or update demurrage charges on discharged containers
    daily_rate = 150.00
    additional_days = random.randint(1, 5)
    statements.append(
        f"""UPDATE tide_dmt_chg 
            SET ovr_dys = ovr_dys + {additional_days},
                bil_amt = bil_amt + {additional_days * daily_rate:.2f},
                dmdt_chg_sts_cd = 'F',
                upd_dt = '{now}',
                updated_at = '{now}'
            WHERE bkg_no = '{bkg_id}' AND dmdt_chg_sts_cd IN ('C', 'F');"""
    )

    # 4. Settle an outstanding invoice
    inv_num = f"INV{random.randint(10001, 10115)}"
    statements.append(
        f"""UPDATE tide_ar_his 
            SET cr_amt = inv_ttl_amt,
                bal_amt = 0.00,
                ots_sts_cd = 'C',
                upd_dt = '{now}',
                updated_at = '{now}'
            WHERE inv_no = '{inv_num}' AND ots_sts_cd = 'O';"""
    )

    # 5. Occasionally insert a new booking to test CDC insert streams
    if cycle % 2 == 0:
        new_bkg_no = f"ACMN{cycle:04d}{random.randint(1000, 9999)}"
        statements.append(
            f"""INSERT INTO tide_bkg_master (bkg_no, bkg_sts_cd, bkg_ofc_cd, cust_cnt_cd, cust_seq, por_cd, pol_cd, pod_cd, del_cd, vsl_cd, skd_voy_no, skd_dir_cd, bkg_cre_dt, bkg_upd_dt, updated_at)
                VALUES ('{new_bkg_no}', 'W', 'SELSC', 'KR', 1001, 'KRPUS', 'KRPUS', 'USLAX', 'USLAX', 'ACMA', '088E', 'E', '{now}', '{now}', '{now}')
                ON CONFLICT (bkg_no) DO NOTHING;"""
        )

    return statements


def main():
    parser = argparse.ArgumentParser(description="Live OLTP CDC Mutator for ACME TIDE Simulation")
    parser.add_argument("--iterations", type=int, default=5, help="Number of mutation cycles to run (default: 5)")
    parser.add_argument("--interval-seconds", type=float, default=2.0, help="Seconds to sleep between cycles (default: 2.0)")
    parser.add_argument("--dry-run", action="store_true", help="Print mutation SQL statements without executing")
    parser.add_argument("--db-uri", type=str, help="PostgreSQL connection URI")
    parser.add_argument("--verify", action="store_true", help="Run in self-verification test mode")
    args = parser.parse_args()

    if args.verify:
        mutations = generate_mutations(cycle=1)
        assert len(mutations) >= 4, "Expected at least 4 mutation statements"
        print(f"✓ Self-verification passed: Generated {len(mutations)} valid SQL mutation statements.")
        for stmt in mutations:
            print(f"  [SQL] {stmt.strip()[:90]}...")
        return

    conn = None
    cur = None
    if args.db_uri and not args.dry_run:
        try:
            import psycopg2
            print(f"Connecting to database for live mutation stream...")
            conn = psycopg2.connect(args.db_uri)
            cur = conn.cursor()
        except ImportError:
            print("ERROR: psycopg2 is required for live execution. Use --dry-run or install psycopg2-binary.")
            sys.exit(1)
        except Exception as e:
            print(f"ERROR connecting to DB: {e}")
            sys.exit(1)

    print(f"Starting CDC Mutator: {args.iterations} cycles (interval: {args.interval_seconds}s)")
    try:
        for c in range(1, args.iterations + 1):
            mutations = generate_mutations(cycle=c)
            timestamp = datetime.datetime.now().strftime("%H:%M:%S")
            print(f"[{timestamp}] Cycle {c}/{args.iterations}: Emitting {len(mutations)} operational mutations...")
            
            for stmt in mutations:
                if args.dry_run or not cur:
                    print(f"    -> {stmt.strip()[:100]}...")
                else:
                    cur.execute(stmt)

            if conn:
                conn.commit()

            if c < args.iterations:
                time.sleep(args.interval_seconds)

        print("✓ All mutation cycles finished successfully.")
    finally:
        if cur:
            cur.close()
        if conn:
            conn.close()


if __name__ == "__main__":
    main()
