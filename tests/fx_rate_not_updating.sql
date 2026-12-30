{{ config(tags=['fx_rate_check']) }}

-- A currency we take payments in has had no real rate for more than 5 days.
-- The source fills a missing day with a copy of the last rate, marked 'carry', so
-- those rows are ignored: with them, a stuck currency looks up to date.
-- Limit: the longest normal gap from 2021 to 2026 was 5 days (Easter 2025).
-- fx_check_date replays the check for a past date.
{% set as_of = "cast('" ~ var('fx_check_date') ~ "' as date)" if var('fx_check_date', '') else 'current_date' %}

with used as (
    select distinct r.currency_sk
    from {{ ref('fact_payment_reporting') }} r
    join {{ source('spike_live', 'dim_date') }} d on d.id = r.date_sk
    where d.calendar_date between dateadd(day, -90, {{ as_of }}) and {{ as_of }}
)

select
    f.currency_code as from_currency,
    t.currency_code as to_currency,
    max(d.calendar_date) as newest_real_rate
from {{ ref('fact_exchange_rate_daily') }} e
join {{ source('spike_live', 'dim_date') }} d on d.id = e.date_sk
join {{ source('spike_live', 'dim_currency') }} f on f.id = e.from_currency_sk
join {{ source('spike_live', 'dim_currency') }} t on t.id = e.to_currency_sk
where e.vendor = 'yahoo'
  and coalesce(e.origin, '') <> 'carry'
  and t.currency_code in ('GBP', 'EUR', 'USD')
  and f.currency_code <> t.currency_code
  -- USD is a step in every other conversion.
  and (f.currency_code = 'USD' or e.from_currency_sk in (select currency_sk from used))
  and d.calendar_date <= {{ as_of }}
group by 1, 2
having max(d.calendar_date) < dateadd(day, -5, {{ as_of }})
