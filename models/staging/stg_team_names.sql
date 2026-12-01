-- Grain: one row per TEAM per fixture appearance, straight from the provider's own
-- responses. Deliberately NOT one row per team - deduplicating to 920 rows is a
-- business decision (which name wins when a club is renamed?) and so belongs in the
-- mart, not here. Staging stays faithful: rename, type, derive, never collapse.
--
-- Source is matchday's raw JSON archive, read in place. These are the 28 fields the
-- Parquet threw away; team names are among them, which is the only reason this model
-- can exist without spending provider quota.

with exploded as (

    select unnest(response) as r
    from read_json('{{ var("matchday_raw_source") }}')

),

both_sides as (

    select
        cast(r.fixture.id as bigint)   as fixture_id,
        cast(r.teams.home.id as bigint) as team_id,
        r.teams.home.name              as team_name,
        cast(r.league.id as bigint)    as league_id,
        r.league.name                  as league_name,
        r.league.country               as league_country,
        cast(r.league.season as bigint) as season,
        -- NOT r.fixture.date. That parses into the SESSION timezone (+03 on this
        -- machine), the same trap stg_matches documents for kickoff_date. The epoch
        -- field has no timezone to get wrong.
        to_timestamp(r.fixture.timestamp) as kickoff_at,
        true                           as is_home
    from exploded

    union all

    select
        cast(r.fixture.id as bigint)   as fixture_id,
        cast(r.teams.away.id as bigint) as team_id,
        r.teams.away.name              as team_name,
        cast(r.league.id as bigint)    as league_id,
        r.league.name                  as league_name,
        r.league.country               as league_country,
        cast(r.league.season as bigint) as season,
        to_timestamp(r.fixture.timestamp) as kickoff_at,
        false                          as is_home
    from exploded

)

select * from both_sides
