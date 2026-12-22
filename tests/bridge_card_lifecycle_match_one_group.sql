-- One piece of evidence belongs to one lifecycle group. Two groups would count
-- the same transaction twice in fct_card_transaction_snapshot.
with endpoints as (
    select lifecycle_group_sk, left_fact as fact_name, left_sk as evidence_sk
    from {{ ref('bridge_card_lifecycle_match') }}
    union
    select lifecycle_group_sk, right_fact, right_sk
    from {{ ref('bridge_card_lifecycle_match') }}
)

select
    fact_name,
    evidence_sk,
    count(*) as group_count
from endpoints
group by fact_name, evidence_sk
having count(*) > 1
