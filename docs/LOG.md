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

## Staleness investigation — Wed 18 Nov 2026

Started from one query: `max(kickoff_date)` per league. 33 of 38 leagues were over 30 days
stale, england-premier-league 59 days. Found four separate bugs, three now fixed.

**1. `already_done()` froze every season in progress.** It returned True whenever the corpus
held any rows for a league-season. A season being played gains matches weekly, so the
Premier League was fetched after 50 matches and skipped on every run after. One API call
settled provider vs cache: the provider had 100 finished matches, the corpus had 50. Fixed —
a league-season is only done if older than the newest season held for that league. 7
regression tests; the skip logic had none, which is how this survived.

**2. `--from-cache` silently destroyed penalty data.** The archived /fixtures responses carry
no penalty breakdown — `join_penalties()` pulls it from D1 — so a rebuild replaced a corpus
at 25.5% penalty coverage with one at 0%. Rerunning `--penalties` restored only 8.3%: D1
holds 5,493 rows while the corpus had accumulated 16,874. The difference was unrecoverable
from D1 and had to be pulled back out of git. Fixed, and the fix is verified by rerunning the
same destructive command: it now carries 16,874 rows across and holds coverage at 25.5%.

**3. `.gitattributes` applied `text=auto eol=lf` to the training corpus.** Only png and jpg
were exempt. The parquet holds 3,730 CR bytes, so it relied on git's NUL-byte sniff to escape
line-ending normalisation. Now explicitly binary.

**4. R2 is two months behind and has no penalty columns at all.** 64,523 rows, EPL ending
20 September. This is what the nightly fit actually trains on — the local file is not what
the model reads. NOT FIXED: the upload needs a permission this session does not have.

### What this cost and what it bought

38 API calls total (1 to diagnose, 37 to refetch). Corpus 64,523 -> 66,252 rows, worst league
18 days behind instead of 66, freshness test green.

### The lesson

The code was correct and the tests passed. 2,300 test files, none of them testing data, so a
two-month hole opened in the training corpus and the first thing to notice was a one-line
aggregate on day two of learning dbt. Every bug above is a data bug that no unit test would
ever catch, and three of the four only became visible because something was finally looking
at the data itself rather than at the code that produces it.

Also: bug 2 was caused by me, fixing bug 1. The rebuild looked safe because it spends no
quota. "Costs nothing" and "loses nothing" are different claims, and I checked the wrong one.

## Model review — Thu 19 Nov 2026 (00:30)

Asked for gaps in the prediction model. Found six, fixed five, specified the sixth.

**1. The same null-as-zero mistake, in the model.** `features.py` filled null penalty goals
with zero, so the pooled penalty rate was averaged over 70.9% false zeros — 0.0398 against
a true 0.1367 home, understated 3.4x — and `publish.py` adds that rate to every published
scoreline. At a 1.25/1.00 open-play rate, correcting it moves P(over 2.5) by **+4.28pp** and
the draw by −1.20pp. The target also silently meant non-penalty goals on 29% of rows and
total goals on the other 71%; `fit.py` now adds the rate back on exactly the rows that kept
their penalties, so both halves describe the same quantity and no match is discarded.

The existing test `test_null_penalties_are_treated_as_zero` asserted the defect as intended
behaviour, with a comment explaining it. That is the same lesson as day 2, found twice in
one project: a null is not a zero, and writing the bug down does not make it a decision.

**2. One dispersion parameter for 38 leagues.** Variance/mean of goals runs 0.96
(italy-serie-b, essentially Poisson) to 1.27 (uganda-premier-league). `rw_sigma` was
already per league on exactly this reasoning; `alpha` had not been given it.

**3. One Dixon-Coles rho for 38 leagues.** Fitted per league they disagree in *sign*:
austria-bundesliga −0.0944 against ghana-premier-league +0.0830, pooled −0.0251 between
them suiting neither. Worth +1.80pp and −2.81pp on those leagues' draw probabilities.

**4. Shootout penalties counted as penalty goals.** Found by a check I wrote ten minutes
earlier: 11 rows held more penalty goals than goals — an Argentinian 0-0 carrying four. The
provider sends a shootout penalty as the same `goal:penalty`, separated only by
`comments: "Penalty Shootout"`, and the Worker's canonical event never carried `comments`,
so it had no way to tell them apart. Fixed in all three counters.

**5. The xG likelihood is dead code.** xG is 100% null, so that branch has never executed
and was due to go live untested on a production fit. Now covered by a fixture test.

**6. Promotion and relegation — measured, not fixed.** 21.4% of teams change league. The
aggregate across 299 moves is ~0 because promotions and relegations cancel; by direction it
is severe (championship → premier league: **+0.963** goals a match more conceded) against a
random-walk step of 0.21 goals per 180-day bucket. Specified in matchday's `DECISIONS.md`
rather than guessed at: every candidate fix changes the generative model, and which one is
right is a question for walk-forward, not for reasoning at midnight before a nightly fit.

### The lesson

matchday has 2,300 test files. Every one tests code, and the code was correct all evening —
every function did exactly what it said. Four data defects and a two-month hole coexisted
with a green suite. Everything found tonight was found by looking at the data: a
`max(kickoff_date)`, a null-rate, a variance-to-mean ratio, an inequality between two
columns.

That is the entire argument for the discipline this week is teaching, and I did not have to
make it in the abstract.

## Model review, continued — Thu 19 Nov 2026 (01:00–02:00)

Carried on after the first six findings. Five more, and the pattern did not change.

**7. The gates were graded in sample.** `publish.py` fitted the calibrator on every pooled
out-of-sample match, applied it to those same matches, fitted the conformal quantiles on the
result, and handed all of it to `evaluate_gates`. The temperature is one parameter so its
bias is small, but the conformal quantile is a quantile of the very nonconformity scores it
was then graded against — it reproduced its nominal coverage close to tautologically. **The
interval-coverage gate was not measuring anything, and it is one of the gates that decides
whether a model publishes.**

The repo already knew the rule. `scripts/walk_forward.py` says it in its own `report()`:
"Never fit and grade a calibrator on the same matches: that reports the calibration it was
handed rather than the calibration it achieves." The production path did not follow it.

**8. `model_fingerprint` did not cover the function that publishes.** It hashed three
prediction functions but not `predict_fixture_probs`, which turns a posterior into the
numbers on the site. Its own docstring describes this failure happening to a different
function. Proved the old logic missed a change to the draw loop and the new one catches it.

**9. One penalty rate for 38 leagues.** 0.151 penalty goals a match in sweden-allsvenskan
against 0.286 in france-ligue-1, pooled 0.228 — the pooled figure hands Sweden 0.077 goals
a match it does not score. Third time in one night that a single number stood in for 38.

**10. A duplicate `unique(fixture_id)` cannot see.** A team playing twice in a day, which is
how the same fixture ingested under two provider ids hides. Corpus is clean; added before it
is not.

**11. The experiment could have confounded itself.** The three bucket widths imported the
module before the per-league penalty rate landed. Comparing them to each other is fine — same
code — but the intercept arm I planned to run later would have used different code, and the
difference would have read as a variant effect. Now guarded by a model fingerprint per arm,
which is the same mechanism as finding 8, one level up.

### What I actually learned

Four of the eleven findings were **one global number standing in for a per-group one**:
dispersion, rho, penalty rate, and the scoring level the intercept would supply. That is not
a coincidence — it is what a model looks like when it grows from five leagues to 38 and
nobody re-asks which constants were only ever constant by accident.

And three of them were **a principle the repo had already written down and not applied
everywhere**: the gate calibration rule lived in a sibling script, the fingerprint argument
lived in the function that lacked it, and the checkpoint-every-split lesson lived in
`walk_forward.py` while `bucket_sweep.py` risked two hours. Writing a rule down is not the
same as having it hold.

Four of my own mistakes tonight, all caught before they ran: two missing imports, one use of
a variable five lines before its assignment, and three test fixtures asserting things the
new checks correctly rejected. Every one found by executing or reading the call order rather
than by the module importing cleanly. That is the difference between a test suite and a
check.
