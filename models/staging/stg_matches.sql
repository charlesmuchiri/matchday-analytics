-- Grain: one row per fixture. 64,523 rows in, 64,523 rows out - no filtering here.
--
-- Staging does four things and nothing else: rename to our convention, fix the types
-- the feed got wrong, derive the outcome every downstream model needs, and leave the
-- known gaps visibly intact. No business rules, no filtering, no joins.

with source as (

    select * from {{ source('matchday', 'historical_results') }}

),

renamed as (

    select
        -- keys: numeric ids arrive as VARCHAR; every value casts cleanly (verified 0 failures)
        cast(fixture_id    as bigint) as fixture_id,
        cast(home_team_id  as bigint) as home_team_id,
        cast(away_team_id  as bigint) as away_team_id,
        league_slug,

        -- season is the feed's own label, NOT a derived year. Kept as-is because
        -- correcting nigeria-npfl's end-year convention here would silently diverge
        -- from the upstream API's own season ids. Handled explicitly in the marts.
        season,

        -- kickoff_utc is VARCHAR ISO-8601, every row offset +00:00, 0 cast failures
        cast(kickoff_utc as timestamptz) as kickoff_at,

        -- NOT kickoff_at::date. A TIMESTAMPTZ casts to date in the SESSION timezone,
        -- so on this machine (+03) a 22:15 UTC kickoff became the NEXT day's date.
        -- Pinning to UTC makes the column mean the same thing on any machine, and on
        -- any engine - this one bites again on the week 2 Databricks migration.
        cast(kickoff_at at time zone 'UTC' as date) as kickoff_date,

        home_goals,
        away_goals,
        home_goals + away_goals as total_goals,

        -- Qualified with source. because the alias shadows the column it casts, and an
        -- unqualified self-reference fails with "cannot be referenced before it is
        -- defined" the moment the column goes missing upstream - which hid a real data
        -- loss behind a binder error.
        -- counts stored as DOUBLE. Cast to int, but do NOT coalesce null to 0:
        -- explicit 0.0 occurs in the feed, so null here means "not reported" and
        -- filling it would fabricate 49,723 clean sheets' worth of penalty data.
        cast(source.home_penalty_goals as integer) as home_penalty_goals,
        cast(source.away_penalty_goals as integer) as away_penalty_goals,

        -- 100% null and SQL-NULL-typed on disk. Cast to the type the feed will use
        -- when it arrives, so the downstream contract does not change shape that day.
        -- Excluded from marts; a source test on day 4 asserts the gap is still a gap.
        cast(source.home_xg as double) as home_xg,
        cast(source.away_xg as double) as away_xg,

        case
            when home_goals > away_goals then 'home_win'
            when home_goals < away_goals then 'away_win'
            else 'draw'
        end as result

    from source

)

select * from renamed
