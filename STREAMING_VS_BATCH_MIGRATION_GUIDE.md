# Acme Ocean Logistics (ACME) Modern Lakehouse Architecture
## BEACON vs. TIDE: Separated Streaming & Incremental Batch Migration Guide

**Target Audience:** Technical Architects, Data Engineering Leads, and Platform Teams  
**Author:** Google Cloud Customer Engineering (CE) & Solutions Architecture  
**Companion Assets:** `02_dataform_medallion/`, `03_streaming_alerts/`, `00_terraform/reservations_reference.tf.example`

---

## Executive Summary & Mental Model Alignment

Acme Ocean Logistics (ACME) is modernizing its enterprise analytics platform from the legacy **TIDE** operating environment to the next-generation **BEACON** cloud-native platform. During this transition, technical teams face three critical design questions:

1. **How do we evolve from TIDE merge-mode replication to BEACON append-only Bronze without rewriting downstream consumers twice?**
2. **How do we cleanly separate low-latency event-driven streaming (Continuous Queries) from high-throughput analytical batch modeling (Dataform)?**
3. **When is a pipeline an "easy" candidate for real-time streaming versus a "hard" case that must remain incremental batch?**

This guide provides the authoritative architecture blueprint, taxonomy, decision matrix, and production-tested sample code implemented in the companion repository `bigquery-medallion-lakehouse-demo`.

```
========================================================================================
                          ACME DUAL-SPEED LAKEHOUSE ARCHITECTURE
========================================================================================

 [ SOURCE OLTP ]
   TIDE (Legacy Oracle/Postgres)       BEACON (Next-Gen Cloud Microservices)
        │ (Datastream CDC)                   │ (Datastream CDC / Event Stream)
        ▼                                    ▼
 [ BRONZE CDC LAYER ]                  [ BRONZE CDC LAYER ]
   bronze_cdc.public_tide_* (Upsert)     bronze_cdc.public_beacon_* (Append-Only)
        │                                    │
        │ ⚠️ Cannot feed CQ                   ├───────────────────────────────────┐
        │                                    │                                   │
        ▼                                    ▼                                   ▼
 [ PATH A: Scheduled Batch ]           [ PATH B: Read-Time Lambda ]       [ PATH C: Continuous Stream ]
   Dataform Incremental MERGE            Silver Speed-Priority Anti-Join    BigQuery Continuous Query
   (Every 15-60 mins)                    (Point lookups <5 sec freshness)   (Seconds latency to Pub/Sub or Table)
        │                                    │                                   │
        ▼                                    ▼                                   ▼
 [ SILVER / GOLD MARTS ]               [ OPERATIONAL CONSUMERS ]          [ OPERATIONAL REVERSE ETL ]
   Unified Canonical Contract            Port Agents, Customer Service      Port Dispatchers, Webhooks,
   (Shared by TIDE & BEACON)             (On-Demand Freshness)              Automated D&D Invoicing, Hot Sinks
        │
        ▼
 [ LOOKER SEMANTIC LAYER ]
   Explore / PDT rewired ONCE!
========================================================================================
```

---

## Section 1: TIDE vs. BEACON Architecture & Coexistence

### 1.1 Why TIDE Merge-Mode Replicas Cannot Stream

In Acme's existing **TIDE** deployment, Google Cloud Datastream was configured in **Merge Mode** (UPSERT). Datastream applies incoming CDC events directly into destination BigQuery tables via in-place `MERGE` statements. 

While merge mode maintains an up-to-date snapshot of the operational table, it imposes a hard architectural constraint:
* **In-place mutations destroy change history:** An `UPDATE` overwrites the existing row in storage. The prior state (before-image) and the discrete update transaction boundary are lost.
* **Continuous Queries require change streams:** BigQuery Continuous Queries (`APPENDS(TABLE ...)`) read the historical delta stream. BigQuery documentation explicitly classifies CDC-upsert / merge-mode tables as **unsupported continuous query sources**.
* **Root cause of pipeline latency:** TIDE pipeline slowness is **not** caused by Datastream ingestion (which operates in seconds). The bottleneck is the downstream **Data Fusion** modeling layer, where heavy Spark/Dataproc clusters spin up to run multi-hour batch SQL procedures across unpartitioned tables.

### 1.2 How BEACON Append-Only Bronze Unlocks Dual-Speed Processing

In the target **BEACON** architecture, Datastream is configured in **Append-Only Mode**. Every source database transaction (`INSERT`, `UPDATE-INSERT`, `UPDATE-DELETE`, `DELETE`) is appended as an immutable record with:
* `datastream_metadata.source_timestamp`: Wall-clock epoch timestamp at source commit.
* `datastream_metadata.change_sequence_number`: Monotonically increasing CDC sequence order.
* `datastream_metadata.change_type`: Discrete CDC operation tag.

Append-only Bronze provides two independent consumption vectors from a single raw storage footprint:
1. **Batch Modeling (Path A):** Dataform schedules partition-scoped deduplication (`QUALIFY ROW_NUMBER() = 1`) into Silver dimensions and facts.
2. **Continuous Streaming (Path C):** Continuous Queries read `APPENDS(TABLE bronze_cdc...)` directly from the append log, evaluating rules in memory as rows land, completely independent of batch schedules.

### 1.3 Why BEACON ETL Belongs in Dataform SQLX (Not Cloud Data Fusion)

The target architectural diagram originally annotated the BEACON container as *"Data Modelling (Datafusion)"*. We strongly recommend **retiring Cloud Data Fusion in favor of native BigQuery Dataform SQLX**:

| Dimension | Cloud Data Fusion (Current TIDE) | BigQuery Dataform (Target BEACON) | Architectural Impact |
|---|---|---|---|
| **Execution Engine** | Ephemeral Dataproc Spark clusters | Native BigQuery Slots (`PIPELINE` / `QUERY`) | Eliminates 5-10 min VM cluster provisioning overhead per run. |
| **Data Movement** | Extracts data to GCS temp, runs in Spark, writes back to BQ | Zero data movement: 100% in-engine pushdown ELT | Slashing network egress and intermediate serialization I/O. |
| **License & TCO** | Cloud Data Fusion instance cost + Dataproc compute VMs | Included with BigQuery Editions (Zero additional license cost) | Prevents paying double for Spark compute + BigQuery storage. |
| **Version Control & CI/CD** | Complex JSON pipelines in UI; fragile Git sync | Native SQLX files in Git (`main` / `feature`) with CLI testing | Versioned, code-reviewed, unit-tested DAG pipelines. |
| **Transformation Code** | Wraps basic SQL in heavy Spark stages | Pure GoogleSQL with Javascript helper macros (`includes/`) | Standardized data engineering without Scala/PySpark maintenance. |

### 1.4 The Shared Gold Contract: Rewire Looker Once

Because BEACON is a new source application that will be introduced incrementally across vessel trades, **TIDE and BEACON will coexist for months or years**. 

If teams build a separate reporting pipeline for BEACON, Looker Explores and executive dashboards would have to be duplicated or rewritten twice. Instead, we establish a **Shared Canonical Contract**:

```
 [ TIDE CDC ]   ──> [ stg_tide_bookings ]   ──┐
                                              ├──> [ fct_booking (Silver) ] ──> [ Gold Mart ] ──> [ Looker PDT ]
 [ BEACON CDC ] ──> [ stg_beacon_bookings ] ──┘
```

1. **Source-Specific Staging Views (`01_staging/`):** Map source-specific table columns (e.g. TIDE `bkg_no`, `bkg_sts_cd`, `cust_cnt_cd` vs. BEACON `booking_uuid`, `status_code`, `customer_id`) into standardized canonical columns.
2. **Unified Conformed Silver & Gold Models (`02_silver/`, `03_gold/`):** Consume the staging abstractions. The downstream business logic (turnaround time calculation, SLA target validation, container dwell time) is written once.
3. **Zero Looker Churn:** Looker Explores query `gold_marts.fct_booking_turn_time` and `gold_marts.fct_detention_demurrage`. When a trade lane migrates from TIDE to BEACON at the source, only the staging routing view changes. LookML models require **zero modifications**.

---

## Section 2: How Streaming and Batch Are Separated (Code Walkthrough)

To prevent the streaming path from being chained behind batch execution, the repository separates execution into distinct codebases and compute pools:

### 2.1 Path A: Scheduled Incremental Batch (`fct_beacon_booking_incremental.sqlx`)

Located in [`02_dataform_medallion/definitions/02_silver/fct_beacon_booking_incremental.sqlx`](./02_dataform_medallion/definitions/02_silver/fct_beacon_booking_incremental.sqlx), this model implements a **true incremental partition-scoped MERGE with dynamic partition pruning**:

```javascript
config {
  type: "incremental",
  schema: "silver_conformed",
  name: "fct_beacon_booking_incremental",
  uniqueKey: ["booking_id"],
  bigquery: {
    partitionBy: "booking_created_date",
    clusterBy: ["booking_status", "shipper_party_id"],
    updatePartitionFilter: "booking_created_date IN UNNEST(affected_booking_dates)"
  }
}

pre_operations {
  -- Dynamic watermark with arrival-time safety lookback window
  DECLARE watermark_ts TIMESTAMP DEFAULT (
    ${when(incremental(),
      `SELECT TIMESTAMP_SUB(COALESCE(MAX(last_updated_ts), TIMESTAMP('2020-01-01 00:00:00 UTC')), INTERVAL 4 HOUR) FROM ${self()}`,
      `TIMESTAMP('2020-01-01 00:00:00 UTC')`)}
  );

  -- Dynamic partition pruning: derive exact target partitions affected by incoming CDC batch
  DECLARE affected_booking_dates ARRAY<DATE> DEFAULT (
    ${when(incremental(),
      `SELECT COALESCE(ARRAY_AGG(DISTINCT booking_created_date IGNORE NULLS), [CURRENT_DATE()]) FROM ${ref("tide_shipment_bookings")} WHERE last_updated_ts >= watermark_ts`,
      `[CURRENT_DATE()]`)}
  );
}

SELECT
  booking_id,
  booking_status,
  booking_office_code,
  shipper_party_id,
  customer_party_id,
  consignee_party_id,
  origin_port_code,
  destination_port_code,
  vessel_code,
  voyage_no,
  booking_created_date,
  booking_created_at,
  booking_updated_at,
  last_updated_ts,
  datastream_metadata.change_type AS cdc_change_type,
  datastream_metadata.source_timestamp AS cdc_source_timestamp,
  CURRENT_TIMESTAMP() AS dwh_updated_at
FROM
  ${ref("tide_shipment_bookings")}
${when(incremental(), `WHERE last_updated_ts >= watermark_ts`)}
QUALIFY
  ROW_NUMBER() OVER (
    PARTITION BY booking_id
    ORDER BY
      last_updated_ts DESC,
      datastream_metadata.change_sequence_number DESC
  ) = 1
  AND COALESCE(datastream_metadata.change_type, 'INSERT') != 'DELETE'
```

#### Why Dynamic Partition Pruning Is Essential:
* **The Static Filter Trap:** Bookings are partitioned by `booking_created_date`, but status updates can arrive weeks after creation (`last_updated_ts`). A static `booking_created_date >= CURRENT_DATE() - 7` filter in `updatePartitionFilter` would fail to match a 30-day-old booking in the MERGE `ON` clause, causing BigQuery to insert a duplicate `booking_id`!
* **The Dynamic Solution (`affected_booking_dates`):** In `pre_operations`, Dataform inspects the incoming CDC records arrived since `watermark_ts` and aggregates their distinct `booking_created_date` values into `affected_booking_dates`. Passing `booking_created_date IN UNNEST(affected_booking_dates)` to `updatePartitionFilter` ensures BigQuery locks and updates only the partitions that actually received modifications, matching 100% of historical updates while pruning untouched partitions.
* **Watermark Arrival-Time Lookback:** Derives `watermark_ts` from `MAX(last_updated_ts) - INTERVAL 4 HOUR`. Even if network latency delays a batch of CDC events by 2 hours, they fall within the lookback window and are merged seamlessly without data loss.
* **In-Flight CDC Deduplication:** Sorts candidate records by `last_updated_ts DESC` and `change_sequence_number DESC`, keeping rank 1 and suppressing `DELETE` tombstones before merging.

---

### 2.2 Path B: Read-Time Silver Lambda View (`v_realtime_booking.sqlx`)

Located in [`02_dataform_medallion/definitions/04_lambda/v_realtime_booking.sqlx`](./02_dataform_medallion/definitions/04_lambda/v_realtime_booking.sqlx), this model implements a **virtual speed-priority anti-join** for point lookups:

* **What it reads:** Compacted Silver batch table + uncompacted fresh Bronze CDC events arrived since the Silver watermark.
* **How it reconciles:**
  1. Ranks fresh Bronze records arrived after Silver's `MAX(cdc_source_timestamp)`.
  2. Emits batch Silver rows **excluding** any key modified in the fresh stream (`WHERE NOT EXISTS (...)`).
  3. Appends the fresh winners (excluding DELETE tombstones).
* **Boundaries:** This pattern is designed for **single-entity lookups** (e.g. a customer service representative searching for container `ACMU4829107` to see the live gate-out status right now). It is **not** suitable for high-concurrency dashboards or multi-table star joins due to the runtime view computation cost.

---

### 2.3 Path C: Write-Time BigQuery Continuous Queries (`03_streaming_alerts/`)

BigQuery Continuous Queries (`--continuous=true`) process append-only streams continuously and export results to Cloud Pub/Sub or hot BigQuery tables. The demo includes both **stateless per-event streaming** and **stateful streaming in Preview**:

#### A. Sink DDL Prerequisite (`ddl_streaming_sinks.sql`)
BigQuery Continuous Queries cannot contain `CREATE TABLE` DDL statements in the continuous execution script. Run [`03_streaming_alerts/ddl_streaming_sinks.sql`](./03_streaming_alerts/ddl_streaming_sinks.sql) once to provision the destination tables (`hot_beacon_mobile_events_stream`, `cq_mobile_activity_15m`, `cq_booking_container_matches`).

#### B. Stateless Reverse ETL to Pub/Sub (`cq_demurrage_critical_alerts.sql`)
Located in [`03_streaming_alerts/cq_demurrage_critical_alerts.sql`](./03_streaming_alerts/cq_demurrage_critical_alerts.sql):
* Reads `APPENDS(TABLE bronze_cdc.public_tide_dmt_chg, ...)` directly (decoupled from batch Gold marts).
* Filters post-images only: `COALESCE(datastream_metadata.change_type, 'INSERT') IN ('INSERT', 'UPDATE-INSERT')`.
* Emits an idempotent `event_id` combining primary key and `_CHANGE_TIMESTAMP` to Cloud Pub/Sub for downstream subscriber deduplication.

#### C. Stateless Table-to-Table Streaming Sink (`cq_beacon_hot_sink.sql`)
Located in [`03_streaming_alerts/cq_beacon_hot_sink.sql`](./03_streaming_alerts/cq_beacon_hot_sink.sql):
* Continuously inserts parsed mobile events into `silver_conformed.hot_beacon_mobile_events_stream`.
* Performs real-time JSON extraction (`JSON_VALUE(extra, '$.screen_name')`) and single-event filtering without waiting on Dataform batch schedules.

#### D. Stateful Tumbling Window Aggregation — Preview (`cq_stateful_tumble_15m.sql`)
Located in [`03_streaming_alerts/cq_stateful_tumble_15m.sql`](./03_streaming_alerts/cq_stateful_tumble_15m.sql):
* Utilizes BigQuery's native `TUMBLE(TABLE mobile_events, "bq_changed_ts", INTERVAL 15 MINUTE)` TVF.
* Aggregates event volume, search count, and `APPROX_COUNT_DISTINCT(device_id)` over fixed 15-minute windows on `_CHANGE_TIMESTAMP` (window size ≤ 24h).
* **Emit-on-close:** Windows emit when events with `_CHANGE_TIMESTAMP >= window_end` arrive.

#### E. Stateful Stream-to-Stream Time-Bounded Join — Preview (`cq_stateful_stream_join.sql`)
Located in [`03_streaming_alerts/cq_stateful_stream_join.sql`](./03_streaming_alerts/cq_stateful_stream_join.sql):
* Evaluates an `INNER JOIN` between two append-only streams (`APPENDS(bkg_master)` and `APPENDS(bkg_cntr)`).
* The join condition bounds `cntr._CHANGE_TIMESTAMP BETWEEN (bkg._CHANGE_TIMESTAMP - INTERVAL 10 MINUTE) AND (bkg._CHANGE_TIMESTAMP + INTERVAL 30 MINUTE)`.
* Filters `change_type = 'INSERT'` on both sides to prevent cross-product bursts.

---

### 2.4 Physical Compute Isolation via BigQuery Reservations

In BigQuery Editions, compute separation between Streaming and Batch is **enforced physically by the platform**, not just by convention:

> **BigQuery Editions Rule:** Continuous Query assignments (`job_type = "CONTINUOUS"`) cannot share a reservation with other job types (`QUERY` or `PIPELINE`).

Located in [`00_terraform/reservations_reference.tf.example`](./00_terraform/reservations_reference.tf.example):

```hcl
# 1. BATCH & BI RESERVATION (Dataform & Looker)
resource "google_bigquery_reservation" "batch_and_bi_slots" {
  name          = "res-batch-and-bi"
  edition       = "ENTERPRISE"
  slot_capacity = 100
  autoscale { max_slots = 300 }
}

resource "google_bigquery_reservation_assignment" "dataform_batch" {
  reservation = google_bigquery_reservation.batch_and_bi_slots.id
  job_type    = "PIPELINE"
}

resource "google_bigquery_reservation_assignment" "looker_bi" {
  reservation = google_bigquery_reservation.batch_and_bi_slots.id
  job_type    = "QUERY"
}

# 2. CONTINUOUS STREAMING RESERVATION (Continuous Queries)
resource "google_bigquery_reservation" "continuous_streaming" {
  name              = "res-continuous-streaming"
  edition           = "ENTERPRISE"
  slot_capacity     = 100
  ignore_idle_slots = true # Total physical isolation
}

resource "google_bigquery_reservation_assignment" "cq_streaming" {
  reservation = google_bigquery_reservation.continuous_streaming.id
  job_type    = "CONTINUOUS"
}
```

This guarantees that a heavy Dataform batch rebuild or an executive Looker query surge can **never starve streaming alerts**, and continuous queries can never degrade dashboard performance.

---

## Section 3: Decision Matrix: When Is Real-Time Migration Easy vs. Hard?

### 3.1 The 4-Path Architecture Taxonomy

| Path | Processing Model | Latency | Primary Use Case | ACME Example | Hard Constraints / Limitations |
|---|---|---|---|---|---|
| **Path A: Incremental Batch** *(Default)* | Scheduled Dataform MERGE (every 15–60 min) | 15–60 min | Enterprise dashboards, multi-table star joins, financial rollups, regulatory reporting | Turn-Time Mart (`fct_booking_turn_time`), D&D Mart, AR History (`fct_ar_history`) | Not real-time (sub-minute). Latency bounded by scheduling frequency. |
| **Path B: Read-Time Lambda View** | Dynamic SQL view combining Silver + unmerged Bronze tail | < 5 sec | Point lookups on single entities where a human requires latest live state | Live Booking Status (`v_realtime_booking`), Live Container Dwell | High compute cost on full table scans; cannot handle complex cross-domain multi-table joins or high QPS dashboards. |
| **Path C: Write-Time Continuous Query** | In-engine Continuous Query (`APPENDS`) exporting to Pub/Sub or hot table | Seconds (real-time) | Single-event alerting, operational threshold monitoring, reverse ETL, and Preview stateful streaming (`TUMBLE` ≤24h, Stream-to-Stream `INNER JOIN`) | Demurrage Critical Overdue Alerts (`cq_demurrage_critical_alerts.sql`), Mobile Activity Window (`cq_stateful_tumble_15m.sql`) | **No navigation window functions (`ROW_NUMBER`, `LEAD`), no NOT EXISTS, no stream-to-static joins, no custom UDFs, at-least-once delivery**. |
| **Path D: Complex Workloads Kept in Batch (`Path A`)** | Refactored into scheduled incremental batch Dataform models; Cloud Dataflow reserved for external stateful requirements | 15–60 min batch (or sub-second if Dataflow) | Complex multi-join historical procedures, wall-clock aging calculations, financial period close | AR History (multi-thousand-line legacy batch procedure) | Kept in Path A batch. Cloud Dataflow is used only when stateful streaming strictly requires capabilities outside CQ (custom event-time watermarks, sliding/session windows, >24h state). |

---

### 3.2 The 5-Question Easy vs. Hard Checklist

When an engineering team proposes migrating an existing batch workload to real-time streaming, evaluate these 5 questions in strict order (**YES = Easy / Path C; NO = Hard / Path A or D**):

```
                  ┌─────────────────────────────────────────────────────────────┐
                  │ 1. Is the source an append-only event stream? (BEACON Bronze)│
                  └──────────────────────────────┬──────────────────────────────┘
                                                 │
                                 YES             │             NO (TIDE Merge-Mode)
                                  │              └───────────────────────────────► 🛑 CANNOT STREAM (Path A Batch Only)
                                  ▼
                  ┌─────────────────────────────────────────────────────────────┐
                  │ 2. Is logic stateless or supported by Preview CQ primitives?│
                  │    (Stateless per-row, TUMBLE ≤24h, or Stream-Stream JOIN)  │
                  └──────────────────────────────┬──────────────────────────────┘
                                                 │
                                 YES             │             NO (Needs ROW_NUMBER, LEAD, NOT EXISTS, UDFs)
                                  │              └───────────────────────────────► ⚠️ Use Path B (Lambda) or Path D (Dataflow)
                                  ▼
                  ┌─────────────────────────────────────────────────────────────┐
                  │ 3. Is the rule free of static dimension table joins?        │
                  │    (No stream-to-static joins in Continuous Queries)        │
                  └──────────────────────────────┬──────────────────────────────┘
                                                 │
                                 YES             │             NO (Needs Customer/Port Dim Lookup)
                                  │              └───────────────────────────────► ⚠️ Enrich downstream in consumer service
                                  ▼
                  ┌─────────────────────────────────────────────────────────────┐
                  │ 4. Is the rule purely EVENT-TRIGGERED?                      │
                  │    (Unaffected by wall-clock time passing without events)   │
                  └──────────────────────────────┬──────────────────────────────┘
                                                 │
                                 YES             │             NO (Clock-Driven Aging: CURRENT_DATE - due_date)
                                  │              └───────────────────────────────► 🛑 CANNOT STREAM (Path A Batch Only)
                                  ▼
                  ┌─────────────────────────────────────────────────────────────┐
                  │ 5. Can downstream consumer handle at-least-once duplicates? │
                  │    (Using event_id composite key deduplication)             │
                  └──────────────────────────────┬──────────────────────────────┘
                                                 │
                                 YES             │             NO (Requires strict Exactly-Once)
                                  │              └───────────────────────────────► ⚠️ Add idempotency store or use Dataflow
                                  ▼
                          🎉 EASY CONTINUOUS QUERY CANDIDATE (Path C)
```

#### Detailed Breakdown of the 5 Gates:
1. **Append-Only Source:** `YES` -> BEACON Bronze CDC (`APPENDS`) retains change history. `NO` -> TIDE merge-mode mutates in place, blocking change streaming (`Path A` only).
2. **Stateless Logic or Supported Preview CQ Primitives:** `YES` -> Single-row condition (e.g. `ovr_dys >= 7`), `TUMBLE(..., INTERVAL <= 24 HOUR)` on `_CHANGE_TIMESTAMP`, time-bounded Stream-to-Stream `INNER JOIN`, or `UNION ALL`. `NO` -> Cross-row navigation window functions (`ROW_NUMBER() OVER`, `LEAD() OVER`), `NOT EXISTS` anti-joins, custom UDFs, or unbounded sliding windows (`Path B` Lambda or `Path D` Dataflow).
3. **Zero Static Dimension Joins:** `YES` -> All required routing IDs exist on the event payload. `NO` -> Continuous Queries do not support stream-to-static table joins; static dimension lookups must be performed downstream by the consumer microservice or in scheduled batch (`Path A`).
4. **Purely Event-Triggered (Not Clock-Driven):** `YES` -> Triggered when an OLTP transaction writes an insert or update. `NO` -> Clock-driven metrics (e.g. invoice aging buckets `CURRENT_DATE() - inv_due_dt`) change passively as time passes without incoming CDC events; requires scheduled batch (`Path A`).
5. **At-Least-Once Tolerance:** `YES` -> Consumer microservices or Pub/Sub subscribers deduplicate via `event_id`. `NO` -> Exactly-once requirements necessitate stateful Apache Beam on Cloud Dataflow (`Path D`).

---

### 3.3 Deep Dive: Why the Legacy AR History Procedure Must Stay in Batch

Acme's Accounts Receivable History build is a **multi-thousand-line legacy AR-history stored procedure (not included) requiring 40+ minutes of batch runtime**. Stakeholders frequently ask: *"Can we stream AR History in real-time?"*

The answer is **No — AR History is a textbook Path D candidate that must remain scheduled incremental batch (`Path A`)**. Here is why:

1. **Passive Time Aging & Custom UDFs:**
   * *Legacy Constraint:* Aging is computed against wall-clock time via a custom timezone UDF.
   * *Streaming Failure:* Aging changes every midnight **even when no database transaction occurs**. Continuous Queries only trigger on incoming stream events; an unpaid invoice does not emit a CDC event when it turns 31 days overdue. Furthermore, BigQuery Continuous Queries strictly prohibit custom UDFs.
2. **Analytic Navigation Functions Across Full History:**
   * *Legacy Constraint:* Next-event lookahead uses a partitioned analytic window function across historical rows.
   * *Streaming Failure:* BigQuery Continuous Queries explicitly prohibit navigation window functions (`LEAD`, `LAG`, `ROW_NUMBER`).
3. **Multi-Table Intermediate Staging & Truncations:**
   * *Legacy Constraint:* Multi-pass table truncations and reloads join over 15 static dimension and accounting reference tables.
   * *Streaming Failure:* Continuous queries do not support stream-to-static joins or intermediate temporary staging tables.

#### The Modern Lakehouse Remediation for AR History:
Do not attempt to force AR History into streaming. Instead, **solve the 40-minute runtime by refactoring AR History within batch (`Path A`)**:
* **Incrementally Merge Immutable Facts into Silver:** Ingest invoice transactions, payment lines, and credit adjustments into `silver_conformed.fct_ar_receivables` using Dataform `type: "incremental"` with partition-scoped `MERGE`. New transactions merge in seconds.
* **Calculate Wall-Clock Aging Dynamically at Read Time:** Rather than baking static aging snapshots into physical historical tables via 40-minute stored procedures, compute `CURRENT_DATE() - inv_due_dt` aging buckets (`0–30`, `31–60`, `61–90`, `90+` days) dynamically in the **Gold Mart (`gold_marts.fct_ar_history`)** or directly within the **LookML semantic view**. BigQuery BI Engine accelerates these dynamic aggregations in sub-seconds.
* **Result:** Slashes batch execution from 40 minutes to under 2 minutes, provides always-current aging as of query execution time, and maintains 100% accounting fidelity without fragile streaming workarounds.

---

## Section 4: BigQuery Gold Mart vs. Looker PDT Materialization Guideline

A common architectural pain point (Pain Point #5) is determining **where data transformations should be materialized**: inside BigQuery Gold Marts (via Dataform) versus inside Looker Persistent Derived Tables (PDTs) versus runtime LookML Views.

### 4.1 Decision Framework

```
                          Where should transformation logic live?
                                            │
               ┌────────────────────────────┴────────────────────────────┐
               ▼                                                         ▼
    Is this transformation consumed                           Is this transformation strictly
    by MULTIPLE tools or teams?                               for ACME Looker Explore / Dashboard?
    (Looker, Data Science, APIs, Reverse ETL)                               │
               │                                            ┌────────────┴────────────┐
               ▼                                            ▼                         ▼
    ┌───────────────────────────┐                  Does query take >10s      Does query return
    │   BIGQUERY GOLD MART      │                  to aggregate on raw data? in <3 seconds?
    │       (Dataform)          │                           │                         │
    └───────────────────────────┘                           ▼                         ▼
                                                   ┌─────────────────┐       ┌─────────────────┐
                                                   │   LOOKER PDT    │       │   LOOKML VIEW   │
                                                   │ (Pre-Aggregate) │       │  (Real-Time)    │
                                                   └─────────────────┘       └─────────────────┘
```

### 4.2 Responsibility Matrix

| Capability / Attribute | BigQuery Gold Mart (Dataform) | Looker PDT (Persistent Derived Table) | LookML View (Virtual Query) |
|---|---|---|---|
| **Primary Purpose** | Enterprise single version of the truth; conformed star-schema data marts | Acceleration layer for heavy Looker dashboards and explore queries | Semantic definitions, dimensions, measures, drill paths, and join graphs |
| **Materialization** | Permanent BigQuery physical table (`gold_marts.*`) | Scratch dataset physical table (`looker_scratch.LR_*`) managed by Looker SA | No table created; translated into dynamic SQL `SELECT` at runtime |
| **Refresh Trigger** | Scheduled Dataform workflow / Airflow DAG / Cloud Composer | `datagroup_trigger` (polling `sql_trigger_value`), `persist_for`, or user rebuild | On demand when dashboard opens or user clicks "Run" |
| **Reusability** | **Universal:** Consumed by Looker, Datashare, Python notebooks, Vertex AI, APIs | **Looker-Only:** Accessible only within Looker connection | **Looker-Only:** Scoped to LookML Explores |
| **Governance & Lineage** | Full Knowledge Catalog lineage, IAM dataset ACLs, column tags | Ephemeral scratch storage; hidden from enterprise data catalog | Lineage defined via LookML repository |
| **When to Use** | 1. Cross-departmental facts & dimensions.<br>2. Joins exceeding 5+ tables.<br>3. Tables shared with external partners.<br>4. Transformations requiring complex deduplication. | 1. Aggregating millions of fact rows into daily summary metrics for a dashboard.<br>2. Dynamic PDTs driven by Liquid user filter parameters.<br>3. Rapid prototyping before promoting to Gold. | 1. 1:1 mapping over Gold marts.<br>2. Lightweight business logic (case statements, simple formatting).<br>3. Dimension joins powered by BI Engine. |
| **Anti-Patterns** | Writing report-specific one-off aggregation tables that only one person reads. | Building deep 5-tier nested PDT DAGs in Looker that duplicate ETL modeling. | Joining 100+ normalized raw tables at query time, resulting in 5-minute dashboard load times. |

---

## Section 5: Implementation Checklist & Next Steps

1. **Verify Sandbox Deployment:**
   ```bash
   # Test Dataform Medallion Compilation (0 errors across 72 actions)
   cd 02_dataform_medallion
   npx @dataform/cli compile

   # Dry-run Dataform Incremental Model
   npx @dataform/cli run --default-database=example-project-id --dry-run --tags beacon_incremental

   # Deploy Streaming Sink Tables (DDL)
   bq query --project_id=example-project-id --use_legacy_sql=false < 03_streaming_alerts/ddl_streaming_sinks.sql

   # Verify Continuous Queries (Dry-Run)
   bq query --project_id=example-project-id --use_legacy_sql=false --dry_run < 03_streaming_alerts/cq_beacon_hot_sink.sql

   # Test Reverse ETL Alert Publisher
   python3 03_streaming_alerts/sandbox_alert_publisher.py --verify
   ```

2. **Target Architecture Walkthrough:**
   * **Present the Two Clocks mental model:** Scheduled batch models state; streaming reacts to events.
   * **Demonstrate the Shared Contract:** Prove that migrating from TIDE to BEACON requires zero Looker Explore changes.
   * **Deliver the AR History answer:** Present why AR History stays batch, and demonstrate how Dataform cuts runtime from 40m to <2m.
