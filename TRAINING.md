# Running the week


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
