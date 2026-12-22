{{ config(materialized='ephemeral', tags=['payments']) }}

-- One row per Oversight incoming payment, keyed by the Banking Circle payment id.
-- A payment can be notified twice, and a bank reference can carry a second payment id.
-- Only the first id is booked, so the first record per bank reference is kept.
-- The company is the owner of the receiving viban. No match leaves company_id null.

with first_record as (
    select min(id) as id
    from {{ source('spike_stg', 'stg_oversight_banking_circle_notifications') }}
    where classification = 'Incoming'
    group by coalesce(nullif(trim(transaction_reference), ''), payment_id)
),
viban as (
    select
        upper(trim(number)) as viban_number,
        min(company_id) as company_id
    from {{ source('spike_stg', 'stg_oversight_vibans') }}
    where nullif(trim(number), '') is not null
    group by 1
),
notification as (
    select
        n.payment_id,
        n.transaction_reference,
        -- The source spells this status both ways. dim_payment_status holds one spelling.
        case when lower(trim(n.status)) = 'processed' then 'Processed' else n.status end as status,
        n.created_at,
        json_extract_path_text(n.payload, 'payment') as payment,
        json_extract_path_text(n.payload, 'payment', 'transfer') as transfer,
        json_extract_path_text(n.payload, 'payment', 'creditorInformation') as creditor
    from {{ source('spike_stg', 'stg_oversight_banking_circle_notifications') }} n
    where n.id in (select id from first_record)
),
field as (
    select
        payment_id,
        transaction_reference,
        status,
        created_at,
        upper(trim(json_extract_path_text(creditor, 'viban', 'account'))) as viban_number,
        cast(nullif(json_extract_path_text(transfer, 'amount', 'amount'), '') as decimal(18, 4)) as amount,
        upper(trim(json_extract_path_text(transfer, 'amount', 'currency'))) as currency_code,
        cast(nullif(json_extract_path_text(creditor, 'creditAmount', 'amount'), '') as decimal(18, 4)) as credited_amount,
        upper(trim(json_extract_path_text(creditor, 'creditAmount', 'currency'))) as credited_currency_code,
        cast(left(nullif(json_extract_path_text(transfer, 'valueDate'), ''), 10) as date) as value_date,
        cast(replace(split_part(coalesce(
            nullif(json_extract_path_text(payment, 'processedTimestamp'), ''),
            nullif(json_extract_path_text(payment, 'latestStatusChangedTimestamp'), '')
        ), '+', 1), 'T', ' ') as timestamp) as processed_at,
        nullif(trim(json_extract_path_text(payment, 'paymentRail')), '') as rail,
        nullif(trim(json_extract_path_text(payment, 'subClassification')), '') as sub_classification,
        nullif(trim(json_extract_path_text(transfer, 'debtorName')), '') as payer_name,
        nullif(trim(json_extract_path_text(transfer, 'debtorAccount', 'account')), '') as payer_account,
        nullif(trim(json_extract_path_text(transfer, 'debtorAccount', 'financialInstitution')), '') as payer_institution,
        nullif(upper(trim(json_extract_path_text(transfer, 'debtorAccount', 'country'))), '') as payer_country_code
    from notification
)

select
    f.*,
    v.company_id,
    -- A UK account number is only unique within its sort code.
    -- The prefix keeps an account apart from a beneficiary id.
    'account:' || coalesce(f.payer_institution, '') || ':' || f.payer_account as payer_key
from field f
left join viban v
    on v.viban_number = f.viban_number
