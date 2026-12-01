-- Grain: one row per TEAM per fixture. 132,524 rows - 66,262 fixtures, twice.
--
-- This is the published fact table: the thing other models and other people are meant
-- to build on. Structurally it is close to int_team_matches, and that is fine. The
-- difference is not shape, it is CONTRACT: int_ is plumbing this project may rewrite
-- whenever it likes, fct_ is a promise about grain, column names and meaning. The
-- tests in the yml are that promise written down.
--
-- DECISION (quest w1-dims): points are NOT stored here.
--
-- Everything in this table was MEASURED. Goals were counted on the pitch; anyone
-- watching the same match arrives at the same number. Points were AWARDED by a
-- rulebook - England used 2 for a win until 1981, and competitions still differ - so
-- points are a fact about a competition's rules applied to a match, not a fact about
-- the match. Storing them here would bake one era's rulebook into 132,524 rows and
-- make a rule change a data migration.
--
-- The cost of deferring, named so it is not forgotten: "worked out later" has to mean
-- "worked out in exactly ONE place". If every consumer derives points ad hoc there
-- will be three slightly different rules and no way to tell which chart used which.
-- That one place is mart_league_table.
--
-- Materialized as a table, per the marts default: downstream league tables and form
-- models scan this repeatedly, and it no longer needs the raw archive to be present.

with team_matches as (

    select * from {{ ref('int_team_matches') }}

)

select
    -- keys
    team_match_id,
    fixture_id,
    team_id,
    opponent_id,
    league_slug,

    -- when
    season,
    kickoff_at,
    kickoff_date,

    -- what was measured
    is_home,
    goals_for,
    goals_against,
    goal_difference,
    outcome,

    -- nullable by contract: null is "not reported", never zero. Carried through
    -- unchanged so the mart can decide what to do about it, in writing.
    penalty_goals_for,
    penalty_goals_against

from team_matches
