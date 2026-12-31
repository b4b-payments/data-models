{{ config(tags=['fx_rate_check']) }}

-- A rate from the last 3 days is zero, negative, or more than 5% away from the rate before it.
-- Only the pairs payments convert through: crypto and similar rates often move this much.
-- Limit: these pairs moved more than 5% on one day in the year to 30 Dec 2026. Wrong ZAR
-- rates in Nov 2024 and Jan 2025 moved 12% to 23%. A real move also fails; check it, then
-- it clears once it is 3 days old. fx_check_date replays the check for a past date.
{% set as_of = "cast('" ~ var('fx_check_date') ~ "' as date)" if var('fx_check_date', '') else 'current_date' %}

with rates as (
    select
        f.currency_code as from_currency,
        t.currency_code as to_currency,
        d.calendar_date as rate_date,
        e.rate,
        lag(e.rate) over (
            partition by e.from_currency_sk, e.to_currency_sk order by d.calendar_date
        ) as previous_rate
    from {{ ref('fact_exchange_rate_daily') }} e
    join {{ source('spike_live', 'dim_date') }} d on d.id = e.date_sk
    join {{ source('spike_live', 'dim_currency') }} f on f.id = e.from_currency_sk
    join {{ source('spike_live', 'dim_currency') }} t on t.id = e.to_currency_sk
    where e.vendor = 'yahoo'
      and t.currency_code in ('GBP', 'EUR', 'USD')
      and f.currency_code <> t.currency_code
      and (
          f.currency_code = 'USD'
          or e.from_currency_sk in (select currency_sk from {{ ref('fact_payment_reporting') }})
      )
)

select from_currency, to_currency, rate_date, rate, previous_rate
from rates
where rate_date between dateadd(day, -3, {{ as_of }}) and {{ as_of }}
  and (rate <= 0 or (previous_rate > 0 and abs(rate / previous_rate - 1) > 0.05))
