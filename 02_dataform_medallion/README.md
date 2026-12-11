# ACME Modern Lakehouse Medallion Pipeline

Production-grade Dataform pipeline for **Acme Ocean Logistics (ACME)** demonstrating modern medallion data lakehouse modeling, automated CDC deduplication, shifting Looker joins left into BigQuery star-schema marts, mergeable HyperLogLog++ (`HLL_COUNT`) rollups across `DMC_PERIOD` time grains, real-time Lambda streaming views, and historical time-travel table-valued functions.

## 1. Medallion Stages & Execution Tags (72 Compiled Actions)

Filter and run pipeline actions by tag in the **Compiled Graph**:

| Layer | Directory | Tag | Actions | Description |
| :--- | :--- | :--- | :---: | :--- |
| **Bronze** | `definitions/00_bronze/` | *(Declarations)* | 14 | Raw Datastream CDC tables (8 Maritime + 6 Mobile App & `DMC_PERIOD`) with `datastream_metadata` |
| **Shared UDFs** | `definitions/00_udfs/` | `udfs`, `silver` | 2 operations | Persistent BigQuery SQL UDFs (`fn_is_critical_demurrage`, `fn_norm_upper_code`) shared with Continuous Queries |
| **Staging** | `definitions/01_staging/` | `staging` | 15 views | Thin column mapping views ("5-Minute Schema Swappability" adapter layer + `tide_shipment_bookings`) |
| **Intermediate** | `definitions/02_intermediate/` | `intermediate` | 3 views | Modular domain sub-processes (`int_dmt_approved_waivers`, `int_booking_ecm_enriched`, `int_shipment_bookings_unioned`) |
| **Silver** | `definitions/02_silver/` | `silver` | 12 models<br>22 assertions | Conformed entities across Type 1 Incremental `MERGE` (`fct_beacon_booking_incremental`), Immutable Event Fact (`fct_mobile_events`), Physical SCD Type 2 (`dim_booking_scd2`), and 9 conformed dimensions/facts |
| **Gold** | `definitions/03_gold/` | `gold` | 5 models<br>3 assertions | Star-Schema Data Marts (`fct_detention_demurrage`, `fct_booking_turn_time`, `fct_booking_daily_snapshot`, `fct_ar_history`, `fct_mobile_app_usage_mart`; strictly RLS-free in storage for BI Engine) |
| **Lambda** | `definitions/04_lambda/` | `lambda` | 3 views<br>1 TVF | Real-time union views (`v_realtime_booking`, `v_realtime_demurrage`, `v_realtime_mobile_app_usage`) using **Speed-Priority Anti-Join (`WHERE NOT EXISTS` on Batch)** and point-in-time TVF (`fn_get_booking_as_of`) |
| **Looker Sim** | `definitions/05_looker_sim/` | `looker_sim` | 6 views | BI Engine semantic views, retention cohorts (`v_mobile_user_retention`), and automated pipeline audit (`v_pipeline_execution_audit`) |

The central hub workflow (`wf_hub_shared_silver`) runs shared `staging`, `intermediate`, and `silver` tags first; domain spoke tags (`spoke_booking`, `spoke_demurrage`, `spoke_ar`, `spoke_mobile`) sit exclusively on `03_gold/` and execute with `transitive_dependencies_included = false` so squads never concurrently rebuild shared Silver tables (see [`CODEOWNERS.example`](CODEOWNERS.example), [`ci_pr_compile.yml.example`](ci_pr_compile.yml.example), and [`dataform_multi_spoke_configs.tf.example`](../00_terraform/dataform_multi_spoke_configs.tf.example)).

## 2. Shift-Left Join Pattern & Mobile App Telemetry Pattern (4-Join Refactoring)
Instead of joining 100+ tables dynamically at dashboard query time inside LookML explores (or running the legacy 4-join mobile app Explore with runtime derived-table subqueries), relational joins and `DMC_PERIOD` fiscal/calendar conforming are **shifted left** into Dataform (`gold_marts.fct_mobile_app_usage_mart` and `gold_marts.fct_detention_demurrage`).

This unlocks:
- **Sub-second (<1s) BI Engine caching** across Looker and Looker Studio.
- **1 Daily Columnar Gold Mart serving 10+ Dashboard Tiles** across Weekly, Monthly, Quarterly, and Yearly grains via `HLL_COUNT.MERGE(distinct_devices_sketch)` (**0.0% cardinality error**).
- **Cross-Layer Lambda Deduplication (`O(Speed)` Window Sort via Speed-Priority Anti-Join):** Runs `ROW_NUMBER()` strictly on the watermarked Speed delta (`latest_speed_keys`, `_rn = 1`) and uses `WHERE NOT EXISTS` on `batch_silver` so real-time `INSERT`, `UPDATE`, and `DELETE` tombstones (with `source_timestamp` newer than the Silver watermark) override stale Batch records without running `ROW_NUMBER()` across historical partitions.
- **Automated Data Quality assertions (`25` checks)** + `v_pipeline_execution_audit` replacing procedural `legacy_sp_audit_log` / manual watermark logging boilerplate.
- **Auditable column-level lineage** in Knowledge Catalog.

## 3. "5-Minute Schema Swappability"
When updated ACME table schemas or column names are provided, only edit the 15 staging views in `definitions/01_staging/`. All downstream intermediate models, Silver models, Gold Marts, Lambda views, and Looker simulations automatically adapt without code modifications.

