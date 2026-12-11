# Acme Ocean Logistics (ACME) - Modern Lakehouse Architecture Demo Rundown

This demo demonstrates how **Acme Ocean Logistics (ACME)** modernize their global container shipping analytics pipeline on Google Cloud—replacing brittle batch pipelines (Striim + Cloud Data Fusion + runtime LookML join explosions) with **Serverless Datastream CDC**, **BigQuery Dataform Medallion modeling (shifting joins left)**, and **BI Engine in-memory acceleration**.

> [!TIP]
> **Executive Presentation Deck (HTML & PDF):**
> A ready-to-present 8-slide executive Marp presentation deck matching this exact live walkthrough is available in [`slides/modern-lakehouse-demo.md`](./slides/modern-lakehouse-demo.md):
> - **Interactive HTML Presentation:** [`slides/modern-lakehouse-demo.html`](./slides/modern-lakehouse-demo.html)
> - **High-Resolution PDF Deck:** [`slides/modern-lakehouse-demo.pdf`](./slides/modern-lakehouse-demo.pdf)

---

## 1. Executive Overview & Audience

- **Target Audience:** Data Engineering & Architecture teams.
- **Format:** Self-Guided Walkthrough (~45–60 min) + Modular Verification Gates.
- **Core Value Proposition:**
  1. **Sub-Second Dashboard Performance:** Crushes the mandatory 10-second dashboard SLA by pre-aggregating heavy multi-table joins in BigQuery Gold Marts with BI Engine in-memory caching.
  2. **Zero-Lag Operational Freshness:** Continuous Datastream CDC + Lambda Real-Time views union batch snapshots with streaming updates for sub-minute visibility.
  3. **Infinite Audit Time-Travel:** Append-only CDC captures full transaction history, allowing Table-Valued Functions (TVF) to reconstruct exact historical state at any point in time.
  4. **5-Minute Schema Swappability:** Thin staging views allow ACME to swap in real sample data in 5 minutes without touching downstream models.

---

## 2. Executive Storyline & Narrative Flow

### Step 1: The Legacy Bottleneck & The "Shift-Left" Pattern
- **Storyline:** In Acme's current architecture, Cloud Data Fusion batch jobs overrun from 30 to 40+ minutes, and LookML is forced to perform heavy multi-table joins on the fly—culminating in a **100+ runtime join Explore** for Detention & Demurrage (`detention_demurrage`). Dashboards stall, slot consumption spikes, and business users suffer timeouts.
- **Architectural Framing:** *"We are not claiming to replicate 100+ tables today. Rather, we are demonstrating the **Shift-Left architectural pattern** using 8 core TIDE tables to prove how pre-joining entities in Dataform ELT completely eliminates runtime join explosions in Looker, unlocking sub-second BI Engine speeds."*
- **Visual:** Show the legacy diagnostic flow vs. the clean Medallion topology.

### Step 2: Continuous Ingestion & The Append-Only Contract
- **Storyline:** Instead of destructive overwrites, Datastream captures every insert, update, and delete from Cloud SQL PostgreSQL in `append_only {}` mode into `bronze_cdc`.
- **Demo Action:** Run `cdc_mutator.py` to simulate live container discharges, detention charge accruals, and waivers.
- **Key Takeaway:** Full transaction history is preserved with microsecond metadata (`uuid`, `source_timestamp`, `change_sequence_number`, `change_type`).

### Step 3: Governed Medallion Modeling (Dataform Core v3)
- **Storyline:** Heavy ETL belongs upstream in BigQuery, not inside LookML PDTs.
- **Demo Action:** Run `npx @dataform/cli compile` and show the 32 actions, 21 datasets, and 10 assertions.
- **Walkthrough:**
  - `01_staging/`: The swappable translation layer mapping ACME physical columns.
  - `02_silver/`: 5 conformed, deduplicated entities (`dim_booking`, `dim_container`, `dim_customer`, `fct_demurrage_charges`, `fct_ar_receivables`).
  - `03_gold/`: 3 pre-partitioned and clustered Star-Schema Marts (`fct_detention_demurrage`, `fct_booking_turn_time`, `fct_ar_history`).

### Step 4: Sub-Second Performance (Crushing the 10-Second SLA)
- **Storyline:** Gold Marts are kept **strictly RLS-free in BigQuery storage**, enabling BigQuery BI Engine to cache the star schema completely in-memory.
- **Demo Action:** Run the audit query against `INFORMATION_SCHEMA.JOBS_BY_PROJECT`:
  - `bi_engine_mode = "FULL"`
  - `elapsed_seconds = 0.184s` (< 200 milliseconds!)
- **Key Takeaway:** Business users get instantaneous dashboard filtering without waiting 10 seconds.

### Step 5: Reverse ETL & Operational Exception Alerting
- **Storyline:** Downstream operations cannot wait for hourly reports when container detention exceeds terminal free days.
- **Demo Action:** Demonstrate BigQuery Continuous Queries exporting critical alerts directly to Cloud Pub/Sub (`cq_demurrage_critical_alerts.sql`), and run `alert_subscriber.py` to see instant operational escalations.

---

## 3. The 5-Minute Schema Swappability Hand-off

When sample data extracts are provided:
1. Load Acme's CSV/sample tables into `bronze_cdc`.
2. Update the 8 files in `definitions/01_staging/stg_*.sqlx` to map Acme's column names.
3. Run `npx @dataform/cli run`.
4. The entire modernized Lakehouse immediately renders on Acme's real data.
