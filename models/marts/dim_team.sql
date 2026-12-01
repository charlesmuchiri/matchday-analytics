-- Grain: one row per team. 920 rows, keyed on the provider's team_id.
--
-- DECISION (quest w1-dims): enrich from raw rather than carry team_id as a
-- degenerate dimension.
--
-- The argument for a degenerate dimension was that ids are stable and club names are
-- not - which is true, and is precisely why the split is worth making rather than a
-- reason to avoid it. The fact tables store only team_id, which never changes. The
-- volatile human label lives here, in one row per team, where a rename touches a
-- single row instead of 132,524 fact rows. You get the stable key AND the readable
-- name; choosing the degenerate form gives up the second to protect the first, which
-- was never at risk.
--
-- It is affordable because coverage was measured before it was promised: all 920 team
-- ids in the corpus have a name in the raw archive, at a cost of 0 provider calls.
--
-- Materialized as a TABLE, unlike every model before it. This is the one place a copy
-- earns its keep: the raw JSON is local-only with no committed sample, so a view would
-- make every downstream model unrunnable wherever those 256 files are absent. The copy
-- is the boundary - downstream depends on this table, not on the archive.
--
-- NAME CHURN RULE, stated rather than accidental: a team's name is the one attached to
-- its MOST RECENT fixture, by season then kickoff. A reader expects today's name, and
-- arg_max makes the choice explicit instead of letting row order decide.

with appearances as (

    select * from {{ ref('stg_team_names') }}

)

select
    team_id,

    -- the name from the latest fixture this team appears in
    arg_max(team_name, (season, kickoff_at)) as team_name,

    -- provenance, so a surprising name can be traced without re-reading 256 files
    max(season)                              as last_seen_season,
    max(kickoff_at)                          as last_seen_at,
    count(distinct fixture_id)               as fixtures_played,
    count(distinct league_id)                as leagues_played_in,

    -- how many DIFFERENT names the archive has for this id. > 1 is not a defect:
    -- it is a rename, a transliteration change, or the provider tidying its own data.
    -- Surfaced as a column so it can be looked at rather than discovered by accident.
    count(distinct team_name)                as distinct_names_seen

from appearances
group by team_id
