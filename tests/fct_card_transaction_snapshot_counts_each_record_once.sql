-- The snapshot counts every authorisation, financial, posting, EHI and load row
-- once. A difference means a record is missing or counted twice.
-- Fees are not covered: no matching rule links them yet.
with counted as (
    select
        sum(auth_count) as auth_count,
        sum(financial_count) as financial_count,
        sum(posting_count) as posting_count,
        sum(ehi_count) as ehi_count,
        sum(load_count) as load_count
    from {{ ref('fct_card_transaction_snapshot') }}
),

compared as (
    select 'fact_card_authorisation' as fact_name, auth_count as snapshot_rows,
        (select count(*) from {{ ref('fact_card_authorisation') }}) as fact_rows
    from counted
    union all
    select 'fact_card_financial', financial_count,
        (select count(*) from {{ ref('fact_card_financial') }})
    from counted
    union all
    select 'fact_card_balance_posting', posting_count,
        (select count(*) from {{ ref('fact_card_balance_posting') }})
    from counted
    union all
    select 'fact_card_ehi_observation', ehi_count,
        (select count(*) from {{ ref('fact_card_ehi_observation') }})
    from counted
    union all
    select 'fact_card_load', load_count,
        (select count(*) from {{ ref('fact_card_load') }})
    from counted
)

select fact_name, snapshot_rows, fact_rows
from compared
where coalesce(snapshot_rows, -1) <> fact_rows
