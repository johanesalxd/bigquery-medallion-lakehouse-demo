#!/usr/bin/env python3
"""
seed_mobile_data.py - Synthetic Telemetry Generator for Mobile App Usage.

Generates realistic Acme Ocean Logistics (ACME) mobile app telemetry across:
  1. master_countries (33 countries across 6 RHQs)
  2. master_features (Module feature lookup derived from MODULES)
  3. user_profiles (Registered customer profiles)
  4. mob_user_actions (Clickstream events, entity literals, skd_iqry_sub_type, JSON extras)
  5. mob_app_downloads (Google Play, iOS App Store, China APK daily installs)
  6. dmc_period (Deterministic 366-day 2024 leap-year calendar dimension; BSE_YRWK uses deterministic ISO weeks matching ISO_YRWK)

Usage:
  python3 seed_mobile_data.py --verify
  python3 seed_mobile_data.py --num-events 500 --output-sql seed_mobile.sql
  python3 seed_mobile_data.py --db-uri "postgresql://user:pass@host:5432/booking_oltp"
"""

import argparse
import datetime
import json
import random
import sys
import uuid
from typing import Dict, List

# Independent deterministic seed generator to prevent polluting global random state
rng = random.Random(1337)

# Synthetic 33-country master table across 6 RHQs
# Format: (country_code, country_name, rhq_code, frequency_weight)
COUNTRIES = [
    # EMEA_EU (15 countries)
    ("EG", "Egypt", "EMEA_EU", 15),
    ("NG", "Nigeria", "EMEA_EU", 5),
    ("GH", "Ghana", "EMEA_EU", 3),
    ("BW", "Botswana", "EMEA_EU", 3),
    ("NL", "Netherlands", "EMEA_EU", 2),
    ("GE", "Georgia", "EMEA_EU", 2),
    ("SN", "Senegal", "EMEA_EU", 2),
    ("RO", "Romania", "EMEA_EU", 2),
    ("PT", "Portugal", "EMEA_EU", 1),
    ("UA", "Ukraine", "EMEA_EU", 1),
    ("IT", "Italy", "EMEA_EU", 1),
    ("ES", "Spain", "EMEA_EU", 1),
    ("DE", "Germany", "EMEA_EU", 1),
    ("MA", "Morocco", "EMEA_EU", 1),
    ("CI", "Côte d'Ivoire", "EMEA_EU", 1),
    # APAC_SE (7 countries)
    ("TH", "Thailand", "APAC_SE", 7),
    ("VN", "Vietnam", "APAC_SE", 6),
    ("AF", "Afghanistan", "APAC_SE", 4),
    ("ID", "Indonesia", "APAC_SE", 3),
    ("AU", "Australia", "APAC_SE", 2),
    ("SG", "Singapore", "APAC_SE", 1),
    ("PH", "Philippines", "APAC_SE", 1),
    # APAC_EA (4 countries)
    ("CN", "China", "APAC_EA", 8),
    ("HK", "Hong Kong", "APAC_EA", 4),
    ("TW", "Taiwan", "APAC_EA", 2),
    ("JP", "Japan", "APAC_EA", 1),
    # AMER_NA (1 country)
    ("US", "United States of America", "AMER_NA", 11),
    # EMEA_ME (3 countries - note: India reports to EMEA_ME)
    ("IN", "India", "EMEA_ME", 3),
    ("PK", "Pakistan", "EMEA_ME", 2),
    ("BH", "Bahrain", "EMEA_ME", 1),
    # AMER_SA (3 countries)
    ("BO", "Bolivia (Plurinational State of)", "AMER_SA", 1),
    ("PE", "Peru", "AMER_SA", 1),
    ("EC", "Ecuador", "AMER_SA", 1),
]

MODULES = [
    ("Home", ["Banner", "Click", "View", "None"], "ACME Mobile Home Screen"),
    ("Schedule Enquiry", ["Search", "RouteDetail", "P2P_Search"], "Vessel Schedule & Point-to-Point Routing"),
    ("Track & Trace", ["Search", "View Detail", "Milestone", "None"], "Shipment Milestones and Container Tracking"),
    ("DND", ["Free Time Inquiry", "Calculation", "None"], "Detention & Demurrage Tariff Inquiry"),
    ("VGM", ["Input", "Submission", "None"], "Verified Gross Mass Declaration"),
    ("Eco Calculator", ["DirectAccess", "EmissionEstimate", "EcoRouteToggle"], "Carbon Emissions Estimator & Sustainable Routing"),
]

# Canonical entity literals for Eco Calculator & OCR actions
ECO_ENTITIES = [
    "ECO_SEARCH_P2P_SCHEDULE_ENABLE_ECO_ROUTE_MODE",
    "ECO_CALCULATOR_PAGE_TRIGGER_CALCULATE_BUTTON",
    "ECO_ACCESS_ECO_CALCULATOR_PAGE_FROM_SCHEDULE_ENQUIRY",
    "ECO_P2P_SCHEDULE_RESULT_PAGE_SORT_BY_TYPE",
]

OCR_ENTITIES = [
    "TEXTSCANNING",
    "TEXT_SCANNING_EDIT",
    "TEXTSCANNING_RETAKE",
]

PORTS = [
    "SGSIN", "GBFXT", "NLRTM", "DEHAM", "CNSHA", "KRPUS",
    "JPTYO", "USLAX", "USNYC", "AEJEA", "BRSSZ", "VNSGN"
]


def load_calendar_dimension() -> List[Dict[str, str]]:
    """Generates a deterministic 366-day calendar dimension for leap year 2024 using ISO weeks (BSE_YRWK == ISO_YRWK)."""
    start = datetime.date(2024, 1, 1)
    rows: List[Dict[str, str]] = []
    for offset in range(366):
        d = start + datetime.timedelta(days=offset)
        iso_year, iso_week, _ = d.isocalendar()
        qtr = (d.month - 1) // 3 + 1
        iso_yrwk = f"{iso_year}{iso_week:02d}"
        iso_yrwk_desc = f"{iso_year}/W{iso_week:02d}"
        rows.append({
            "BSE_DT": d.strftime("%Y%m%d"),
            "BSE_YR": str(d.year),
            "BSE_YRMON": d.strftime("%Y%m"),
            "BSE_YRWK": iso_yrwk,
            "EDW_UPD_DT": "2024-01-01T00:00:00",
            "BSE_YRQTR": f"{d.year}Q{qtr}",
            "YRMON_DESC": f"{d.year}/M{d.month:02d}",
            "YRQTR_DESC": f"{d.year}/Q{qtr}",
            "YRWK_DESC": iso_yrwk_desc,
            "FINC_YRMON": "",
            "FINC_YR": "",
            "CLD_YRWK": "",
            "CLD_YRWK_DESC": "",
            "ISO_YRWK": iso_yrwk,
            "ISO_YRWK_DESC": iso_yrwk_desc,
            "META_DT": "",
            "BQ_IF_DT": "",
        })
    return rows


def generate_synthetic_telemetry(num_events: int = 500) -> Dict[str, list]:
    """Generates synthetic mobile telemetry distributions."""
    # 1. Device pool
    num_devices = max(20, int(num_events * 0.67))
    devices = [f"dvc_{str(uuid.UUID(int=rng.getrandbits(128), version=4))}" for _ in range(num_devices)]

    # 2. Master features
    features = []
    for mod_name, _, desc in MODULES:
        features.append({
            "feature_id": f"FEAT_{mod_name.upper().replace(' ', '_')}",
            "module_name": mod_name,
            "description": desc
        })

    # 3. Authenticated user profiles (~25% of devices register)
    profiles = []
    registered_devices = {}
    for i in range(int(num_devices * 0.25)):
        dvc = devices[i]
        c_code, c_name, rhq, _ = rng.choice(COUNTRIES)
        uid = f"usr_{str(uuid.UUID(int=rng.getrandbits(128), version=4))[:8]}"
        ecm_id = f"ECM_{1000 + i}"
        cust_cd = f"CUST_{c_code}_{100 + i}"
        profile = {
            "uuid": uid,
            "ecm_user_id": ecm_id,
            "customer_code": cust_cd,
            "company_country": c_code,
            "display_name": f"User {i} {c_name}",
            "email": f"user_{i}@{cust_cd.lower()}.com",
            "deletion_requested_at": None if rng.random() > 0.05 else "2024-10-18 12:00:00"
        }
        profiles.append(profile)
        registered_devices[dvc] = profile

    # 4. User actions
    actions = []
    country_weights = [c[3] for c in COUNTRIES]
    base_date = datetime.date(2024, 10, 16)

    for i in range(num_events):
        day_offset = rng.randint(-15, 14)
        evnt_dt = (base_date + datetime.timedelta(days=day_offset)).isoformat()

        dvc = rng.choice(devices)
        country_tuple = rng.choices(COUNTRIES, weights=country_weights, k=1)[0]
        country_code = country_tuple[0]

        mod_name, action_types, _ = rng.choice(MODULES)
        action_type = rng.choice(action_types)

        entity = None
        skd_iqry_sub_type = None
        extra = {}

        if mod_name == "Schedule Enquiry":
            p1, p2 = rng.sample(PORTS, 2)
            extra["porCode"] = p1
            extra["delCode"] = p2
            sort_pref = rng.choice(["CO2", "TransitTime", "DepartureDate"])
            if sort_pref == "CO2":
                extra["sortBy"] = "LOWEST_CO2_EMISSION"
                entity = "ECO_P2P_SCHEDULE_RESULT_PAGE_SORT_BY_TYPE"
                skd_iqry_sub_type = "Sort CO2"
            elif rng.random() < 0.4:
                extra["sortBy"] = sort_pref
                entity = "ECO_SEARCH_P2P_SCHEDULE_ENABLE_ECO_ROUTE_MODE"
                skd_iqry_sub_type = "With Eco-Route"
            elif rng.random() < 0.7:
                extra["sortBy"] = sort_pref
                entity = "ECO_SEARCH_P2P_SCHEDULE_DISABLE_ECO_ROUTE_MODE"
                skd_iqry_sub_type = "Without Eco-Route"
            else:
                extra["sortBy"] = sort_pref
                entity = "POINTTOPOINTSCHEDULE"
                skd_iqry_sub_type = "Standard"
        elif mod_name == "Eco Calculator":
            p1, p2 = rng.sample(PORTS, 2)
            extra["porCode"] = p1
            extra["delCode"] = p2
            extra["emissionType"] = "WttW"
            if rng.random() < 0.5:
                entity = "ECO_ACCESS_ECO_CALCULATOR_PAGE_FROM_SCHEDULE_ENQUIRY"
                skd_iqry_sub_type = "Direct Access"
            else:
                entity = "ECO_CALCULATOR_PAGE_TRIGGER_CALCULATE_BUTTON"
                skd_iqry_sub_type = "Calculate"
        elif mod_name == "Track & Trace":
            extra["bkgNo"] = f"BKG_{rng.randint(100000, 999999)}"
            if rng.random() < 0.3:
                entity = rng.choice(OCR_ENTITIES)
        elif mod_name == "VGM":
            if rng.random() < 0.35:
                entity = "REMINDER_SUBMIT_VGM"

        profile = registered_devices.get(dvc)
        user_id = profile["uuid"] if profile else None

        actions.append({
            "evnt_dt": evnt_dt,
            "user_id": user_id,
            "device_id": dvc,
            "country_code": country_code,
            "module_name": mod_name,
            "action_type": action_type,
            "entity": entity,
            "skd_iqry_sub_type": skd_iqry_sub_type,
            "extra": json.dumps(extra)
        })

    # 5. Daily App Store downloads
    downloads = []
    platforms = ["android", "ios", "apk_china"]
    for day_offset in range(-15, 15):
        d_date = (base_date + datetime.timedelta(days=day_offset)).isoformat()
        for c_tuple in COUNTRIES:
            c_code = c_tuple[0]
            for plat in platforms:
                if plat == "apk_china" and c_code not in ["CN", "HK", "TW"]:
                    continue
                knt = rng.randint(0, 12)
                if knt > 0:
                    downloads.append({
                        "download_date": d_date,
                        "country_code": c_code,
                        "platform": plat,
                        "download_count": knt
                    })

    # 6. Calendar Dimension
    calendar = load_calendar_dimension()

    return {
        "countries": COUNTRIES,
        "features": features,
        "profiles": profiles,
        "actions": actions,
        "downloads": downloads,
        "calendar": calendar
    }


def format_insert_statements(data: Dict[str, list]) -> List[str]:
    """Formats all generated records into executable SQL INSERT statements."""
    statements = []
    statements.append("-- =====================================================")
    statements.append("-- ACME Mobile App Telemetry & Usage Seed Data")
    statements.append("-- =====================================================\n")

    # 1. master_countries
    statements.append("-- 1. master_countries")
    for code, name, rhq, _ in data["countries"]:
        name_esc = name.replace("'", "''")
        statements.append(
            f"INSERT INTO master_countries (country_code, country_name, rhq_code) "
            f"VALUES ('{code}', '{name_esc}', '{rhq}') ON CONFLICT (country_code) DO NOTHING;"
        )

    # 2. master_features
    statements.append("\n-- 2. master_features")
    for feat in data["features"]:
        desc_esc = feat["description"].replace("'", "''")
        statements.append(
            f"INSERT INTO master_features (feature_id, module_name, description) "
            f"VALUES ('{feat['feature_id']}', '{feat['module_name']}', '{desc_esc}') "
            f"ON CONFLICT (feature_id) DO NOTHING;"
        )

    # 3. user_profiles
    statements.append("\n-- 3. user_profiles")
    for prof in data["profiles"]:
        del_dt = f"'{prof['deletion_requested_at']}'" if prof['deletion_requested_at'] else "NULL"
        disp_esc = prof['display_name'].replace("'", "''")
        statements.append(
            f"INSERT INTO user_profiles (uuid, ecm_user_id, customer_code, company_country, display_name, email, deletion_requested_at) "
            f"VALUES ('{prof['uuid']}', '{prof['ecm_user_id']}', '{prof['customer_code']}', '{prof['company_country']}', '{disp_esc}', '{prof['email']}', {del_dt}) "
            f"ON CONFLICT (uuid) DO NOTHING;"
        )

    # 4. mob_user_actions
    statements.append("\n-- 4. mob_user_actions")
    for act in data["actions"]:
        uid = f"'{act['user_id']}'" if act['user_id'] else "NULL"
        act_tp = f"'{act['action_type']}'" if act['action_type'] else "NULL"
        ent = f"'{act['entity']}'" if act['entity'] else "NULL"
        sub_tp = f"'{act['skd_iqry_sub_type']}'" if act['skd_iqry_sub_type'] else "NULL"
        extra_esc = act['extra'].replace("'", "''")
        statements.append(
            f"INSERT INTO mob_user_actions (evnt_dt, user_id, device_id, country_code, module_name, action_type, entity, skd_iqry_sub_type, extra) "
            f"VALUES ('{act['evnt_dt']}', {uid}, '{act['device_id']}', '{act['country_code']}', '{act['module_name']}', {act_tp}, {ent}, {sub_tp}, '{extra_esc}');"
        )

    # 5. mob_app_downloads
    statements.append("\n-- 5. mob_app_downloads")
    for dwn in data["downloads"]:
        statements.append(
            f"INSERT INTO mob_app_downloads (download_date, country_code, platform, download_count) "
            f"VALUES ('{dwn['download_date']}', '{dwn['country_code']}', '{dwn['platform']}', {dwn['download_count']});"
        )

    # 6. dmc_period
    statements.append("\n-- 6. dmc_period")
    for cal in data["calendar"]:
        upd_val = cal.get('EDW_UPD_DT') or cal.get('UPD_DT')
        upd = f"'{upd_val}'" if upd_val else "NULL"
        statements.append(
            f"INSERT INTO dmc_period (bse_dt, bse_yr, bse_yrmon, bse_yrwk, bse_yrqtr, yrmon_desc, yrqtr_desc, yrwk_desc, iso_yrwk, iso_yrwk_desc, upd_dt) "
            f"VALUES ('{cal['BSE_DT']}', {cal['BSE_YR']}, {cal['BSE_YRMON']}, {cal['BSE_YRWK']}, '{cal['BSE_YRQTR']}', '{cal['YRMON_DESC']}', '{cal['YRQTR_DESC']}', '{cal['YRWK_DESC']}', {cal['ISO_YRWK']}, '{cal['ISO_YRWK_DESC']}', {upd}) "
            f"ON CONFLICT (bse_dt) DO NOTHING;"
        )

    return statements


def verify():
    """Runs strict assertions on synthetic telemetry."""
    print("Running verification of Mobile App Usage data generation...")
    data = generate_synthetic_telemetry(num_events=500)

    actions = data["actions"]
    downloads = data["downloads"]
    countries = data["countries"]
    profiles = data["profiles"]
    features = data["features"]
    calendar = data["calendar"]

    # 1. Frozen country count and tuple uniqueness assertions
    assert len(countries) == 33, f"Expected exactly 33 countries, got {len(countries)}"
    unique_codes = {c[0] for c in countries}
    assert len(unique_codes) == 33, f"Expected 33 unique country codes, got {len(unique_codes)}"
    gen_tuples = {(c[0], c[1], c[2]) for c in countries}
    assert len(gen_tuples) == 33, f"Expected 33 unique (code, name, rhq) tuples, got {len(gen_tuples)}"

    # Verify India maps to EMEA_ME
    india_entry = next(c for c in countries if c[0] == "IN")
    assert india_entry[2] == "EMEA_ME", f"India must map to EMEA_ME, got {india_entry[2]}"

    # 2. Table population assertions
    assert len(actions) == 500, f"Expected 500 actions, got {len(actions)}"
    assert len(downloads) > 0, "Expected non-zero downloads"
    assert len(features) == len(MODULES), f"Expected {len(MODULES)} features, got {len(features)}"
    assert len(profiles) > 0, "Expected non-zero user profiles"
    assert len(calendar) == 366, f"Expected 366 calendar days, got {len(calendar)}"

    # 3. Foreign key closure and JSON validation
    valid_country_codes = {c[0] for c in countries}
    for act in actions:
        assert act["country_code"] in valid_country_codes, f"Orphan country_code: {act['country_code']}"
        parsed = json.loads(act["extra"])
        assert isinstance(parsed, dict), "Extra must be a valid JSON object"

    # 4. Entity literal validation
    actions_with_entity = [a for a in actions if a.get("entity")]
    assert len(actions_with_entity) > 0, "Expected actions with populated entity literals"

    # 5. SQL generation test
    stmts = format_insert_statements(data)
    assert len(stmts) > 500, f"Expected SQL statements, got {len(stmts)}"

    print(f"  [PASS] 33 unique country codes and (code, name, rhq) tuples verified (IN -> EMEA_ME).")
    print(f"  [PASS] Generated 500 actions across {len(set(a['device_id'] for a in actions))} distinct devices.")
    print(f"  [PASS] Generated {len(downloads)} download records across platforms.")
    print(f"  [PASS] Generated {len(features)} feature modules and {len(profiles)} user profiles.")
    print(f"  [PASS] Generated all {len(calendar)} deterministic 2024 calendar days.")
    print(f"  [PASS] Generated {len(stmts)} executable SQL INSERT statements.")
    print("Verification PASSED!")


def main():
    parser = argparse.ArgumentParser(description="Synthetic Maritime Telemetry Generator for Mobile App Usage")
    parser.add_argument("--verify", action="store_true", help="Verify generator integrity in-memory")
    parser.add_argument("--num-events", type=int, default=500, help="Number of action events to generate")
    parser.add_argument("--output-sql", type=str, help="Output SQL dump file")
    parser.add_argument("--db-uri", type=str, help="Database URI for PostgreSQL insertion")

    args = parser.parse_args()

    if args.verify:
        verify()
        return

    data = generate_synthetic_telemetry(num_events=args.num_events)
    stmts = format_insert_statements(data)

    if args.output_sql:
        with open(args.output_sql, "w", encoding="utf-8") as f:
            f.write("\n".join(stmts))
        print(f"Wrote {len(stmts)} SQL statements to {args.output_sql}")

    if args.db_uri:
        try:
            import psycopg2
            conn = psycopg2.connect(args.db_uri)
            cur = conn.cursor()
            for stmt in stmts:
                if stmt.strip() and not stmt.startswith("--"):
                    cur.execute(stmt)
            conn.commit()
            cur.close()
            conn.close()
            print(f"Successfully executed seed data against {args.db_uri}")
        except ImportError:
            print("psycopg2 not installed; unable to execute against database URI directly.")
            sys.exit(1)

    print(f"Generated {len(data['actions'])} actions, {len(data['downloads'])} downloads, {len(data['calendar'])} calendar days.")


if __name__ == "__main__":
    main()
