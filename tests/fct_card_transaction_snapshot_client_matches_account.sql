-- The client on a snapshot row is the client that owns its account.
select
    s.snapshot_sk,
    s.account_sk,
    s.entity_sk,
    a.entity_sk as account_entity_sk
from {{ ref('fct_card_transaction_snapshot') }} s
inner join {{ ref('dim_account') }} a
    on a.account_sk = s.account_sk
where s.entity_sk is null
   or s.entity_sk <> a.entity_sk
