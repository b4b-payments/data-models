-- A bank-internal movement with no client is never pending, and only those rows are internal.

select f.payment_sk
from {{ ref('fact_payment') }} f
inner join {{ ref('dim_payment_status') }} s
    on s.payment_status_sk = f.payment_status_sk
where f.source_system in ('portal_b4b', 'portal_b4s')
  and (
      (f.account_attribution_status = 'internal' and s.status_source = 'bctn_flags' and s.normalised_status = 'pending')
      or (f.account_attribution_status <> 'internal' and s.normalised_status = 'internal')
  )
