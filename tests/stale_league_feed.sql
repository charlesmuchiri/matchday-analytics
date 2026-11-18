{{ config(severity = 'warn') }}

-- Is each league's feed still being topped up?
--
-- WARN, not error, on purpose. A league in its off-season is legitimately quiet, and this
-- test cannot tell "the season ended" from "the fetch stopped" using finished matches
-- alone. Erroring on it would teach us to ignore the suite. A warn that names the league
-- and the gap is enough for a human to judge in five seconds.
--
-- Found on 2026-11-18: 33 of 38 leagues over 30 days stale, england-premier-league 59 days,
-- while five African leagues were current. The cause was scripts/backfill.py already_done(),
-- which treats "this league-season has some rows" as "this league-season is complete", so an
-- in-progress season is never fetched again after its first run.

with per_league as (

    select
        league_slug,
        max(season)                                                  as latest_season,
        max(kickoff_date)                                            as last_match,
        date_diff('day', max(kickoff_date), current_date)            as days_stale,
        count(*)                                                     as matches
    from {{ ref('stg_matches') }}
    group by 1

)

select *
from per_league
where days_stale > 30
order by days_stale desc
