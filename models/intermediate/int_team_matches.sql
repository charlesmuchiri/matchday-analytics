-- Grain: one row per TEAM per fixture. 64,523 fixtures in, 129,046 rows out.
--
-- Every fixture is unioned to itself twice: once from the home team's point of view,
-- once from the away team's. That doubles the row count on purpose, and it is the
-- single highest-leverage modelling decision in this project - form, streaks, points
-- and league tables all become one GROUP BY on team_id instead of a pile of
-- CASE WHEN home_team_id = ... THEN ... ELSE ... branches.
--
-- Deliberately NOT here: points (3/1/0). That is a competition rule, not a fact about
-- the match - it has varied by era and by league - so it belongs in the mart.

with matches as (

    select * from {{ ref('stg_matches') }}

),

home_side as (

    select
        fixture_id,
        home_team_id        as team_id,
        away_team_id        as opponent_id,
        true                as is_home,
        home_goals          as goals_for,
        away_goals          as goals_against,
        home_penalty_goals  as penalty_goals_for,
        away_penalty_goals  as penalty_goals_against,
        league_slug,
        season,
        kickoff_at,
        kickoff_date
    from matches

),

away_side as (

    select
        fixture_id,
        away_team_id        as team_id,
        home_team_id        as opponent_id,
        false               as is_home,
        away_goals          as goals_for,
        home_goals          as goals_against,
        away_penalty_goals  as penalty_goals_for,
        home_penalty_goals  as penalty_goals_against,
        league_slug,
        season,
        kickoff_at,
        kickoff_date
    from matches

),

both_sides as (

    select * from home_side
    union all
    select * from away_side

)

select
    -- composite key for this grain, so `unique` is testable on a single column
    cast(fixture_id as varchar) || '-' || cast(team_id as varchar) as team_match_id,

    fixture_id,
    team_id,
    opponent_id,
    is_home,
    goals_for,
    goals_against,
    goals_for - goals_against as goal_difference,
    penalty_goals_for,
    penalty_goals_against,

    case
        when goals_for > goals_against then 'win'
        when goals_for < goals_against then 'loss'
        else 'draw'
    end as outcome,

    league_slug,
    season,
    kickoff_at,
    kickoff_date

from both_sides
