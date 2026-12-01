# matchday-analytics

A tested analytics warehouse over a live third-party football feed: **66,948 fixtures,
38 leagues, 920 teams, seasons 2021–2027**, read in place from Parquet by DuckDB and
modelled with dbt.

The models are the easy part. What this repo is actually about is that **the tests encode
the failure modes this specific feed has** — discovered by profiling it first — and that
they have been watched to fail rather than assumed to work.

## Stack

| | |
|---|---|
| Engine | DuckDB 2.0.0 |
| Transform | dbt-core 1.12.7 + dbt-duckdb 1.11.1 |
| Python | 3.14 |
| Load step | none — `external_location` points dbt at the Parquet in place |
| Tests | 61 |

## The layers

```
stg_matches          66,948   one row per fixture, typed. rename + cast, no business rules
stg_team_names      133,896   team/league names unnested from the provider's raw JSON
int_team_matches    133,896   one row per TEAM per fixture — every fixture, twice
dim_team                920   stable id, current name, rename history surfaced
dim_league               38   keyed on the slug the facts speak, provider id carried
fct_team_match      133,896   the published fact table. measurements only
mart_league_table     4,130   points, tie-breaks, positions — every competition rule, one place
```

The split that does the work: **facts are what was measured, marts are what a rulebook
decided.** Goals were counted on the pitch. Points were awarded by regulations that have
changed — England used 2 points for a win until 1981 — so points live in the mart, where a
rule change is an edit rather than a data migration.

`mart_league_table` was verified against the published Premier League table: all 20 teams
match on played, won, drawn, lost, GF, GA, GD and points.

## What profiling found before any modelling

| Finding | Why it would have become a bug |
|---|---|
| `kickoff_utc` is a VARCHAR | ISO-8601 sorts correctly *by luck*. A format change silently inverts every "latest match" query |
| `home_xg` / `away_xg` 100% null, typed SQL NULL | No error, ever — just a chart that is permanently empty and indistinguishable from "no data" |
| Penalty goals nullable, explicit `0.0` also occurs | Null means *not reported*. Coalescing to zero fabricates clean sheets |
| No team names anywhere in the feed | Enriched from the raw archive at 0 provider calls — see below |
| `season` mixes two conventions | See below. The best bug in the repo |

### The season 2027 question

`season` is the provider's own label, and the feed mixes two conventions. 37 leagues label
a season by its **start** year; `nigeria-npfl` labels by its **end** year — its season 2027
(148 rows, the only league in that season) is the campaign in progress.

So `season = 2025` means 2025-26 in England and 2024-25 in Nigeria. Anyone comparing the
two is silently comparing different years, and no test can catch it, because both columns
hold a plain integer. It is documented in the source contract instead — *in the data, test
it; about the data, write it down.*

Staging keeps the label as-is rather than "correcting" it, so it still joins to upstream
season ids. Reconciling conventions is a mart concern.

### Why the raw archive earns its keep

The Parquet carries 12 columns; the provider's responses carry 40. Team names are among
the 28 it drops — so `dim_team` was built from the archived JSON for **0 provider calls**,
where a straight-to-Parquet pipeline would have had to buy them back.

It also caught a rename: 17 teams carry two names, because the provider switched convention
between 2023 and 2024 (`Bayern Munich` → `Bayern München`, `Vfl Bochum` → `VfL Bochum`).
Grouping by name yields 937 teams instead of 920 — seventeen phantom clubs, and a league
table that splits Bayern in half. Facts store the stable id; the dimension holds the
volatile label.

## Two bugs worth the write-up

**A timezone cast, 5.8% of rows silently wrong.** `kickoff_date` was first written as
`kickoff_at::date`. A TIMESTAMPTZ casts to date in the *session* timezone, so on a +03
machine every kickoff at or after 21:00 UTC landed on the next day — **3,722 rows**. Now
pinned with `at time zone 'UTC'`, which also survives a move to another engine.

**A feed three weeks dead behind a green suite.** Every test passed while the corpus had
not gained a fixture in 23 days: 22 of 38 leagues frozen on the same last-match date. The
cause was not a bug in any script — the ingestion step was the one part of the pipeline
that had never been made a scheduled job, and a manual step cannot be monitored because it
is never a job. Fixed with a systemd timer; the first run then surfaced a lapsed provider
subscription that had also been invisible.

The lesson is in the test suite's shape: **61 correctness tests and no liveness test.**
Grain, types, keys and referential integrity were all perfect and all blind to the data
being stale. Those are different questions and need different checks.

## The full feed is not in this repo

The code is mine; the feed is a third-party API's. `fixtures/sample-results.parquet` is a
committed 657-row stratified sample — 3 fixtures per league-season, so all 38 leagues, all
7 seasons and the `nigeria-npfl` convention case are represented.

```bash
dbt build                                                              # full local feed
dbt build --vars 'matchday_source: fixtures/sample-results.parquet'    # committed sample
```

## Run it

```bash
python -m venv .venv && source .venv/bin/activate
pip install dbt-core dbt-duckdb duckdb
dbt debug && dbt build
```

`profiles.yml` lives in the project root, so no `--profiles-dir` is needed.

---

Built as part of a self-directed move from QA engineering into data engineering; the
working log is in `docs/LOG.md` and the weekly drill harness in `TRAINING.md`.
