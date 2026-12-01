-- Grain: one row per league. 38 rows, keyed on league_slug.
--
-- DECISION (quest w1-dims): key on league_slug, not on the provider's league_id.
--
-- The two keys are 1:1 here - 38 ids, 38 slugs, 38 pairs, verified - so this is not a
-- data constraint, it is a dependency choice. The parquet carries league_slug and does
-- NOT carry league_id at all. Keying on league_id would mean every fact-to-league join
-- resolves through stg_team_names, which reads the local-only raw archive. A dimension
-- whose job is to make facts readable would instead make them unrunnable wherever those
-- 256 files are absent.
--
-- So: league_slug is the key the facts already speak, and league_id is carried as a
-- tested attribute for anyone who needs to go back to the provider.
--
-- The tradeoff worth naming out loud: league_slug is matchday's own derived label, and
-- a derived label is less stable than a provider id - rename a competition and the slug
-- can move while the id does not. That is a real cost. It is accepted because the
-- alternative puts a local-only dependency underneath every league query, and because a
-- slug change would be caught: the relationships test from the facts would go red
-- immediately rather than silently mismatching.
--
-- Same name-churn rule as dim_team: the league's name and country are taken from its
-- most recent fixture, stated rather than left to row order.
--
-- TABLE, for the same reason as dim_team: it reads the raw archive, so materializing it
-- is what stops that dependency propagating downstream.

with fixture_leagues as (

    -- the bridge: slug comes from the parquet, id/name/country from the raw archive,
    -- joined on the only key both sides share.
    select
        s.fixture_id,
        s.league_slug,
        n.league_id,
        n.league_name,
        n.league_country,
        s.season,
        s.kickoff_at
    from {{ ref('stg_matches') }} s
    join {{ ref('stg_team_names') }} n using (fixture_id)

)

select
    league_slug,

    -- one id per slug, asserted unique in the yml rather than assumed
    max(league_id)                                     as league_id,

    -- latest-fixture wins, same rule as dim_team
    arg_max(league_name, (season, kickoff_at))         as league_name,
    arg_max(league_country, (season, kickoff_at))      as league_country,

    min(season)                                        as first_season,
    max(season)                                        as last_season,
    count(distinct season)                             as seasons_covered,
    count(distinct fixture_id)                         as fixtures,
    max(kickoff_at)                                    as last_kickoff_at,

    -- > 1 is a rename or a provider spelling change, not a defect. Surfaced for the
    -- same reason dim_team.distinct_names_seen is.
    count(distinct league_name)                        as distinct_names_seen

from fixture_leagues
group by league_slug
