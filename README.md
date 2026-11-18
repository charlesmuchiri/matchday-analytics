# matchday-analytics

A dbt project over the `matchday` match-results backfill: 64,523 fixtures, 38 leagues,
seasons 2021-2027, read in place from Parquet by DuckDB.

Built as week 1 of a QA-to-data-engineering programme. The point of the repo is not the
models — it is that the tests encode the failure modes this specific feed actually has,
and that they have been seen to fail.

## Stack

| | |
|---|---|
| Engine | DuckDB 2.0.0 |
| Transform | dbt-core 1.12.7 + dbt-duckdb 1.11.1 (community adapter) |
| Python | 3.14 |
| Load step | none — `external_location` points dbt at the Parquet |

## Run it

```bash
python -m venv .venv && source .venv/bin/activate
pip install dbt-core dbt-duckdb duckdb
dbt debug && dbt run
```

`profiles.yml` lives in the project root, so no `--profiles-dir` is needed.

## The data, honestly

Profiled 2026-11-17 before any modelling:

| Finding | Detail |
|---|---|
| `fixture_id` unique | 64,523 of 64,523 — the grain is the fixture |
| `kickoff_utc` is a string | ISO-8601, `+00:00` on every row, 0 cast failures |
| Team ids are strings | all numeric, 0 cast failures, **no team names anywhere in the feed** |
| `home_xg` / `away_xg` | 100% null, and typed as SQL NULL on disk |
| Penalty goals | 77.06% null, stored as DOUBLE; null means *not reported*, not zero |
| Season 2027 | not corrupt — see below |

### The season 2027 question

`season` is the upstream API's own label, and the feed mixes two conventions. 37 leagues
label a season by its **start** year. `nigeria-npfl` labels by its **end** year: its
season 2026 ran Aug 2025 – May 2026, and season 2027 (118 rows, the only league in that
season) is the campaign currently in progress. So 2027 is a naming convention, not
future-dated data — `kickoff_at > now()` returns 0 rows.

Staging keeps the label as-is rather than "correcting" it, so it still joins to upstream
API season ids. Reconciling the conventions is a mart-layer concern.

### The timezone bug this caught

`kickoff_date` was first written as `kickoff_at::date`. A TIMESTAMPTZ casts to date in the
**session** timezone, so on a +03 machine every kickoff at or after 21:00 UTC landed on the
next day: **3,722 rows, 5.8% of the feed, silently wrong**. It is now pinned with
`at time zone 'UTC'`, which also survives the week 2 move to another engine.

## Layout

```
models/staging/
  _matchday__sources.yml   source + external_location, column-level known gaps
  _matchday__models.yml    model docs
  stg_matches.sql          one row per fixture, typed
analyses/source_profile.sql
docs/LOG.md
```

## The full feed is not in this repo

The code is ours; the feed is a third-party API's. `fixtures/sample-results.parquet` is a
committed 657-row stratified sample — 3 fixtures per league-season, so all 38 leagues, all
7 seasons and the `nigeria-npfl` 2027 convention case are represented. The full 64,523-row
Parquet stays local.

The source path is a dbt var, so either runs:

```bash
dbt run                                                              # full local feed
dbt run --vars 'matchday_source: fixtures/sample-results.parquet'    # committed sample
```

## Running the week

```bash
make day     # the single next action, and nothing else
make xp      # scoreboard, streak, level
```

The scoreboard derives build progress from the dbt manifest, `run_results` and the git
log — evidence this repo produces anyway — so there is no status to report by hand. Only
drills and predictions are logged, one command each. Rules and the reasoning behind them:
`~/data_engineer_map/GAME.md`.

| | |
|---|---|
| `make drill T="windows"` | timed AI-off block, 15 min minimum, tracks your personal best |
| `make predict` | log a prediction before you run something — a wrong one pays double |
| `make freeze` | spend one of two weekly tokens, the streak survives the gap |
| `make done Q=w1-perf` | mark a quest no artifact can detect |
| `make sample` | build against the committed 657-row sample |
