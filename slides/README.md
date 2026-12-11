# Acme Ocean Logistics (ACME) — Modern Lakehouse Demo Presentation Deck

This directory contains the executive presentation deck for the **ACME Modern Lakehouse Architecture & Live Demo Walkthrough**, designed for technical alignment workshops and architecture walkthroughs.

The presentation is built with [Marp](https://marp.app/) (Markdown presentation ecosystem) and is pre-compiled into standalone **HTML** and high-resolution **PDF** formats.

```
slides/
├── modern-lakehouse-demo.md     # Marp deck source (edit this for slide content)
├── modern-lakehouse-demo.html   # Pre-compiled interactive HTML presentation
├── modern-lakehouse-demo.pdf    # Pre-compiled high-resolution PDF deck (8 slides)
└── README.md                    # Deck documentation & regeneration runbook
```

---

## Slide Deck Overview (8 Slides)

| Slide | Title | Focus & Takeaways |
| :---: | :--- | :--- |
| **1** | **Title Slide** | *Acme Ocean Logistics (ACME) — Modern Lakehouse Architecture: Production Boilerplate & Live Demo* |
| **2** | **Executive Summary** | Side-by-side mapping of Acme's 4 core architectural pains (Pains #4, #3, #1/#2, #9/#10) directly to delivered solutions. |
| **3** | **6-Stage Lakehouse Architecture** | Architecture workflow: Cloud SQL OLTP $\rightarrow$ Datastream CDC $\rightarrow$ BigQuery Bronze $\rightarrow$ Dataform Medallion $\rightarrow$ BI Engine / Looker Sim & Pub/Sub Alerts. |
| **4** | **Shift-Left Join Architecture** | Demonstrates the shift-left pattern: pre-aggregating relational joins upstream into Dataform Gold Marts to eliminate LookML runtime join explosions, unlocking **sub-second (<200ms)** queries via BI Engine. |
| **5** | **Real-Time Lambda Architecture** | Resolving batch lag: unifying batch-compacted Silver entities with live uncompacted Bronze CDC stream events (`v_realtime_booking`). Proved live with `cdc_mutator.py`. |
| **6** | **Point-in-Time TVF Auditing** | `fn_get_booking_as_of` Table-Valued Function: dynamically reconstructing exact historical booking states at any past microsecond timestamp for dispute/claims resolution. |
| **7** | **Operational Reverse ETL Alerting** | Moving from passive BI to active operations: Pub/Sub alert pipeline catching high-dwell container exceptions (>7 days, >$1,000) and notifying dispatchers. |
| **8** | **Walkthrough Runbook & Swappability** | Step-by-step self-guided walkthrough (~45–60 min) + The 5-Minute Schema Swappability Contract: zero-friction mapping of Acme's real schemas into `01_staging/stg_*.sqlx`. |

---

## Re-compiling the Presentation

`modern-lakehouse-demo.md`, `modern-lakehouse-demo.html`, and `modern-lakehouse-demo.pdf` are kept in sync with the 72-action Dataform architecture. If you edit `modern-lakehouse-demo.md`, regenerate the HTML and PDF using:

### Compile to HTML
```bash
npx @marp-team/marp-cli modern-lakehouse-demo.md --html --allow-local-files -o modern-lakehouse-demo.html
```

### Compile to PDF
```bash
PUPPETEER_EXECUTABLE_PATH=/usr/bin/google-chrome CHROME_PATH=/usr/bin/google-chrome \
  npx @marp-team/marp-cli modern-lakehouse-demo.md --pdf --allow-local-files -o modern-lakehouse-demo.pdf
```
