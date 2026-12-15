{{ config(
    alias='dim_account',
    tags=['party', 'mart']
) }}

-- Grain: one portal/Oversight company = float/currency account.
-- Portal accounts link to the CLE on the same portal (B4B or B4S). No GID on accounts.
--
-- Live staging column notes (portal companies):
--   display_name, name, currency, client_legal_entity_id, closed,
--   legal_entity_country (B4B regulated entity: UK / US / LT)
--   NO trading_name / status / bc_company_number
-- Oversight companies:
--   legal_name, trading_name, client_id — NO name / enabled / bc_company_number
--   (bc_company_number + enabled live on oversight clients)

with portal_accounts as (
    select
        'portal_b4b' as source_system,
        cast(c.id as varchar) as source_pk,
        coalesce(c.display_name, c.name, cast(c.id as varchar)) as account_name,
        upper(trim(c.currency)) as currency_code,
        cast(c.client_legal_entity_id as varchar) as entity_source_pk,
        case
            when c.closed then 'closed'
            when c.closed is false then 'open'
            else null
        end as account_status,
        nullif(upper(trim(c.legal_entity_country)), '') as b4b_legal_entity,
        cast(null as varchar) as bc_company_number
    from {{ source('spike_stg', 'stg_b4b_companies') }} c
    where c.client_legal_entity_id is not null

    union all

    select
        'portal_b4s' as source_system,
        cast(c.id as varchar) as source_pk,
        coalesce(c.display_name, c.name, cast(c.id as varchar)) as account_name,
        upper(trim(c.currency)) as currency_code,
        cast(c.client_legal_entity_id as varchar) as entity_source_pk,
        case
            when c.closed then 'closed'
            when c.closed is false then 'open'
            else null
        end as account_status,
        nullif(upper(trim(c.legal_entity_country)), '') as b4b_legal_entity,
        cast(null as varchar) as bc_company_number
    from {{ source('spike_stg', 'stg_b4s_companies') }} c
    where c.client_legal_entity_id is not null
),

oversight_accounts as (
    -- Oversight company is an account under an Agent (stg_oversight_clients).
    select
        'oversight' as source_system,
        cast(c.id as varchar) as source_pk,
        coalesce(c.legal_name, c.trading_name, cast(c.id as varchar)) as account_name,
        cast(null as varchar) as currency_code,
        cast(c.client_id as varchar) as entity_source_pk,
        case
            when cl.enabled then 'enabled'
            when cl.enabled is false then 'disabled'
            else null
        end as account_status,
        cast(null as varchar) as b4b_legal_entity,
        cast(cl.bc_company_number as varchar) as bc_company_number
    from {{ source('spike_stg', 'stg_oversight_companies') }} c
    left join {{ source('spike_stg', 'stg_oversight_clients') }} cl
        on cl.id = c.client_id
),

unioned as (
    select * from portal_accounts
    union all
    select * from oversight_accounts
),

joined as (
    select
        row_number() over (order by u.source_system, u.source_pk) as account_sk,
        e.entity_sk,
        u.source_system,
        u.source_pk,
        u.account_name,
        cur.id as currency_sk,
        u.account_status,
        u.b4b_legal_entity,
        u.bc_company_number,
        getdate() as loaded_at
    from unioned u
    left join {{ ref('dim_entity') }} e
        on e.source_system = u.source_system
       and (
            (u.source_system in ('portal_b4b', 'portal_b4s') and e.entity_type = 'PSU')
         or (u.source_system = 'oversight' and e.entity_type = 'Agent')
       )
       and e.source_pk = u.entity_source_pk
    left join {{ source('spike_live', 'dim_currency') }} cur
        on cur.currency_code = u.currency_code
)

select
    account_sk,
    entity_sk,
    source_system,
    source_pk,
    account_name,
    currency_sk,
    account_status,
    b4b_legal_entity,
    bc_company_number,
    loaded_at
from joined
