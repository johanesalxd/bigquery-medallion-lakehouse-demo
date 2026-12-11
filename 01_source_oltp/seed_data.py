#!/usr/bin/env python3
"""
seed_data.py - Synthetic Maritime Data Generator for ACME TIDE OLTP Simulation.

Generates realistic Acme Ocean Logistics (ACME) operational data across:
  1. tide_user_lm (Customers & Shippers)
  2. tide_dmt_pck (Detention & Demurrage Tariff Packages)
  3. tide_bkg_master (Bookings)
  4. tide_ecm_bkg_master (E-Commerce Web Bookings)
  5. tide_bkg_cntr (Assigned Containers)
  6. tide_dmt_chg (Accrued Demurrage Charges)
  7. tide_dmt_mnu (Demurrage Waivers & Discounts)
  8. tide_ar_his (Accounts Receivable Invoices)

Usage:
  python3 seed_data.py --verify
  python3 seed_data.py --num-bookings 200 --output-sql seed.sql
  python3 seed_data.py --db-uri "postgresql://user:pass@host:5432/booking_oltp"
"""

import argparse
import datetime
import os
import random
import sys
from typing import Dict, List, Tuple

# Deterministic seed for reproducible testing
random.seed(42)

PORTS = [
    ("KRPUS", "Busan, South Korea"),
    ("SGSIN", "Singapore"),
    ("JPTYO", "Tokyo, Japan"),
    ("USLAX", "Los Angeles, USA"),
    ("NLRTM", "Rotterdam, Netherlands"),
    ("DEHAM", "Hamburg, Germany"),
    ("CNSHA", "Shanghai, China"),
    ("VNSGN", "Ho Chi Minh City, Vietnam")
]

OFFICES = ["SELSC", "SINSC", "TYOSC", "LAXSC", "RTMSC", "HAMSC"]
VESSELS = ["ACMA", "ACMH", "ACMT", "ACMM", "ACMC"]

CUSTOMERS = [
    ("KR", 1001, "SAMSUNG ELECTRONICS LOGISTICS", "KRPUS", "120-81-47521"),
    ("KR", 1002, "LG ENERGY SOLUTION", "KRINC", "211-88-34190"),
    ("KR", 1003, "HYUNDAI GLOVIS CO LTD", "KRPUS", "101-81-22941"),
    ("JP", 2001, "TOYOTA TSUSHO CORPORATION", "JPNGO", "9010001004123"),
    ("JP", 2002, "SONY SUPPLY CHAIN SOLUTIONS", "JPTYO", "7010401018392"),
    ("SG", 3001, "FLEXTRONICS INTERNATIONAL SINGAPORE", "SGSIN", "199000123M"),
    ("US", 4001, "NIKE LOGISTICS NORTH AMERICA", "USLAX", "93-0238120"),
    ("DE", 5001, "BASF LOGISTICS EUROPE GMBH", "DEHAM", "DE123456789"),
    ("NL", 6001, "HEINEKEN SUPPLY CHAIN B.V.", "NLRTM", "NL987654321B01"),
    ("VN", 7001, "VINFAST GLOBAL LOGISTICS", "VNHPH", "0108923411")
]

TARIFF_PACKAGES = [
    ("DMIF", "Y", "D", "G", 7, "T"),   # Demurrage Inbound CY Dry General
    ("DMIF", "Y", "R", "G", 4, "T"),   # Demurrage Inbound CY Reefer
    ("DMOF", "Y", "D", "G", 10, "T"),  # Demurrage Outbound CY Dry General
    ("DTIC", "D", "D", "G", 5, "T"),   # Detention Inbound Door Dry General
    ("DTOC", "Y", "D", "G", 7, "T"),   # Detention Outbound CY Dry General
    ("DMIF", "Y", "D", "D", 3, "T")    # Demurrage Inbound Dangerous Cargo
]

CONTAINER_TYPES = ["D2", "D4", "D5", "R2", "R5", "F2", "O2"]
CONTAINER_PREFIXES = ["ACMU", "FCTU", "GLBU", "MRTU"]


def generate_synthetic_data(num_bookings: int = 150) -> Dict[str, List[dict]]:
    now = datetime.datetime.now(datetime.timezone.utc)
    base_time = now - datetime.timedelta(days=45)

    data = {
        "tide_user_lm": [],
        "tide_dmt_pck": [],
        "tide_bkg_master": [],
        "tide_ecm_bkg_master": [],
        "tide_bkg_cntr": [],
        "tide_dmt_chg": [],
        "tide_dmt_mnu": [],
        "tide_ar_his": []
    }

    # 1. Customers
    for cnt_cd, seq, name, loc, rgst in CUSTOMERS:
        data["tide_user_lm"].append({
            "cust_cnt_cd": cnt_cd,
            "cust_seq": seq,
            "cust_lgl_eng_nm": name,
            "cust_loc_cd": loc,
            "cust_rgst_no": rgst,
            "delt_flg": "N",
            "cre_dt": base_time.isoformat(),
            "upd_dt": base_time.isoformat(),
            "updated_at": base_time.isoformat()
        })

    # 2. Tariff Packages
    for trf, de, cntr_tp, cgo_tp, free_dys, rt_calc in TARIFF_PACKAGES:
        data["tide_dmt_pck"].append({
            "dmdt_trf_cd": trf,
            "dmdt_de_term_cd": de,
            "dmdt_cntr_tp_cd": cntr_tp,
            "dmdt_cgo_tp_cd": cgo_tp,
            "free_dys": free_dys,
            "rt_calc_tp_cd": rt_calc,
            "cre_dt": base_time.isoformat(),
            "upd_dt": base_time.isoformat(),
            "updated_at": base_time.isoformat()
        })

    # 3. Bookings, Containers, Demurrage & AR
    chg_counter = 1
    inv_counter = 10001
    used_cntrs = set()

    for i in range(1, num_bookings + 1):
        bkg_no = f"ACMB{i:06d}"
        cust = random.choice(CUSTOMERS)
        shpr = random.choice(CUSTOMERS)
        cnee = random.choice(CUSTOMERS)
        pol = random.choice(PORTS)[0]
        pod = random.choice([p[0] for p in PORTS if p[0] != pol])
        ofc = random.choice(OFFICES)
        vsl = random.choice(VESSELS)
        voy = f"{random.randint(100, 999):03d}E"
        bkg_date = base_time + datetime.timedelta(days=random.randint(0, 30), hours=random.randint(0, 23))

        # Status distribution: F (Firm): 70%, W (Waiting): 15%, A (Approved): 10%, X (Cancelled): 5%
        status = random.choices(["F", "W", "A", "X"], weights=[70, 15, 10, 5])[0]

        data["tide_bkg_master"].append({
            "bkg_no": bkg_no,
            "bkg_sts_cd": status,
            "bkg_ofc_cd": ofc,
            "cust_cnt_cd": cust[0],
            "cust_seq": cust[1],
            "shpr_cnt_cd": shpr[0],
            "shpr_seq": shpr[1],
            "cnee_cnt_cd": cnee[0],
            "cnee_seq": cnee[1],
            "por_cd": pol,
            "pol_cd": pol,
            "pod_cd": pod,
            "del_cd": pod,
            "rcv_term_cd": "Y",
            "de_term_cd": "Y",
            "vsl_cd": vsl,
            "skd_voy_no": voy,
            "skd_dir_cd": "E",
            "bkg_cre_dt": bkg_date.isoformat(),
            "bkg_upd_dt": (bkg_date + datetime.timedelta(hours=random.randint(1, 4))).isoformat(),
            "updated_at": (bkg_date + datetime.timedelta(hours=random.randint(1, 4))).isoformat()
        })

        # E-commerce request
        data["tide_ecm_bkg_master"].append({
            "bkg_no": bkg_no,
            "xter_bkg_rqst_no": f"WEB-{bkg_no}",
            "xter_bkg_rqst_seq": 1,
            "xter_rqst_via_cd": random.choice(["WEB", "EDI", "PORTAL"]),
            "bkg_upld_sts_cd": "D" if status in ["F", "A"] else "N",
            "si_cntr_flg": "Y" if status == "F" else "N",
            "xter_bkg_rqst_dt": (bkg_date - datetime.timedelta(minutes=random.randint(5, 60))).isoformat(),
            "updated_at": bkg_date.isoformat()
        })

        # Containers assigned (1 to 3 containers per booking)
        num_cntrs = random.randint(1, 3)
        for c in range(num_cntrs):
            while True:
                prefix = random.choice(CONTAINER_PREFIXES)
                cntr_serial = f"{random.randint(100000, 999999):06d}"
                cntr_no = f"{prefix}{cntr_serial}7"
                if cntr_no not in used_cntrs:
                    used_cntrs.add(cntr_no)
                    break

            cntr_tp = random.choice(CONTAINER_TYPES)
            wgt = round(random.uniform(5000.0, 24000.0), 3)
            meas = round(random.uniform(15.0, 65.0), 3)

            # Container movement lifecycle status
            cnmv_sts = random.choices(["OP", "OC", "VL", "VD", "MT"], weights=[10, 20, 30, 30, 10])[0]
            cntr_cre = bkg_date + datetime.timedelta(hours=2)

            data["tide_bkg_cntr"].append({
                "bkg_no": bkg_no,
                "cntr_no": cntr_no,
                "cntr_tpsz_cd": cntr_tp,
                "cntr_vol_qty": 1.000,
                "cntr_wgt": wgt,
                "wgt_ut_cd": "KGS",
                "meas_qty": meas,
                "meas_ut_cd": "CBM",
                "rcv_term_cd": "Y",
                "de_term_cd": "Y",
                "cnmv_sts_cd": cnmv_sts,
                "cre_dt": cntr_cre.isoformat(),
                "upd_dt": cntr_cre.isoformat(),
                "updated_at": cntr_cre.isoformat()
            })

            # Demurrage charges: Generate if discharged (VD) or empty returned (MT) and past free time
            if cnmv_sts in ["VD", "MT"] and random.random() < 0.45:
                fm_date = bkg_date + datetime.timedelta(days=random.randint(10, 20))
                free_days = 7
                ft_end = fm_date + datetime.timedelta(days=free_days)
                over_days = random.randint(1, 14)
                to_date = ft_end + datetime.timedelta(days=over_days)

                daily_rate = 120.00 if "D" in cntr_tp else 220.00
                basic_amt = round(over_days * daily_rate, 2)
                discount_amt = 0.00
                has_waiver = random.random() < 0.25

                if has_waiver:
                    discount_amt = round(basic_amt * random.uniform(0.2, 0.5), 2)

                bil_amt = round(basic_amt - discount_amt, 2)
                chg_sts = random.choice(["C", "F", "I"])

                data["tide_dmt_chg"].append({
                    "svr_id": "KOR",
                    "cntr_no": cntr_no,
                    "cntr_cyc_no": 1,
                    "dmdt_trf_cd": "DMIF",
                    "dmdt_chg_loc_div_cd": "POD",
                    "chg_seq": 1,
                    "bkg_no": bkg_no,
                    "bl_no": f"ACML{bkg_no[4:]}00",
                    "fm_mvmt_yd_cd": pod,
                    "fm_mvmt_dt": fm_date.isoformat(),
                    "to_mvmt_yd_cd": pod,
                    "to_mvmt_dt": to_date.isoformat(),
                    "ft_dys": free_days,
                    "ft_cmnc_dt": fm_date.isoformat(),
                    "ft_end_dt": ft_end.isoformat(),
                    "ovr_dys": over_days,
                    "curr_cd": "USD",
                    "bzc_trf_amt": basic_amt,
                    "aft_expt_dc_amt": discount_amt,
                    "bil_amt": bil_amt,
                    "dmdt_chg_sts_cd": chg_sts,
                    "cre_dt": to_date.isoformat(),
                    "upd_dt": to_date.isoformat(),
                    "updated_at": to_date.isoformat()
                })

                if has_waiver:
                    data["tide_dmt_mnu"].append({
                        "svr_id": "KOR",
                        "cntr_no": cntr_no,
                        "cntr_cyc_no": 1,
                        "dmdt_trf_cd": "DMIF",
                        "chg_seq": 1,
                        "rqst_seq": 1,
                        "dmdt_expt_rqst_sts_cd": "A",
                        "sc_no": f"SC-KOR-{random.randint(1000, 9999)}",
                        "rfa_no": f"RFA-{random.randint(1000, 9999)}",
                        "prop_no": f"P-{random.randint(1000, 9999)}",
                        "cust_cnt_cd": cust[0],
                        "cust_seq": cust[1],
                        "prog_usr_id": "TIDE_MGR_01",
                        "prog_dt": (to_date + datetime.timedelta(hours=1)).isoformat(),
                        "dc_amt": discount_amt,
                        "updated_at": (to_date + datetime.timedelta(hours=1)).isoformat()
                    })

        # AR Invoices: Generate freight invoice for confirmed bookings
        if status in ["F", "A"]:
            inv_no = f"INV{inv_counter}"
            inv_counter += 1
            freight_amt = round(random.uniform(1800.0, 9500.0), 2)
            iss_dt = bkg_date + datetime.timedelta(days=3)
            due_dt = iss_dt + datetime.timedelta(days=30)
            
            # Aging simulation
            is_paid = random.random() < 0.65
            bal_amt = 0.00 if is_paid else freight_amt
            cr_amt = freight_amt if is_paid else 0.00
            ots_sts = "C" if is_paid else ("D" if random.random() < 0.1 else "O")

            data["tide_ar_his"].append({
                "inv_no": inv_no,
                "inv_seq": 1,
                "bkg_no": bkg_no,
                "bl_no": f"ACML{bkg_no[4:]}00",
                "cust_cnt_cd": cust[0],
                "cust_seq": cust[1],
                "ofc_cd": ofc,
                "inv_curr_cd": "USD",
                "inv_ttl_amt": freight_amt,
                "cr_amt": cr_amt,
                "bal_amt": bal_amt,
                "inv_due_dt": due_dt.isoformat(),
                "inv_iss_dt": iss_dt.isoformat(),
                "ar_if_dt": (iss_dt + datetime.timedelta(hours=2)).isoformat(),
                "ar_if_no": f"IF-{inv_no}",
                "ots_sts_cd": ots_sts,
                "cre_dt": iss_dt.isoformat(),
                "upd_dt": iss_dt.isoformat(),
                "updated_at": iss_dt.isoformat()
            })

    return data


def format_insert_statements(data: Dict[str, List[dict]]) -> str:
    lines = ["-- Synthetic Seed Data generated by seed_data.py\nBEGIN;\n"]
    for table_name, rows in data.items():
        if not rows:
            continue
        cols = list(rows[0].keys())
        col_list = ", ".join(cols)
        lines.append(f"-- Table: {table_name} ({len(rows)} records)")
        for r in rows:
            vals = []
            for col in cols:
                v = r[col]
                if v is None:
                    vals.append("NULL")
                elif isinstance(v, (int, float)):
                    vals.append(str(v))
                else:
                    safe_v = str(v).replace("'", "''")
                    vals.append(f"'{safe_v}'")
            lines.append(f"INSERT INTO {table_name} ({col_list}) VALUES ({', '.join(vals)}) ON CONFLICT DO NOTHING;")
        lines.append("")
    lines.append("COMMIT;\n")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description="Synthetic Maritime Data Generator for ACME TIDE OLTP")
    parser.add_argument("--num-bookings", type=int, default=150, help="Number of bookings to generate (default: 150)")
    parser.add_argument("--output-sql", type=str, help="Save generated SQL statements to a file")
    parser.add_argument("--db-uri", type=str, help="PostgreSQL connection string (e.g. postgresql://user:pass@host:5432/db)")
    parser.add_argument("--verify", action="store_true", help="Run in verification mode and print generated entity counts")
    args = parser.parse_args()

    data = generate_synthetic_data(num_bookings=args.num_bookings)
    total_records = sum(len(rows) for rows in data.values())

    print("=================================================================")
    print(f"📦 ACME TIDE OLTP Synthetic Maritime Generator Summary")
    print("=================================================================")
    for table_name, rows in data.items():
        print(f"  - {table_name:22s}: {len(rows):4d} records")
    print("-----------------------------------------------------------------")
    print(f"  TOTAL RECORDS GENERATED    : {total_records:4d}")
    print("=================================================================")

    if args.output_sql:
        sql_content = format_insert_statements(data)
        with open(args.output_sql, "w") as f:
            f.write(sql_content)
        print(f"✓ Saved SQL inserts to {args.output_sql}")

    if args.db_uri:
        try:
            import psycopg2
            print(f"Connecting to database: {args.db_uri.split('@')[-1]}...")
            conn = psycopg2.connect(args.db_uri)
            cur = conn.cursor()
            sql_content = format_insert_statements(data)
            cur.execute(sql_content)
            conn.commit()
            cur.close()
            conn.close()
            print("✓ Successfully executed synthetic seed data in target database.")
        except ImportError:
            print("ERROR: psycopg2 is not installed. Install with `pip install psycopg2-binary` to execute directly.")
            sys.exit(1)
        except Exception as e:
            print(f"ERROR executing SQL: {e}")
            sys.exit(1)

    if args.verify:
        assert len(data["tide_user_lm"]) == len(CUSTOMERS), "Customer count mismatch"
        assert len(data["tide_dmt_pck"]) == len(TARIFF_PACKAGES), "Tariff package count mismatch"
        assert len(data["tide_bkg_master"]) == args.num_bookings, "Booking count mismatch"
        assert len(data["tide_bkg_cntr"]) >= args.num_bookings, "Containers should be >= bookings"
        print("✓ Verification assertions passed successfully!")


if __name__ == "__main__":
    main()
