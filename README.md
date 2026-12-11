# Modern Data Architecture & Lakehouse Reference Implementation

A production-grade, end-to-end reference implementation demonstrating Google Cloud's target Lakehouse architecture for enterprise data operations, global container shipping, and digital e-commerce telemetry.

This repository provides a working, executable alternative to legacy batch pipelines (custom CDC wrappers + Cloud Data Fusion + monolithic stored procedures + runtime LookML join explosions up to 100+ runtime joins / thousands of fields), proving how **Serverless Datastream CDC**, **Dataform Medallion modeling (shifting joins left)**, **HyperLogLog++ (`HLL_COUNT`) rollups**, and **BigQuery BI Engine** deliver real-time freshness, infinite time-travel, and sub-second dashboard performance.

* **Data Modeling, 10-Spoke Dataform & Anti-Duplication Q&A:** [`DATA_MODELING_AND_REPO_GOVERNANCE_GUIDE.md`](DATA_MODELING_AND_REPO_GOVERNANCE_GUIDE.md)
* **Streaming vs. Incremental Batch Migration Guide:** [`STREAMING_VS_BATCH_MIGRATION_GUIDE.md`](STREAMING_VS_BATCH_MIGRATION_GUIDE.md)

---

## 1. End-to-End Architecture Topology (14 Source $\to$ 12 Silver $\to$ 5 Gold | 72 Compiled Actions)

```mermaid
flowchart TD
    subgraph Source ["1. Source OLTP (TIDE & Mobile Telemetry on Cloud SQL)"]
        CSQL[("Cloud SQL (PostgreSQL v15)\n`cloudsql.logical_decoding = on`\n14 Tables (8 Maritime + 6 Mobile App):\nMaritime: `tide_bkg_master`, `tide_ecm_bkg_master`, `tide_bkg_cntr`,\n`tide_dmt_pck`, `tide_dmt_chg`, `tide_dmt_mnu`, `tide_ar_his`, `tide_user_lm`\nMobile App: `master_countries`, `master_features`, `user_profiles`,\n`mob_user_actions`, `mob_app_downloads`, `dmc_period`")]
        Mutator["Python Generators & Live CDC Mutator\n(`seed_data.py`, `seed_mobile_data.py`, `cdc_mutator.py`)"]
        Mutator -->|Seed & Live Transactions| CSQL
    end

    subgraph Ingestion ["2. Serverless 24/7 CDC Ingestion"]
        DS["Google Cloud Datastream\n(`acme-tide-cdc-stream` - Continuous pgoutput)\n`append_only {}` destination (`max_staleness = 0s`)"]
        CSQL -->|WAL Replication Slot| DS
    end

    subgraph Medallion ["3. BigQuery Medallion & Lambda Architecture (Dataform - 72 Actions)"]
        subgraph Bronze ["Bronze Layer (`bronze_cdc`)"]
            B1["14 Raw Append-Only CDC Tables\n+ `datastream_metadata` STRUCT\n(uuid, source_timestamp, change_sequence_number, change_type)"]
        end
        DS -->|Sub-Minute Stream| B1

        subgraph Staging ["Staging Layer (`definitions/01_staging`) & Shared UDFs (`00_udfs`)"]
            STG["15 Thin Staging Views (`stg_*`, `tide_shipment_bookings`) + 2 SQL UDFs\n(Standardizes source column names & casts;\n5-minute swappable adapter layer)"]
        end
        B1 --> STG

        subgraph Intermediate ["Intermediate Layer (`definitions/02_intermediate`)"]
            INT["3 Modular Domain Views (`int_*`)\n(`int_dmt_approved_waivers`, `int_booking_ecm_enriched`,\n`int_shipment_bookings_unioned` TIDE+BEACON facade)"]
        end
        STG --> INT

        subgraph Silver ["Silver Layer (`silver_conformed`)"]
            S1["12 Conformed Models + 22 Silver Assertions:\nType 1 Incremental (`fct_beacon_booking_incremental`),\nImmutable Event Fact (`fct_mobile_events`),\nSCD Type 2 (`dim_booking_scd2`), + 9 Conformed Entities"]
        end
        STG --> S1
        INT --> S1

        subgraph LambdaLayer ["Lambda Real-Time & Historical Replay"]
            LV["3 Real-Time Lambda Views\n`v_realtime_demurrage`, `v_realtime_booking`,\n`v_realtime_mobile_app_usage`\n(Unions Silver Batch + Fresh Bronze CDC with post-rank delete suppression)"]
            TVF["Historical Point-in-Time TVF\n`fn_get_booking_as_of(target_ts)`\n(Ad-hoc millisecond replay alongside SCD Type 2)"]
        end
        B1 --> LV
        B1 --> TVF
        S1 --> LV

        subgraph Gold ["Gold Layer (`gold_marts`)"]
            G1["5 Star-Schema Data Marts + 3 Gold Assertions (Strictly RLS-Free for BI Engine):\n1. `fct_detention_demurrage` (D&D Tariff & Waivers)\n2. `fct_booking_turn_time` (2-Hour SLA Adherence)\n3. `fct_booking_daily_snapshot` (Idempotent SCD2 + Date Spine Snapshot)\n4. `fct_ar_history` (Receivables Aging & Exposure)\n5. `fct_mobile_app_usage_mart` (Mobile App Telemetry Pattern + `HLL_COUNT.INIT`)"]
        end
        S1 --> G1
    end

    subgraph ReverseETL ["4. Real-Time Streaming & Reverse ETL"]
        CQ["BigQuery Continuous Query / Alert Monitor\n`cq_demurrage_critical_alerts`"]
        G1 --> CQ
        PS["Cloud Pub/Sub Topic\n`demurrage-alerts`"]
        CQ -->|Export Exception Events| PS
        Apps["Python Alert Listener (Operational Apps / Notifications)"]
        PS --> Apps
    end

    subgraph BI ["5. Consumption, LookML Extension & Pipeline Observability"]
        subgraph LookerSim ["Looker Explores Simulated in BigQuery (`looker_sim`)"]
            V1["Maritime Views: `v_demurrage_performance`,\n`v_turn_time_sla_pdt`, `v_ar_aging_risk`"]
            V2["Mobile App Views: `v_mobile_app_usage_explore`,\n`v_mobile_user_retention`"]
            V3["Pipeline Observability View: `v_pipeline_execution_audit`\n(Replaces legacy `legacy_sp_audit_log` stored procedure logs)"]
        end
        G1 --> V1
        G1 --> V2
        G1 --> V3

        BIE["BigQuery BI Engine + LookML `extends` & `access_filter`\n(Sub-Second In-Memory Acceleration)"]
        V1 --> BIE
        V2 --> BIE
        V3 --> BIE
    end
```

---

## 2. Mobile App Telemetry Pattern (4-Join Refactoring) & Architecture Alignment

This reference architecture establishes an incremental **Golden Template** starting with the **4-join Mobile App Usage pipeline (`mobile_app_usage` + `DMC_PERIOD`)** before refactoring larger 100+ table / 100+ runtime join models.

### A. Legacy 4-Join Pipeline vs. Shift-Left Dataform Architecture

| Legacy Artifact (Illustrative) | Legacy Bottleneck | Target Lakehouse Implementation (`02_dataform_medallion`) |
| :--- | :--- | :--- |
| **the legacy mobile usage stored procedure**<br>*(322-line monolithic stored procedure)* | Full `TRUNCATE TABLE` + `INSERT` rebuilds; mixes deduplication, country regex cleaning, 8 derived `IF(CONTAINS_SUBSTR(...))` flags, and `UNION ALL` in one script. | Modularized into **`stg_mobile_events`**, **`fct_mobile_events`** (Silver with 8 exact derived flags), **`fct_mobile_downloads`**, and **`fct_mobile_app_usage_mart`** (Gold). |
| **`mobile_app_usage.model` + `legacy_calendar_pdt.view`**<br>*(4 runtime joins in LookML)* | Joins `legacy_usage_mart` + `legacy_calendar_pdt` (`SELECT ... FROM DMC_PERIOD GROUP BY`) + `legacy_location_hierarchy` + `legacy_retention_view` + `legacy_user_id_view` on every Looker query. | **Pre-conformed in Gold (`fct_mobile_app_usage_mart`)**: `dim_calendar_period` (`DMC_PERIOD`) and `dim_country` (`rhq_code`) are joined upstream once. Looker queries **1 table with 0 runtime joins**. |
| **`CALL ...legacy_sp_audit_log('START'/'END'/'FAIL')`**<br>*(Manual TRY/CATCH logging table)* | Requires manual procedural boilerplate in every stored procedure to power Looker pipeline failure dashboards. | Replaced by **25 declarative Dataform Assertions** (`dataform_assertions.*`) and **`looker_sim.v_pipeline_execution_audit`** for automated Looker DataOps monitoring. |

### B. Answering the "10 Dashboard Tiles vs. Pre-Aggregation" Question (Daily Columnar Gold Mart + HyperLogLog++)

A core architectural design question addressed by this template is:
> *"How do we build a common pre-aggregation table when a dashboard contains 10 tiles generating distinct SQL queries across varying selected fields and time grains (Daily, Weekly, Monthly, Quarterly, Yearly) without losing distinct device/user count accuracy?"*

**Architectural Solution Implemented in `fct_mobile_app_usage_mart.sqlx`:**
1. **One Daily-Grain Columnar Gold Table (Not 10 Separate Tables):**
   - `fct_mobile_app_usage_mart` is partitioned by `event_date` and pre-enriched with all `DMC_PERIOD` fiscal/calendar hierarchy attributes (`calendar_year`, `calendar_year_quarter` e.g. `'2024Q1'`, `calendar_year_month`, `iso_year_week`) plus geographic hierarchy (`rhq_code`, `country_code`, `country_name`).
2. **Additive Sums + Mergeable HyperLogLog++ (`HLL_COUNT`) Sketches:**
   - Additive metrics (`total_clicks`, `total_p2p_searches`, `total_downloads_incl_apk`, `total_apk_downloads`) roll up via standard `SUM()`.
   - Non-additive distinct cardinalities (`COUNT(DISTINCT device_id)`) are pre-computed at the daily grain as binary sketches via `HLL_COUNT.INIT(device_id)`.
   - When any of the 10 dashboard tiles groups by **Week (`ISO_YRWK`)**, **Month (`BSE_YRMON`)**, **Quarter (`BSE_YRQTR`)**, **Year (`BSE_YR`)**, or **RHQ (`rhq_code`)**, Looker executes `HLL_COUNT.MERGE(distinct_devices_sketch)` in sub-second memory via BI Engine—achieving **0.0% error** against exact Silver `COUNT(DISTINCT)` without ever scanning raw event logs.

### C. The 3-Tier Data Exploration & Governance Framework

To prevent the anti-pattern of exposing thousands of fields and 100+ tables in a single uncontained Looker Explore:

| Tier | Target Persona & Use Case | BigQuery & Looker Architecture | Governance & Performance Guardrails |
| :--- | :--- | :--- | :--- |
| **Tier 1: Known Business KPIs & Executive Dashboards** | Executive & Operational Dashboards (e.g., D&D Overview, Mobile App Usage, 2-Hour Booking SLA). | **Gold Star Marts (`gold_marts.*`)** + Base LookML Views with `extends` refinements (`04_bi_studio/lookml_golden_template_example.lkml`). | **Zero runtime joins.** Strictly RLS-free in BigQuery storage to preserve **BI Engine sub-second (<1s) acceleration**; tenancy enforced via Looker `access_filter` + mandatory partition `always_filter`. |
| **Tier 2: Departmental / Themed Self-Service Explores** | Domain Analysts exploring within a bounded functional theme (e.g., Commercial Pricing, Customer Support, E-Commerce). | **Silver Conformed Entities (`silver_conformed.*`)** exposed via curated, domain-scoped Looker Explores (capped at `<= 4` conformed joins). | Protected by BigQuery Row-Level Security (RLS), Column-Level Security (CLS policy tags), and Dynamic Data Masking. |
| **Tier 3: Unknown Cross-Domain Discovery & AI Agents** | Data Scientists, Ad-Hoc Cross-Domain Discovery, and ADK / Gemini Enterprise Agents. | **Governed Sandbox / BigQuery Sharing (Analytics Hub) Linked Datasets** + End-User OAuth Token Passthrough. | Strictly isolated from production Looker Explores. Promoted to Tier 1 Gold Marts only through **Shift-Left Dataform PR Gatekeeper Review**. |

### D. Continuous Queries vs. Lambda Architecture & Cross-Layer Speed-Priority Deduplication

When shifting from scheduled batch stored procedures to real-time analytics, two distinct patterns are used depending on the workload (and directly answering whether complex queries are suitable as long as they are denormalized):

1. **BigQuery Continuous Queries (`03_streaming_alerts/`):**
   - **Transaction-Level Processing (Keep Lightweight Even If Denormalized):** Evaluates each arriving CDC event on the fly (`APPENDS()` TVF) and routes exceptions to **Cloud Pub/Sub**. Continuous queries should always stay lightweight and point-indexed regardless of denormalization so incoming transaction throughput never backlogs.
2. **Lambda Architecture (`02_dataform_medallion/definitions/04_lambda/v_realtime_*.sqlx`):**
   - **Why Complex Logic Works in Lambda (Pre-Computed Batch + Thin Denormalized Speed Layer):** Lambda tolerates complex business rules *because* the heavy multi-table joins are pre-materialized upstream in the **Batch Layer (`Silver`/`Gold`)**, while the **Speed Layer (`Bronze`)** stays thin and only evaluates the unmerged CDC delta (`datastream_metadata.source_timestamp > (SELECT COALESCE(MAX(cdc_source_timestamp), 0) FROM batch_silver)`).
   - **Why the Speed Filter Uses `datastream_metadata.source_timestamp` (and Constant Expressions for Partition Pruning):**
     - Under PostgreSQL default `REPLICA IDENTITY`, `DELETE` WAL tuples contain **only the primary key** (`id`); non-PK business columns (`created_at`, `event_date`) are `NULL`. Filtering `ranked_bronze_stream` on `datastream_metadata.source_timestamp` (which Datastream populates on every `INSERT`, `UPDATE`, and `DELETE` envelope) guarantees that both PK-only `DELETE` tombstones and `UPDATE`s to historical rows survive into the Speed layer.
     - Per official BigQuery documentation, dynamic scalar subqueries (`> (SELECT MAX(...) FROM batch_silver)`) act as row filters rather than static partition pruners. Physical **partition pruning** occurs via (a) consumer queries pushing constant date filters (`WHERE event_date >= DATE_SUB(CURRENT_DATE(), INTERVAL 7 DAY)`) down into partitioned `batch_silver` tables (`fct_mobile_events`, `fct_demurrage_charges`), and (b) pairing the Speed layer with a constant rolling window (`AND _PARTITIONTIME >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)`) on ingestion-partitioned Bronze tables.
   - **Cross-Layer Deduplication via Speed-Priority Anti-Join (`WHERE NOT EXISTS` on Batch):**
     - Instead of running a slow global `ROW_NUMBER()` across `Batch UNION ALL Speed` (`O(Batch + Speed)`), `ranked_bronze_stream` runs `ROW_NUMBER()` **only on the unmerged Speed delta** (`O(Speed)` window sort), ordering by `source_timestamp DESC`, zero-padded `change_sequence_number` segments (or `datastream_metadata.sort_keys[SAFE_OFFSET(0)] DESC` where configured), and a deterministic `change_type` tie-breaker (`DELETE` > `UPDATE-INSERT`/`UPDATE` > `INSERT` > `UPDATE-DELETE`) **before** filtering `DELETE` tombstones (`latest_speed_keys`).
     - The view `LEFT JOIN`s `batch_silver` onto the Speed delta to carry forward Silver-computed enrichments (such as approved manual demurrage waiver discounts and booking SLA flags) on real-time `UPDATE`s, reads `batch_silver` with `WHERE NOT EXISTS (SELECT 1 FROM latest_speed_keys s WHERE s.key = b.key)`, and `UNION ALL`s `latest_bronze_stream` (`WHERE cdc_change_type NOT IN ('DELETE', 'UPDATE-DELETE')`). *(In the demo DDL, `fct_mobile_events` and `fct_demurrage_charges` are partitioned by date and clustered on analytical dimensions while `dim_booking` is an unpartitioned dimension; for multi-TB mutable tables in production, add the primary key `event_id`/`charge_id`/`booking_no` to `clusterBy` to accelerate the `NOT EXISTS` anti-join. Out-of-order CDC records arriving with a `source_timestamp` older than the current Silver watermark are reconciled upon the next scheduled batch rebuild.)*

### E. BEACON vs. TIDE: Separated Streaming (Path C) & Incremental Batch (Path A)

For technical teams evaluating the migration from legacy TIDE (merge-mode CDC) to next-generation BEACON (append-only Bronze), refer to the comprehensive [STREAMING_VS_BATCH_MIGRATION_GUIDE.md](STREAMING_VS_BATCH_MIGRATION_GUIDE.md).

Key reference implementations:
1. **Path A (Scheduled Incremental Batch):** [`02_dataform_medallion/definitions/02_silver/fct_beacon_booking_incremental.sqlx`](02_dataform_medallion/definitions/02_silver/fct_beacon_booking_incremental.sqlx) implements a true partition-scoped `MERGE` with dynamic partition pruning (`updatePartitionFilter: "booking_created_date IN UNNEST(affected_booking_dates)"`), a 4-hour lookback watermark (`MAX(last_updated_ts) - INTERVAL 4 HOUR`), in-flight deduplication via `QUALIFY ROW_NUMBER() = 1`, and deletion suppression over the canonical booking contract.
2. **Path C (Real-Time Continuous Streaming):**
   - [`03_streaming_alerts/ddl_streaming_sinks.sql`](03_streaming_alerts/ddl_streaming_sinks.sql): DDL provisioning destination sink tables (`hot_beacon_mobile_events_stream`, `cq_mobile_activity_15m`, `cq_booking_container_matches`).
   - [`03_streaming_alerts/cq_demurrage_critical_alerts.sql`](03_streaming_alerts/cq_demurrage_critical_alerts.sql): Streams critical overdue demurrage exceptions directly from append-only Bronze (`APPENDS(TABLE bronze_cdc.public_tide_dmt_chg...)`) to Cloud Pub/Sub, filtering on post-image CDC records (`INSERT`, `UPDATE-INSERT`) with an idempotent `event_id`.
   - [`03_streaming_alerts/cq_beacon_hot_sink.sql`](03_streaming_alerts/cq_beacon_hot_sink.sql): Demonstrates stateless table-to-table continuous ingestion (`INSERT INTO ... SELECT FROM APPENDS(...)`) with real-time `JSON_VALUE` parsing.
   - [`03_streaming_alerts/cq_stateful_tumble_15m.sql`](03_streaming_alerts/cq_stateful_tumble_15m.sql): Implements stateful 15-minute tumbling window aggregations (`TUMBLE` TVF in Preview) on `_CHANGE_TIMESTAMP` with emit-on-close semantics.
   - [`03_streaming_alerts/cq_stateful_stream_join.sql`](03_streaming_alerts/cq_stateful_stream_join.sql): Implements stateful time-bounded stream-to-stream `INNER JOIN`s (Preview) between booking and container change streams.
3. **Physical Compute Isolation:** [`00_terraform/reservations_reference.tf.example`](00_terraform/reservations_reference.tf.example) shows how BigQuery Editions enforces physical slot reservation separation between `job_type = "CONTINUOUS"` (Streaming) and `job_type = "PIPELINE"` / `"QUERY"` (Batch Dataform & Looker BI).

---

## 3. Solutions to Acme's 7 Core Architectural Pain Points

| # | Pain Point (from Discovery Workshops) | Root Cause in Legacy Pipeline | Modern Target Solution in this Boilerplate |
| :---: | :--- | :--- | :--- |
| **1** | **Missing Change History & Time Travel** | CDC stream directly overwrites raw tables; `TRUNCATE + INSERT` destroys history. | **Datastream Append-Only (`append_only {}`)** preserves full transaction logs in `bronze_cdc`. Point-in-time TVF (`fn_get_booking_as_of`) reconstructs historical state. |
| **2** | **Batch Latency & Schedule Overruns** | Cloud Data Fusion batch jobs overrun from 30m to 40m+, missing schedules. | **Serverless Datastream** streams changes 24/7 with sub-minute latency into BigQuery. Transformations execute in-warehouse via **Dataform (SQLX)**. |
| **3** | **Unclear Layer Segregation** | Direct jump from raw data lake to bloated Data Marts without conformed entities. | **Formal Medallion Architecture**: Bronze (`14 CDC tables`) $\to$ Staging (`15 views` + `2 UDFs`) $\to$ Intermediate (`3 views`) $\to$ Silver (`12 conformed entities + 22 assertions`) $\to$ Gold (`5 Star Marts + 3 assertions`). |
| **4** | **LookML PDT vs. BigQuery Mart Confusion** | LookML used as an ELT engine with derived-table `GROUP BY` SQL (`legacy_calendar_pdt.view`). | **Shift-Left Governance**: Multi-table joins and `DMC_PERIOD` conforming move upstream to Dataform. LookML uses direct table references + `extends` layers. |
| **5** | **Failing the 10-Second Dashboard SLA** | Dashboards join 100+ tables on the fly; 10 tiles scan raw events repeatedly. | **Single Daily Columnar Gold Mart + `HLL_COUNT.MERGE` + BI Engine**: Serves all 10+ tiles across any time/geography grain in **<1 second**. |
| **6** | **Manual Pipeline Logging (`legacy_sp_audit_log`)** | Every stored procedure requires manual `TRY...CATCH` calls to `legacy_sp_audit_log`. | **Automated DataOps Observability**: 25 declarative Dataform assertions + `looker_sim.v_pipeline_execution_audit` monitor pipeline health automatically. |
| **7** | **No Reverse ETL / Real-Time Alerting** | Upstream operational systems cannot react to real-time threshold breaches. | **BigQuery Continuous Queries** stream stateless/stateful exceptions directly to **Cloud Pub/Sub** (`03_streaming_alerts/`). |

---

## 4. The 14 $\to$ 12 $\to$ 5 Medallion Progression (72 Compiled Actions)

> **Deep Dive:** See [`DATA_MODELING_AND_REPO_GOVERNANCE_GUIDE.md`](DATA_MODELING_AND_REPO_GOVERNANCE_GUIDE.md) for the complete guide covering shared JS macros & persistent UDFs, `02_intermediate` coexistence, the 3 Silver patterns (Type 1 `MERGE`, Event Fact, SCD Type 2), idempotent daily snapshots, multi-spoke Dataform governance, and LookML repo separation.

```
[14 Source Tables] -> [14 Bronze CDC] -> [15 Staging Views + 2 SQL UDFs] -> [3 Intermediate Views] -> [12 Silver Conformed + 22 Assertions] -> [5 Gold Star Marts + 3 Assertions]
```

### A. Source Tables (`01_source_oltp/schemas/`)
- **Maritime Baseline (`01_bookings.sql`, `02_demurrage.sql`, `03_ar_and_users.sql` - 8 Tables):**
  1. `tide_bkg_master` | 2. `tide_ecm_bkg_master` | 3. `tide_bkg_cntr` | 4. `tide_dmt_pck` | 5. `tide_dmt_chg` | 6. `tide_dmt_mnu` | 7. `tide_ar_his` | 8. `tide_user_lm`
- **Mobile App Telemetry & Enterprise Calendar (`04_mobile_app.sql` - 6 Tables):**
  9. `master_countries` (33 countries mapped to RHQs `APAC_SE`, `EMEA_EU`, `APAC_EA`, `AMER_NA`, `AMER_SA`, `EMEA_ME` including `IN -> EMEA_ME`)
  10. `master_features` (6 core mobile feature modules: Schedule Enquiry, Track & Trace, Eco Calculator, DND, VGM, Home)
  11. `user_profiles` (Registered customer accounts & legal entities)
  12. `mob_user_actions` (500 granular mobile clickstream & sustainability interaction events across 257 devices)
  13. `mob_app_downloads` (1,919 store download records across Android Google Play, iOS App Store, and China direct APK)
  14. `dmc_period` (366 synthetic calendar days for leap year 2024 generated deterministically in Python with `BSE_YR`, `BSE_YRQTR` `'2024Q1'`, `BSE_YRMON`, and deterministic ISO weeks for `BSE_YRWK`/`ISO_YRWK`)

### B. Silver Conformed Models (`02_dataform_medallion/definitions/02_silver/` - 12 Models)
- **Maritime:** `dim_booking`, `dim_booking_scd2` (**Pattern 3: SCD Type 2**), `dim_container`, `dim_customer`, `fct_beacon_booking_incremental` (**Pattern 1: Type 1 Incremental MERGE**), `fct_demurrage_charges`, `fct_ar_receivables`
- **Mobile & Shared:** `dim_country`, `dim_calendar_period`, `dim_mobile_user` (conforms registered users + guest device IDs), `fct_mobile_events` (**Pattern 2: Immutable Event Fact** with 8 shared `domain_rules` flags), `fct_mobile_downloads` (isolates China APK vs. official store downloads)

### C. Gold Star-Schema Data Marts (`02_dataform_medallion/definitions/03_gold/` - 5 Tables)
1. `fct_detention_demurrage`: Pre-joined container demurrage charges, contractual free days, and approved commercial waivers.
2. `fct_booking_turn_time`: Operational booking turnaround time measured against the 2-hour SLA target.
3. `fct_booking_daily_snapshot`: **State-Deterministic Periodic Snapshot Fact** joining `dim_booking_scd2` against a calendar date spine (`Asia/Singapore` end-of-day cutoff) on half-open `[valid_from, valid_to)` intervals (180-day active operational retention window).
4. `fct_ar_history`: Financial risk and overdue receivable aging buckets (`Current`, `1-30`, `31-60`, `60+`).
5. `fct_mobile_app_usage_mart`: **Mobile App Telemetry Unified Star Mart.** Combines `INTERACTION_EVENT` and `APP_STORE_DOWNLOAD` streams with `dim_calendar_period` (`DMC_PERIOD`) and `dim_country`, embedding `HLL_COUNT.INIT` sketches (`distinct_devices_sketch`, `distinct_users_sketch`) for sub-second multi-grain Looker rollups.

---

## 5. Native BigQuery Dataform Studio (Visual DAG & Cloud Console Inspection)

This repository targets **Native BigQuery Dataform Studio** in project `example-project-id`, enabling ACME stakeholders and architects to inspect the visual dependency graph, trace column-level lineage, and execute medallion runs directly in the Cloud Console:

- **Repository**: `acme-lakehouse-dataform` (`us-central1`)
- **Development Workspace**: `workspace-main` (Compiles **72 actions**: 44 datasets, 25 assertions, 3 operations)
- **Direct Console URL**: [ACME Dataform Studio Workspace](https://console.cloud.google.com/bigquery/dataform/locations/us-central1/repositories/acme-lakehouse-dataform/workspaces/workspace-main?project=example-project-id)

### Visual DAG & Layer Filtering by Tags
In the Dataform UI, open **Compiled Graph** to filter and run by medallion layer or domain spoke:
- `tags: ["staging"]` (15 views) — Thin source column mapping views (`stg_*` + `tide_shipment_bookings`).
- `tags: ["intermediate"]` (3 views) — Modular domain sub-processes & TIDE/BEACON coexistence (`int_*`).
- `tags: ["silver"]` (12 tables/incrementals + 2 UDFs + 22 silver assertions) — Conformed business entities across all 3 Silver patterns.
- `tags: ["gold"]` (5 tables/incrementals + 3 gold assertions) — Pre-joined star-schema data marts & state-deterministic daily snapshots (strictly RLS-free in storage for BI Engine).
- `tags: ["lambda"]` (3 views + 1 TVF) — Real-time streaming union views (`v_realtime_mobile_app_usage`, etc.) and point-in-time TVF.
- `tags: ["looker_sim"]` (6 views) — BI Engine accelerated semantic explores, retention cohorts, and `v_pipeline_execution_audit`.
- Domain Spoke Tags (`03_gold/` only): `spoke_booking`, `spoke_demurrage`, `spoke_ar`, `spoke_mobile` — run with `transitive_dependencies_included = false` after `wf_hub_shared_silver` (`staging`, `intermediate`, `silver`).

---

## 6. Quickstart & Verification

```bash
# Run the 6-gate end-to-end verification suite (Generators + Dataform 72-action compile + BigQuery Dry-Runs)
./verify_all.sh

# Execute full 6-stage cloud deployment (Terraform + Cloud SQL Seed + Datastream Sentinel + Dataform Run + Smoke Tests)
./deploy.sh
```
