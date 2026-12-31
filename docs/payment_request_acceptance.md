# Request-level payment acceptance

**Status:** proposed, 30 Dec 2026. Approved in principle by Khauram. Not built: two source tables are not loaded.
**Scope:** B4B and B4S outgoing. Oversight failures are already in `fact_payment`.

## Why

`fact_payment` has one row per bank notification. A payment refused before booking has none, so its rate cannot show acceptance. That grain is deliberate (data-engineering `docs/open_questions.md`, decisions 20 and 21) and does not change.

## Design

- **Fact:** `fact_payment_request`, one row per portal `payment_requests` row. It is never added to `fact_payment`.
- **Path:** `payment_requests.id` → `payment_transaction_documents.payment_request_id` → `payments.payment_transaction_document_id`. It gave one row per request in the period below.
- **Acceptance:** `Processed` divided by `Processed` + `Returned` + `ERROR`. Open requests are left out.
- **Time:** request `created_at`, not the booking date. Do not compare one day with `fact_payment`.
- **Money:** as-of FX EUR only.

| Stage of an `ERROR` request | Rule |
|---|---|
| Stopped before a payment | No `payments` row |
| Sent to Cross River | `cross_river_transaction_notification_id` is filled |
| Refused by Banking Circle | `provider_status` is `ERROR` or `Rejected` |
| Not recorded | Anything else. So far only US ACH and NACHA |

## Check on the replica, requests created 30 Nov to 30 Dec 2026

| | B4B | B4S |
|---|---:|---:|
| Processed | 6,631 | 19,027 |
| Returned | 17 | 7 |
| Refused by Banking Circle | 50 | 55 |
| Sent to Cross River | 4 | 0 |
| Not recorded | 8 | 0 |
| Stopped before a payment | 28 | 1 |
| **Acceptance** | **98.4%** | **99.7%** |

## What it needs

| Step | Owner | Can an agent do it on `data`? |
|---|---|---|
| Agree the definition, and whether a retried request counts twice | Compliance, asked by Khauram | No |
| Create DMS full-load and CDC tasks for `payment_requests` and `payment_transaction_documents`, both portals | Khauram | With admin sign-in and approval |
| Add the four tables to `tables.yml`, then build the fact, tests and Cube measure | Khauram | Yes, with approval |

Leave the free-text columns (`comments`, `rejection_message`, `blocker_release_comments`) and `payment_reason` out of the DMS mapping. They can name clients.
