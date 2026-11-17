-- Re-runnable source profile. `dbt compile` renders it; paste into DuckDB to re-check
-- the feed after any matchday backfill run. Numbers in the comments are 2026-11-17.

-- 64,523 rows / 64,523 distinct fixture_id / 38 leagues / seasons 2021-2027
select
    count(*)                                                  as rows,
    count(distinct fixture_id)                                as distinct_fixtures,
    count(distinct league_slug)                               as leagues,
    min(season)                                               as min_season,
    max(season)                                               as max_season,
    sum(case when home_xg is null then 1 else 0 end)          as home_xg_null,          -- 64,523 (100%)
    sum(case when home_penalty_goals is null then 1 else 0 end) as home_penalty_null,   -- 49,723 (77.06%)
    sum(case when home_team_id = away_team_id then 1 else 0 end) as self_fixtures,      -- 0
    sum(case when home_goals < 0 or away_goals < 0 then 1 else 0 end) as negative_goals, -- 0
    sum(case when kickoff_at > now() then 1 else 0 end)       as future_fixtures        -- 0
from {{ ref('stg_matches') }}
