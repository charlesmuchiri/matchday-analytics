PY := .venv/bin/python
DBT := .venv/bin/dbt
GAME := $(PY) scripts/game.py

.PHONY: day xp drill predict freeze boss done proven ambush build test docs sample

## the only command you need to remember
day: ; @$(GAME) day

xp: ; @$(GAME) xp
drill: ; @$(GAME) drill $(T)
predict: ; @$(GAME) predict
freeze: ; @$(GAME) freeze
ambush: ; @$(GAME) ambush
done: ; @$(GAME) done $(Q)
proven: ; @$(GAME) proven $(Q)
boss: ; @$(GAME) day

build: ; $(DBT) build
test: ; $(DBT) test
docs: ; $(DBT) docs generate

## build against the committed 657-row sample instead of the full local feed
sample: ; $(DBT) build --vars 'matchday_source: fixtures/sample-results.parquet'
