{{ config(
    alias='bridge_card_lifecycle_match',
    tags=['cards', 'mart'],
    pre_hook=["{{ label_card_lifecycle_groups(ref('int_card_lifecycle_link')) }}"]
) }}

-- Grain: one link between two pieces of evidence.
-- First build. superseded_by_match_sk is empty. A later rule inserts a new
-- row rather than updating this one. This materialisation replaces the table.
-- The matching rules are in int_card_lifecycle_link.
-- Evidence joined by any chain of links shares one lifecycle_group_sk, so a
-- transaction is not split between groups. The pre-hook works out the groups.
-- Catalogue: data-engineering docs/25_cards_star_council_plan.md (lifecycle link keys).

select
    row_number() over (order by k.match_method, k.left_fact, k.left_sk, k.right_fact, k.right_sk) as match_sk,
    dense_rank() over (order by g.label) as lifecycle_group_sk,
    k.left_fact,
    k.left_sk,
    k.right_fact,
    k.right_sk,
    k.match_method,
    'exact' as confidence,
    '2026-12-22.3' as rule_version,
    getdate() as loaded_at,
    cast(null as bigint) as superseded_by_match_sk,
    cast(null as varchar) as manual_reason
from {{ ref('int_card_lifecycle_link') }} k
inner join card_lifecycle_label g
    on g.node = k.left_node
