-- Grain: one row per TEAM per SEASON per LEAGUE. Every league table the feed can
-- support, 4,128 rows.
--
-- This is where the rulebook lives, and it is the whole point of the model. staging
-- and the fact table carry only what was measured; everything below is a competition
-- rule applied to those measurements, kept in one place so it can change in one place.
--
-- RULE 1 - POINTS: 3 for a win, 1 for a draw, 0 for a loss.
--   Not a law of football. England used 2 points for a win until 1981, and this feed
--   starts at season 2021, so 3/1/0 is correct for every row here. Stated anyway,
--   because a feed that one day carries older seasons would silently get it wrong.
--
-- RULE 2 - ORDER: points desc, then goal difference, then goals scored.
--   This is the Premier League's actual rule, so england-premier-league can be checked
--   against the published table.
--
--   KNOWN LIMITATION, measured not guessed: Spain and Italy break ties on head-to-head
--   results between the tied teams, so for those leagues this order can differ from the
--   official table even when it is unambiguous here. Of 4,128 team-season rows, 1,460
--   are level on points with someone, 114 survive goal difference, and 8 survive goals
--   scored too. The error is confined to teams level on points - points, GF, GA and GD
--   are never affected.
--
--   Why one rule and not 38: the site never publishes a computed table. matchday's
--   standings cron fetches the provider's own `rank`, with every tie-break already
--   applied, so an approximate order here cannot mislead a user. Researching 38
--   rulebooks would buy nothing a reader sees and would go stale every season. The
--   cheaper and more honest route is to archive the provider's standings locally and
--   let a reconciliation test discover which leagues disagree - see the case study.
--
-- RULE 3 - DETERMINISM: after goals scored, ties break on team_id.
--   Purely so positions are stable between runs. Those rows are flagged `arbitrary`
--   in position_decided_by - never read their order as meaningful.

with tallies as (

    select
        f.league_slug,
        f.season,
        f.team_id,

        count(*)                                                       as played,
        sum(case f.outcome when 'win'  then 1 else 0 end)              as won,
        sum(case f.outcome when 'draw' then 1 else 0 end)              as drawn,
        sum(case f.outcome when 'loss' then 1 else 0 end)              as lost,
        sum(f.goals_for)                                               as goals_for,
        sum(f.goals_against)                                           as goals_against,
        sum(f.goal_difference)                                         as goal_difference,
        sum(case f.outcome when 'win' then 3 when 'draw' then 1 else 0 end) as points,
        max(f.kickoff_date)                                            as last_played_on

    from {{ ref('fct_team_match') }} f
    group by 1, 2, 3

),

ranked as (

    select
        *,
        row_number() over (
            partition by league_slug, season
            order by points desc, goal_difference desc, goals_for desc, team_id
        ) as position,

        -- how far down the rule had to go before this row's position was settled
        count(*) over (partition by league_slug, season, points)                            as n_same_points,
        count(*) over (partition by league_slug, season, points, goal_difference)           as n_same_gd,
        count(*) over (partition by league_slug, season, points, goal_difference, goals_for) as n_same_gf

    from tallies

)

select
    -- composite key for this grain, so `unique` is testable on one column - same
    -- pattern as int_team_matches.team_match_id
    r.league_slug || '-' || cast(r.season as varchar) || '-' || cast(r.team_id as varchar)
        as league_season_team_id,

    r.league_slug,
    l.league_name,
    l.league_country,
    r.season,
    r.position,

    r.team_id,
    t.team_name,

    r.played,
    r.won,
    r.drawn,
    r.lost,
    r.goals_for,
    r.goals_against,
    r.goal_difference,
    r.points,

    -- Which rule settled this position. Anything other than 'points' means the order
    -- depends on RULE 2, which is not every league's rule - read those with care.
    case
        when r.n_same_points = 1 then 'points'
        when r.n_same_gd     = 1 then 'goal_difference'
        when r.n_same_gf     = 1 then 'goals_for'
        else 'arbitrary'
    end as position_decided_by,

    r.n_same_points > 1 as is_tied_on_points,
    r.last_played_on

from ranked r
join {{ ref('dim_team') }}   t on t.team_id     = r.team_id
join {{ ref('dim_league') }} l on l.league_slug = r.league_slug
