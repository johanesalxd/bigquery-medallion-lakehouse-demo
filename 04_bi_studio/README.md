# BI Consumption & Looker Studio Setup Guide

This guide details how to connect **Looker Studio** (or Looker (Google Cloud core)) directly to the **Gold Data Marts** in BigQuery, and how to verify that **BigQuery BI Engine** accelerates query response times to **sub-second (<1s)** latency—comfortably surpassing Acme's 10-second dashboard SLA requirement.

---

## 1. Why Gold Marts Replace Looker PDTs

In Acme's legacy architecture:
- Data Fusion loaded data into BigQuery.
- LookML models contained massive ELT logic, including **100+ runtime joins** in a single Explore (`detention_demurrage`), or chained Persistent Derived Tables (PDTs) that took hours to rebuild.
- Dashboards frequently timed out or exceeded the 10-second SLA.

In the Target Architecture:
- Dataform builds conformed **Gold Star-Schema Marts** (`gold_marts.fct_detention_demurrage`, `fct_booking_turn_time`, `fct_ar_history`) upstream.
- Heavy joins, partition pruning, and cluster keys are pre-computed in BigQuery.
- **Gold Marts are strictly RLS-free in BigQuery storage**, enabling BigQuery BI Engine to cache the entire dataset in fast memory.
- Looker/Looker Studio simply queries the pre-materialized star schema.

---

## 2. Setting Up BigQuery BI Engine Acceleration

1. In the Google Cloud Console, navigate to **BigQuery** -> **BI Engine Admin**.
2. Click **Create Reservation**:
   - **Location:** `us-central1`
   - **Capacity:** `2 GB` to `5 GB` (sufficient for caching several hundred thousand rows of star-schema tables).
   - **Preferred Tables (Optional):** Select `gold_marts.*`.
3. Click **Save**.

---

## 3. Connecting Looker Studio to Gold Marts

1. Open [Looker Studio](https://lookerstudio.google.com/).
2. Click **Create** -> **Data Source**.
3. Select the **BigQuery** connector:
   - **Project:** `example-project-id`
   - **Dataset:** `gold_marts`
   - **Table:** `fct_detention_demurrage` (or `fct_booking_turn_time` / `fct_ar_history`).
4. Click **Connect**.
5. Add the calculated fields documented in `looker_studio_metrics.sql` (e.g., `Waiver Ratio %`, `SLA Adherence %`).

---

## 4. Empirical Verification of Sub-Second SLA

After opening the dashboard, verify that queries were served by BI Engine in-memory:

```sql
SELECT
  job_id,
  query,
  total_bytes_processed,
  bi_engine_statistics.bi_engine_mode,
  bi_engine_statistics.acceleration_mode,
  ROUND(TIMESTAMP_DIFF(end_time, start_time, MILLISECOND) / 1000.0, 3) AS elapsed_seconds
FROM
  `example-project-id.region-us-central1.INFORMATION_SCHEMA.JOBS_BY_PROJECT`
WHERE
  creation_time > TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 10 MINUTE)
  AND query LIKE '%gold_marts%'
ORDER BY
  creation_time DESC;
```

**Success Sentinel:**
- `bi_engine_mode = "FULL"` (or `acceleration_mode = "FULL_INPUT"` when HLL sketch merges evaluate in slots)
- `elapsed_seconds < 1.0` (typically 100ms - 350ms).

---

## 5. Dashboard 4: Mobile App Usage & Adoption Performance

Recreates the legacy mobile app Looker Explore over the modern Medallion Gold Mart, completely eliminating the legacy 4 runtime left joins and the unnecessary derived-table CTE.

### Data Source Configuration:
1. **Source Table:** `gold_marts.fct_mobile_app_usage_mart` (or semantic view `looker_sim.v_mobile_app_usage_explore`).
2. **Preferred Tables (BI Engine):** Ensure `fct_mobile_app_usage_mart` is listed under BigQuery BI Engine preferred tables reservation.
3. **Calculated Metrics:**
   - **Active Devices (Non-Inflated):** `HLL_COUNT.MERGE(distinct_devices_sketch)` (solves cross-rollup distinct-count double-counting across all dimensional rollups; utilizes precision-15 HLL++ with ~0.6% (1.04 / sqrt(2^15)) expected relative error).
   - **Eco-Route Adoption %:** `ROUND(SAFE_DIVIDE(SUM(total_eco_route_searches), SUM(total_p2p_searches)) * 100.0, 2)`
   - **CO2 Sort Preference %:** `ROUND(SAFE_DIVIDE(SUM(total_co2_sorted_searches), SUM(total_p2p_searches)) * 100.0, 2)`
4. **Pre-Baked Query Parity:**
   - `mobile_feature_usage_by_region`: Feature usage by RHQ and Country (`WHERE record_type = 'INTERACTION_EVENT'`).
   - `mobile_downloads_by_region`: App store downloads across Google Play, Apple App Store, and China APK (`WHERE record_type = 'APP_STORE_DOWNLOAD'`).

### Architectural Notes & Guardrails:
- **HLL Approximation Tradeoff:** BigQuery `HLL_COUNT.INIT` uses default precision 15, providing ~0.6% (1.04 / sqrt(2^15)) expected relative error. See Query 4 in `looker_studio_metrics.sql` for an empirical reconciliation against exact `COUNT(DISTINCT device_id)`.
- **BI Engine Reservation Posture:** Provisioning a BI Engine reservation (`google_bigquery_bi_reservation`) incurs dedicated billing. In environments where no reservation is provisioned, queries execute via standard BigQuery on-demand slots (`bi_engine_mode = 'DISABLED'`). The `FULL` acceleration sentinel applies only when capacity is reserved.
- **Deterministic Result Caching:** The semantic explore view `looker_sim.v_mobile_app_usage_explore` projects unaggregated dimensions and sketches without non-deterministic timestamps (`CURRENT_TIMESTAMP()`), maximizing BigQuery result caching.
- **Demo Scope Limitation:** Queries in `looker_studio_metrics.sql` hardcode `example-project-id` as the reference project ID, matching `02_dataform_medallion/includes/constants.js`.

---

## 6. Why LookML Projects Live in Separate Git Repositories

A frequent governance question across multi-team rollouts is whether LookML files (`*.view.lkml`, `*.explore.lkml`, `*.model.lkml`) should reside inside the Dataform ELT repository or in a dedicated Git repository. **Keep LookML in its own repository** for three architectural reasons:

1. **Native 1:1 Looker Project-to-Git-Repo Binding ([Looker Git Setup](https://cloud.google.com/looker/docs/setting-up-git-connection)):** Looker (Google Cloud core) binds each LookML project 1:1 to a dedicated Git repository and manages its own developer branch, LookML validator, and production deploy webhook lifecycle. Mixing SQLX pipeline files and LookML semantic files in one repo creates noisy cross-team merge conflicts and breaks Looker's project-root validation assumptions.
2. **`datagroup` Cache Coordination, Not Code Coupling ([Looker Caching & Datagroups](https://cloud.google.com/looker/docs/caching-and-datagroups) • [Sustainable LookML](https://cloud.google.com/looker/docs/best-practices/how-to-write-sustainable-maintainable-lookml)):** Looker coordinates BI cache invalidation with Dataform Gold Mart builds at runtime via `datagroup` `sql_trigger` queries (polling `gold_marts.*` freshness or `looker_sim.v_pipeline_execution_audit` `last_materialized_at`) rather than sharing a monolithic repository.
3. **Unified Discovery in Knowledge Catalog ([LookML Metadata Indexing GA](https://cloud.google.com/blog/products/business-intelligence/lookml-metadata-indexing-in-knowledge-catalog-is-now-ga)):** Google Cloud **Knowledge Catalog** indexes LookML models, Explores, and dashboards alongside upstream BigQuery Gold Mart tables and column-level lineage—delivering end-to-end Bronze → Gold → BI catalog visibility without coupling ELT and BI release cycles.
4. **Related Reference Guide:** [`../DATA_MODELING_AND_REPO_GOVERNANCE_GUIDE.md`](../DATA_MODELING_AND_REPO_GOVERNANCE_GUIDE.md)


