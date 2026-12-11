---
marp: true
theme: gaia
paginate: true
size: 16:9
title: ACME Modern Lakehouse Architecture — Boilerplate & Live Demo
author: Google Cloud Customer Engineering
style: |
  :root {
    --color-background: #ffffff;
    --color-foreground: #1f2733;
    --color-highlight: #1a73e8;
    --color-dimmed: #5c6675;
    font-size: 24px;
  }
  section {
    justify-content: flex-start;
    padding: 42px 52px;
  }
  h1 { color: #174ea6; font-size: 1.55em; margin-bottom: 0.2em; }
  h2 { color: #174ea6; font-size: 1.25em; margin-bottom: 0.2em; }
  h3 { color: #174ea6; font-size: 1.0em; }
  strong { color: #174ea6; }
  a { color: #1a73e8; }
  code { background: #eef2f8; color: #174ea6; }
  table { font-size: 0.68em; width: 100%; border-collapse: collapse; margin-top: 0.3em; }
  th { background: #e8f0fe; color: #174ea6; font-weight: 700; padding: 6px 10px; border: 1px solid #c9d6ea; }
  td { padding: 6px 10px; border: 1px solid #dadce0; vertical-align: top; line-height: 1.38; }
  blockquote {
    border-left: 5px solid #1a73e8;
    background: #f8fafd;
    padding: 0.35em 0.8em;
    color: #2f3a45;
    font-size: 0.85em;
    margin: 0.2em 0 0.5em 0;
  }
  .tagline {
    font-size: 0.82em;
    font-style: italic;
    color: #42526e;
    margin-bottom: 0.3em;
    display: block;
  }
  .small { font-size: 0.7em; color: #5c6675; line-height: 1.3; }
  .center { text-align: center; }
  section.lead { justify-content: center; text-align: center; }
  section.lead h1 { font-size: 1.8em; margin-bottom: 0.25em; }
  section.lead h2 { font-size: 1.3em; color: #174ea6; margin-bottom: 0.4em; }
  section.lead h3 { font-size: 1.05em; color: #42526e; font-weight: 400; margin-bottom: 0.8em; }
  .cols { display: grid; grid-template-columns: 1fr 1fr; gap: 1.2em; margin-top: 0.2em; }
  .cols-3 { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 0.8em; margin-top: 0.2em; }
  .card { background: #f8fafd; border: 1px solid #dadce0; border-radius: 8px; padding: 0.6em 0.85em; font-size: 0.74em; line-height: 1.4; }
  .card-title { color: #174ea6; margin: 0 0 0.35em 0; font-size: 1.05em; font-weight: 700; }
  .pill-pro { background: #f4fbf6; border: 1px solid #a8dab5; border-radius: 8px; padding: 0.6em 0.85em; font-size: 0.76em; line-height: 1.45; }
  .pill-con { background: #fdf6f5; border: 1px solid #f5c2be; border-radius: 8px; padding: 0.6em 0.85em; font-size: 0.76em; line-height: 1.45; }
  .pro-title { color: #137333; margin: 0 0 0.35em 0; font-size: 1.05em; font-weight: 700; }
  .con-title { color: #c5221f; margin: 0 0 0.35em 0; font-size: 1.05em; font-weight: 700; }
  ul { margin-top: 0.15em; margin-bottom: 0.2em; padding-left: 1.1em; }
  li { margin-bottom: 0.3em; }
---

<!-- _class: lead -->

# Acme Ocean Logistics (ACME)
## Modern Lakehouse Architecture: Production Boilerplate & Live Demo

### Sub-Second BI Engine, Shift-Left Join Architecture, Real-Time Lambda CDC, and Reverse ETL Alerts

<span class="small">Google Cloud Customer Engineering · Data & Analytics Architecture<br/>Live Sandbox: <code>example-project-id</code> (us-central1) · Tested & Verified</span>

---

## Executive Summary: Solving Acme's Core Architectural Pains

> **Objective:** Deliver a production-grade, end-to-end Lakehouse boilerplate resolving the exact pain points identified in architecture discovery workshops.

<div class="cols">
<div class="card">
<div class="card-title">WHAT ACME REPORTED (PAIN POINTS)</div>

- **Pain #4 (Dashboard Latency):** Slow Looker dashboards caused by querying dynamic 100+ runtime join explores directly against normalized replica tables at read time.
- **Pain #3 (No Historical Tracking):** Overwrite-in-place CDC destroys booking lifecycle history; impossible to trace state transitions or demurrage disputes.
- **Pain #1 & #2 (Relational Replica):** Raw relational replica in BigQuery lacks a conformed Medallion model; manual ETL scripts create maintenance drag.
- **Pain #9 & #10 (Governance & Operationalization):** Missing embedded data quality rules, unindexed lineage, and lack of real-time proactive alerting.
</div>
<div class="card">
<div class="card-title">WHAT THIS BOILERPLATE DELIVERS (SOLUTIONS)</div>

- **Shift-Left Join Pattern:** Pre-aggregating relational joins upstream into Dataform Gold Marts (`fct_detention_demurrage`), unlocking **sub-second BI Engine** acceleration.
- **Append-Only CDC Stream:** Cloud SQL PostgreSQL + Datastream streaming every transaction with metadata (`source_timestamp`, LSN).
- **Real-Time Lambda Architecture:** Unions batch-compacted Silver entities with uncompacted fresh stream events with **zero ETL lag**.
- **Point-in-Time TVF:** `fn_get_booking_as_of` reconstructs exact historical entity state at any millisecond timestamp.
- **Automated Reverse ETL Alerts:** Pub/Sub alert dispatcher triggering proactive notifications on demurrage thresholds.
</div>
</div>

---

## 6-Stage Phased Modern Lakehouse Architecture

<span class="tagline">"From operational OLTP transaction to sub-second executive dashboard in a single governed pipeline."</span>

<div class="cols-3">
<div class="card">
<div class="card-title">1. OLTP & Ingestion</div>

- **Source OLTP:** Cloud SQL PostgreSQL (`acme-tide-oltp`) with logical decoding enabled.
- **Synthetic Generator:** 788 realistic maritime records (bookings, containers, tariff packages, demurrage charges, AR invoices).
- **Datastream CDC:** Serverless, append-only stream capturing WAL events into `bronze_cdc`.
</div>
<div class="card">
<div class="card-title">2. Medallion Processing</div>

- **Staging (`01_staging/`):** Maps raw source columns to canonical domain entities (`15` views).
- **Intermediate (`02_intermediate/`):** Modular `int_*` domain sub-processes & TIDE/BEACON coexistence (`3` views).
- **Silver Conformed (`02_silver/`):** 3 explicit patterns (`12` models): Type 1 Incremental `MERGE`, Immutable Event Facts (`fct_mobile_events`), & physical SCD Type 2 (`dim_booking_scd2`).
- **Quality Assertions:** **25 Dataform automated assertions** validating uniqueness, nullability, and invariants.
</div>
<div class="card">
<div class="card-title">3. Serving & Action</div>

- **Gold Data Marts:** Star schemas partitioned by event date, strictly RLS-free for BI Engine.
- **Looker Sim:** Repointed explores querying pre-aggregated Gold Marts with zero runtime join explosion.
- **Operational Action:** Reverse ETL alert engine dispatching container exceptions via Pub/Sub.
</div>
</div>

<span class="small" style="margin-top: 0.8em; display: block;">Governed by native BigQuery Column-Level Security (CLS) and Cloud Composer audit lineage.</span>

---

## Solving Pain #4: Shifting Joins Left (From LookML to Dataform ELT)

> **The Architectural Shift:** Deep runtime join chains in Acme's legacy Explore are a symptom of query-time ETL. We shift relational joins left into BigQuery Dataform, proving the pattern across 8 core TIDE tables.

<div class="cols">
<div class="pill-con">
<div class="con-title">LEGACY APPROACH (QUERY-TIME RUNTIME JOINS)</div>

- Resolves deep relational join chains at **user read time** inside Looker (scaling up to 100+ runtime joins in DMT).
- High BigQuery slot contention; dashboard load times scale linearly with user concurrency (15–45s+).
- In-database RLS on base tables disables BigQuery BI Engine in-memory acceleration.
- Fragile schema coupling: OLTP schema changes break dynamic LookML explores.
</div>
<div class="pill-pro">
<div class="pro-title">MODERN TARGET (SHIFT-LEFT TO DATAFORM GOLD MARTS)</div>

- **Shift Joins Left:** Dataform pre-joins and compiles star-schema marts (e.g., `gold_marts.fct_detention_demurrage`) at **scheduled ELT write time**.
- **Proven Pattern (8 Core Tables):** Models bookings, containers, tariffs, charges, waivers, and AR without LookML join explosions.
- **Strictly RLS-Free in BigQuery Storage:** Preserves 100% BigQuery BI Engine in-memory acceleration for **sub-second query response (< 200ms)**.
- **Tenancy Without Latency:** Multi-tenancy governed in LookML (`access_filter`) rather than database RLS, ensuring fast cached execution.
</div>
</div>

---

## Solving Pain #3: The Real-Time Lambda Architecture

> **The Challenge:** How can ACME maintain a clean, deduplicated historical warehouse while simultaneously allowing operational dispatchers to see live container updates without waiting for batch ETL?

<div class="cols">
<div class="card">
<div class="card-title">THE ARCHITECTURAL PATTERN</div>

- **Batch Layer (Silver / Gold):**
  - Deduplicated daily or hourly via Dataform.
  - Generates conformed dimensions and facts (`dim_booking`, `fct_demurrage_charges`).
  - High data quality, audited assertions, pre-aggregated star schemas.
- **Speed Layer (Bronze CDC):**
  - Datastream lands transactions append-only with microsecond timestamps (`source_timestamp`).
  - Contains fresh, uncompacted operational mutations.
- **Serving Layer (Unified Lambda View):**
  - `silver_conformed.v_realtime_booking` and `v_realtime_demurrage`.
  - Unions batch Silver with uncompacted fresh stream events:
    ```sql
    SELECT * FROM batch_silver
    UNION ALL
    SELECT * FROM latest_bronze_stream 
    WHERE source_timestamp > (SELECT MAX(cdc_source_timestamp) FROM batch_silver)
    ```
</div>
<div class="card">
<div class="card-title">LIVE DEMO PROOF OF CONCEPT</div>

1. Initial batch seed landed: **150 bookings** in `dim_booking`.
2. Live operational mutations fired via `cdc_mutator.py` (updating booking statuses to Approved/Firm).
3. Datastream instantly captured changes into `bronze_cdc` (`change_type = 'UPDATE'`).
4. Real-time Lambda View queried:
   ```text
   +-------------------+------------+--------+-----------------+
   | data_source_layer | booking_no | status | status_desc     |
   +-------------------+------------+--------+-----------------+
   | STREAM_BRONZE     | ACMB000043 | A      | Fresh Ingestion |
   | STREAM_BRONZE     | ACMB000053 | F      | Fresh Ingestion |
   | STREAM_BRONZE     | ACMB000137 | F      | Fresh Ingestion |
   +-------------------+------------+--------+-----------------+
   ```
5. **Zero batch lag:** Live dispatchers see updates immediately; scheduled Dataform compaction later rolls them into Silver.
</div>
</div>

---

## Point-in-Time Auditability: SCD Type 2, Snapshots & TVF

> **Regulatory & Compliance Invariant:** Maritime billing disputes (demurrage waivers, customs detention) require proving exact historical state—both for ad-hoc single-booking lookups and recurring daily BI snapshots.

<div class="cols">
<div class="card">
<div class="card-title">TWO COMPLEMENTARY PATTERNS</div>

- **Ad-Hoc Millisecond Replay (`fn_get_booking_as_of`):**
  - Table-Valued Function querying append-only Bronze (`TIMESTAMP_MILLIS(source_timestamp) <= as_of_time`) with zero-padded LSN ordering.
  - Zero storage overhead for one-off legal/claims disputes.
- **SCD Type 2 + Daily Snapshot (`dim_booking_scd2` $\to$ `fct_booking_daily_snapshot`):**
  - Physical SCD Type 2 valid-time intervals `[valid_from, valid_to)` joined to a calendar date spine for **state-deterministic, backfillable** recurring BI snapshots.
</div>
<div class="card">
<div class="card-title">LIVE QUERY & EXECUTION</div>

```sql
SELECT 
  booking_no, booking_status_code, vessel_code, 
  booking_updated_at, state_as_of_timestamp 
FROM 
  `silver_conformed.fn_get_booking_as_of`(TIMESTAMP('2026-09-17 10:24:11'))
LIMIT 3;
```

**Live Output:**
- `ACMB000001`: Status `F`, Vessel `ACMA`, State at `2026-09-17 10:24:11`
- `ACMB000002`: Status `F`, Vessel `ACMH`, State at `2026-09-17 10:24:11`
- Provides an irrefutable audit trail for legal, insurance, and billing claims.
</div>
</div>

---

## Operational Action: Reverse ETL Demurrage Alerts

> **Moving from Passive BI to Active Operations:** Instead of waiting for users to notice high dwell times on dashboards, the platform autonomously flags risk and pushes alerts.

<div class="cols">
<div class="card">
<div class="card-title">ALERTING PIPELINE ARCHITECTURE</div>

1. **Analytical Detection:** BigQuery query evaluates `gold_marts.fct_detention_demurrage` identifying containers where:
   - `charge_status_code = 'C'` (Calculated / Uninvoiced)
   - `overdue_days > 7` (Standard terminal free time exceeded)
   - `net_billed_amount > $1,000`
2. **Reverse ETL Dispatch:** Python alert publisher packages operational payload and publishes to Google Cloud Pub/Sub (`demurrage-alerts`).
3. **Downstream Action:** Subscriber triggers automated webhooks (Google Chat, Slack, CRM notifications to port agents).
</div>
<div class="card">
<div class="card-title">SAMPLE DISPATCHED OPERATIONAL ALERT</div>

```text
-----------------------------------------------------------------
🚨 [OPERATIONAL ALERT] Container: ACMU4829107 | Bkg: ACMB000014
   Customer:        SAMSUNG ELECTRONICS LOGISTICS (KR-1001)
   Port:            USLAX | Category: Dry Standard
   Overdue Days:    9 days
   Demurrage Net:   $1,080.00
   Escalation:      Container overdue days (9) exceeds standard 
                    7-day terminal threshold.
-----------------------------------------------------------------
🚨 [OPERATIONAL ALERT] Container: FCTU8912047 | Bkg: ACMB000042
   Customer:        TOYOTA TSUSHO CORPORATION (JP-2001)
   Port:            NLRTM | Category: Reefer
   Overdue Days:    11 days
   Demurrage Net:   $1,815.00
   Escalation:      High-value temperature-controlled cargo 
                    incurring extended port dwell penalties.
-----------------------------------------------------------------
```
</div>
</div>

---

## Architecture Walkthrough & Swappability Hand-Off Contract

<span class="tagline">"Demonstrating immediate business value while maintaining clean zero-friction swappability."</span>

<div class="cols">
<div class="card">
<div class="card-title">SELF-GUIDED WALKTHROUGH (~45–60 MIN)</div>

1. **Architecture Tour (10m):** Walk through 6 Medallion layers and Draw.io Tab 6.
2. **Shift-Left Join Demo (15m):** Query `gold_marts.fct_detention_demurrage`; demonstrate sub-second BI Engine speed without runtime join overhead.
3. **Live Transaction Mutation (15m):** Trigger `cdc_mutator.py`; show live updates in `v_realtime_booking` in real time.
4. **Time Travel Audit (10m):** Execute `fn_get_booking_as_of` showing state reconstruction.
5. **Reverse ETL Alerting (10m):** Run alert subscriber showcasing proactive operational escalation.
</div>
<div class="card">
<div class="card-title">5-MINUTE SCHEMA SWAPPABILITY CONTRACT</div>

- **Decoupled Staging Layer:** All downstream transformations reference `01_staging/stg_*.sqlx`.
- **Zero Pipeline Rewrites:** When actual sample extracts or schemas are provided, we simply update column mappings in `stg_*.sqlx`:
  ```sql
  -- Example: Mapping Acme's raw table columns
  SELECT
    BKG_NO AS booking_no,
    BKG_STS_CD AS booking_status_code,
    ...
  FROM ${ref("actual_acme_source_table")}
  ```
- **Instant Turnaround:** Everything in Silver, Gold, Looker, and Alerts immediately runs on actual ACME data without altering pipeline logic.
</div>
</div>
