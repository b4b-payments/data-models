-- Linked evidence belongs to one card. A link between two known, different
-- cards means a shared identifier was treated as a match.
with evidence as (
    select 'fact_card_authorisation' as fact_name, auth_sk as evidence_sk, card_sk
    from {{ ref('fact_card_authorisation') }}
    union all
    select 'fact_card_financial', financial_sk, card_sk
    from {{ ref('fact_card_financial') }}
    union all
    select 'fact_card_balance_posting', posting_sk, card_sk
    from {{ ref('fact_card_balance_posting') }}
    union all
    select 'fact_card_ehi_observation', observation_sk, card_sk
    from {{ ref('fact_card_ehi_observation') }}
    union all
    select 'fact_card_load', load_sk, card_sk
    from {{ ref('fact_card_load') }}
)

select
    b.match_sk,
    b.match_method,
    l.card_sk as left_card_sk,
    r.card_sk as right_card_sk
from {{ ref('bridge_card_lifecycle_match') }} b
inner join evidence l
    on l.fact_name = b.left_fact
   and l.evidence_sk = b.left_sk
inner join evidence r
    on r.fact_name = b.right_fact
   and r.evidence_sk = b.right_sk
where l.card_sk <> r.card_sk
