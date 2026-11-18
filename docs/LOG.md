# Daily log

Three lines a day: what I built, what surprised me, what I could not explain.
The third line is the next day's drill material.

---

## Day 1 — Wed 19 Nov 2026 (build slice run 17 Nov)

**Built.** dbt-core 1.12.7 + dbt-duckdb 1.11.1 on Python 3.14, DuckDB reading the Parquet
in place via `external_location` — no load step. Source profiled before modelling.
`stg_matches` at fixture grain: 64,523 rows in, 64,523 out, nothing filtered.

**Surprised me.**

**Could not explain.**

### Objective findings from the profile

- `fixture_id` is genuinely unique: 64,523 distinct of 64,523 rows.
- `home_xg` / `away_xg` are 100% null and carry SQL NULL type on disk — no usable type
  until data arrives. Carried through cast to `double` so the contract will not change
  shape on the day the feed populates them.
- Penalty goals are 77.06% null (49,723 rows), **not** the 83% / 53,723 the week-1 plan
  recorded. The Parquet has been regenerated since the plan was written — matchday's git
  status shows it dirty. Numbers in a plan are a snapshot; re-profile, do not trust them.
- Penalty nulls are *not* uniform across seasons: 72-73% in 2021/2022/2026 vs ~80% in
  2023-2025, and 100% in 2027. That is the day-4 coverage test, and it is why the test
  needs a per-league-per-season threshold rather than one global number.
- Season 2027 is `nigeria-npfl` only, 118 rows: an end-year naming convention, not future
  data. `kickoff_at > now()` is 0 rows across the whole feed.
- Zero rows with the same team on both sides, zero negative goals, zero kickoff cast
  failures, zero non-numeric team ids. The obvious corruptions are not present — which is
  why day 6 has to manufacture them to prove the suite can go red.
- European leagues stop ~2026-09-20 while African leagues run to 2026-11-12. The backfill
  is unevenly fresh. Not a day-1 problem; flagged for the freshness test.

### Decisions taken, with reasons

| Decision | Why | What would break if reversed |
|---|---|---|
| Exclude xg from marts, keep typed in staging | staging is faithful to the source, marts are useful | a dead 100%-null column in every downstream mart |
| Do not coalesce penalty nulls to 0 | explicit `0.0` already occurs, so null genuinely means *not reported* | 49,723 rows of fabricated penalty data, undetectable downstream |
| Keep `season` as the feed's label | it still joins to upstream API season ids | silent divergence from the source system on one league |
| `at time zone 'UTC'` on `kickoff_date` | TIMESTAMPTZ→date uses the session tz | 3,722 rows (5.8%) carry the wrong date on a non-UTC machine |

### Deviation from the plan

The plan warned about dbt 2.0's bundled DuckDB driver. Python 3.14 is the only interpreter
here and pip resolved dbt-core **1.12.7**, not 2.0 — so that trap does not apply, and the
community `dbt-duckdb` adapter is the one loaded. Smoke test printed 64523 as expected.

### Grain, in one sentence

One row per fixture — a single football match, keyed by the upstream API's `fixture_id`,
unique across every league and season in the feed.

## Day 2 — Wed 18 Nov 2026

**Built.** `int_team_matches` at team-match grain: 64,523 fixtures unioned to themselves
twice, 129,046 rows out. Predicted the row count correctly before running. Verified both
grains agree — 171,799 goals either way, wins (47,563) exactly equal losses.

**Surprised me.**

**Could not explain.**

### The lesson, in my own words

The old shape was organised around the match, not around a team in a match. So team 327
lived in two different columns depending on which side they played, and their goals lived
in two different columns too — every team question started with the same `case when` chore
before it could even begin. The new shape writes that chore once, in one model.

### Where I was wrong, and what the real lesson turned out to be

Two misses, both on the same concept, and the second one is the valuable one.

1. **Why `sum(goals_for)` does not double.** I said both rows carry the same goals. They do
   not — they carry *swapped* goals, and the two rows **split** the match's goals between
   them (3 + 0 = 3). My reason would have predicted the total doubling to 343,598. Right
   answer, wrong mechanism. Scored 1/2.

2. **"How many matches did team 327 play?"** I said count the rows and halve them. Wrong:
   filtering `team_id = 327` throws away the other team's row, so one team has exactly one
   row per match. 30 rows, 30 matches. Halving would have reported 15.

**The real rule.** "Doubled" is not a property of the table. It is a property of the
*question*. After the filter, does the thing I am counting appear more than once?

- one team → each match appears once → count as-is
- all teams → each match appears twice → doubled (482 rows, 241 matches)

**The habit.** `count(distinct fixture_id)` was correct in both cases, 30 and 241, with no
cleverness required. Count the real-world thing distinctly and the trap disappears.

### Process note

Claude let the first version of this quest pass on the artifact alone — I had answered
"the rows will double" and nothing else. Quests now carry a lesson and a question that
proves it, and an unanswered lesson blocks the next build. Shipping it is not finishing it.
