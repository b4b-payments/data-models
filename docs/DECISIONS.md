# Decisions — data-models

## 2026-12-31 — A few accounts without a client warn instead of stopping the payments publish (final once merged)

**Decision:** `not_null` on `dim_account.entity_sk` warns from 1 account and fails above 100. Owner: Khauram.

**Why:** 31 accounts with no client failed every publish from 16 to 22 Dec, and the retries cost about $470 (estimate from our usage records). A few unlinked accounts are a data gap to fix, not a reason to hold back every payment. Over 100 of the 36,409 accounts would suggest a broken join, so that still stops the publish.

**Trade-off:** payments on those accounts have no client until someone fixes the link. The warning shows only in the payments log and sends no email.

## 2026-12-30 — Bank-internal movements have their own lifecycle status (final)

**Decision (final):** A portal notification with no company on an `Internal` or `Own` rail takes the lifecycle status `internal`, not `pending`. It applies to incoming and outgoing. It is the same rule as `account_attribution_status = 'internal'`. The rows stay in the fact and the grain does not change. A failed, returned or processed flag still wins.

**Why:** These movements never get a portal payment, so they stayed `pending` for ever. They were 966 of the 1,033 outgoing payments booked 1 to 23 Dec 2026 that looked stuck. The replica had the same unlinked rows.

**Result:** 75,965 rows move from `pending` to `internal` over all history. No amount and no other status changes. Cube adds `client_payment_count` and `client_amount_in_eur`, which leave these rows out. `count` and `amount_in_eur` still include them.

**Release order:** run `dbt seed --select payment_status_map` before the model goes live. The hourly run does not load seeds, and without the new row its status test fails. Old rows change only on a full refresh of `fact_payment`.

## 2026-12-30 — The booked-payment rate is not called acceptance (final)

**Decision (final):** `success_rate` is described as processed payments divided by booked payments with a final status. The outgoing rate is `outgoing_booked_not_returned_rate`, shown as "Booked payments not returned (outgoing)".

**Why:** B4B and B4S payments refused before booking have no bank notification, so they are not in the fact. From 30 Nov to 30 Dec 2026 that was 146 requests. An acceptance rate needs the request-level source in [payment_request_acceptance.md](payment_request_acceptance.md).

## 2026-12-22 — fact_payment classifies null account_sk via account_attribution_status (final)

**Decision (final):** `fact_payment` carries `account_attribution_status` with four mutually exclusive values: `attributed` (`account_sk is not null`), `company_missing_cle` (portal `company_id` exists, e.g. B4S companies without a client legal entity), `internal` (no `company_id` and the live rail, `dim_payment_rail_build.payment_rail`, is `Internal` or `Own`), and `unattributed` (no `company_id` on an external or null rail). No payment is assigned a client by guesswork.

**Why:** 78,632 portal payments have no company link. 75,605 (96.2%) are on Banking Circle internal rails: `F101`–`F104`, `F108`, `F110`, `F422`, `F423` and `F504`. The other 3,027 are on external or null rails, with no company link found so far.

**Correction (same day):** The first version accepted only `Internal`. Banking Circle labels `F102` (B4B-to-B4B-FX) as `Own` in the live rail table, so 3,237 internal payments were labelled `unattributed`. The older `dim_payment_rail` copy still says `Internal` for `F102`; do not use it to check this rule.

**Replica check:** All of the unlinked payments were looked up in `fx_settlement_documents`, and none were there. Only a sample of 10 was checked in `payments`, `company_deposits` and `vibans`, with no missing company link found. That sample does not rule out missing links in those three tables.

## 2026-12-22 — Every load is in the snapshot with its own state (final)

**Decision (final):** `fct_card_transaction_snapshot` holds every load and unload. A portal and GPS match is `confirmed_gps`. A row the portal marks as unsuccessful is `failed`, a new state. Any other load without a match is `unmatched`. A GPS-only load keeps its card but has no account or client, because the GPS row names the card's current company and not the one that made the load.

**Why:** Matched loads were labelled `unmatched`, and 4,263,527 loads without a match were missing.

**Result:** 46,218,013 snapshot rows, up from 41,954,486. Loads are 5,592,458 `confirmed_gps`, 2,667,277 `failed` and 1,596,250 `unmatched`. Loads and card transactions share states, so filter on `load_count` to report one of them. The test `fct_card_transaction_snapshot_counts_each_record_once` compares the snapshot with every fact except fees.

**Open:**
- 957,558 loads and unloads that the portal marks as successful have no GPS match. 793,556 of them are B4S loads from 2012 to 2016, and the first B4S match is dated 2016-12-12. 50,326 are B4B unloads from 2021 to 2024 with no processor reference.
- 618,475 GPS loads and unloads have no portal match. Most are from 2025 and 2026 and have no card. The cause is not checked.

## 2026-12-22 — A load belongs to the company that made it (final)

**Decision (final):** On matched loads, `fct_card_transaction_snapshot` takes card, account and client from the portal load row. If that company is not in `dim_account`, account and client stay empty. They are not filled from the GPS row. A `processor_ref` link is dropped when the two load rows name different cards. `rule_version` is `2026-12-22.4`.

**Why:** The portal row carries the company on the load. The GPS row carries the company the card's user belongs to now. They named different clients in 270,410 load groups, nearly all B4S, where one card is often loaded by several companies in turn.

**Result:** 5,592,458 load rows. 32,246 have no card and 161,323 have no account or client. 9 links between different cards are gone. The test `bridge_card_lifecycle_match_same_card` now covers every method.

**Open:**
- Load states, and loads missing from the snapshot: closed by the entry above.
- No card fee is in the snapshot (33,631,840 in `fact_card_fee`), because no matching rule links fees. `fee_count` is always 0.

## 2026-12-22 — Snapshot card, account and client come from one record (final for transactions)

**Decision (final):** `fct_card_transaction_snapshot` takes card, account and client together from one record in the group: the financial first, then the authorisation, balance posting, and EHI observation. A record with a card and an account is preferred over one without. The test `fct_card_transaction_snapshot_client_matches_account` checks that the client owns the account.

**Why:** The three keys were separate `max()` values from financials only, so a row could combine keys from different records, and 8,368,851 matched groups had no card.

**Result:** 125,549 matched groups still have no card, because none of their records has one. 510,008 have no account or client. No key that was already filled changed.

**Open:**
- Card, account and client on load rows, and load links between different cards: closed by the entry above.
- 1,847 transaction groups, on 22 cards, hold records that name different clients.

## 2026-12-22 — Linked card evidence shares one lifecycle group (final)

**Decision (final):** Evidence joined by any chain of links gets one `lifecycle_group_sk`. The matching rules move to `int_card_lifecycle_link`, and `bridge_card_lifecycle_match` adds the group. The authorisation stored on `fact_card_financial.auth_sk` becomes a link (`match_method = 'auth_id'`) when both rows are on the same known card. `rule_version` is `2026-12-22.3`.

**Why:** 16,497,808 portal records sat in two groups, one from `transaction_link` and one from FinId or AuthId. The bridge also lacked 17,611,938 authorisation-to-financial links that the financial fact already stored. One transaction could be counted several times.

**Result:** The snapshot has 41,954,495 rows, down from 75,914,454, and counts each authorisation, financial, posting and EHI row exactly once. No group holds two known cards. The test `bridge_card_lifecycle_match_one_group` fails if a record is in two groups.

**Open:**
- 149,778 financials stay apart from their stored authorisation because a card is unknown, and 2 because the cards differ.
- 10 groups hold more than 500 records, the largest 1,064. They were that size before this change. The cause is not known.
- Card, account and client missing on `confirmed_gps` rows: closed by the entry above.

## 2026-12-22 — transaction_link matches need the same known card (final)

**Decision (final):** `bridge_card_lifecycle_match` links two portal rows by `transaction_link` only when both are on the same known card. The values `0` and `100000000000000` are treated as missing (macro `usable_transaction_link`). A row that fails uses FinId or AuthId, or stays unmatched. `rule_version` is `2026-12-22.2`.

**Why:** 885,563 of 17,958,301 `transaction_link` links joined different cards. The two placeholder values made 625,156 of them. The other 260,407 used ordinary values that repeat across cards, cause unknown.

**Result:** 17,121,179 rows keep a `transaction_link` match, 170,470 moved to FinId or AuthId, and 666,652 are now unmatched (629,511 placeholder, 25,821 with no other row on the same card, 11,320 with no known card). No lifecycle group holds two known cards. The snapshot has 75,914,454 rows, up from 75,206,260. The test `bridge_card_lifecycle_match_same_card` now covers every method except loads.

**Open:**
- About 175,000 same-card `transaction_link` links join rows more than 30 days apart. They may be late events or reused values.
- Records in more than one lifecycle group: closed by the entry above.

## 2026-12-22 — Card matching ignores filler trace IDs (final)

**Decision (final):** `bridge_card_lifecycle_match` treats a trace ID whose last six characters are one repeated digit (`…999999999`, `…000000000`, `…MRL777777`) as missing. Those rows use the next matching method, or stay unmatched. The rule is the macro `usable_traceid`, and `rule_version` is `2026-12-22`.

**Why:** Unrelated Mastercard transactions share these IDs, so 27 lifecycle groups mixed cards, and some clients, through trace links. Filler IDs made 520 links: 168 joined different cards, and at least 171 more joined different transactions on one card. No other trace ID linked two known, different cards.

**Result:** All 181 balance postings that had a filler trace link are still matched, 151 by `fin_id_to_txn_id` and 30 by `transaction_link`. Of the 26 EHI observations, 1 is matched by `transaction_link` and 25 are unmatched. The test `bridge_card_lifecycle_match_same_card` covers the trace, FinId and AuthId methods.

**Follow-up:** `transaction_link` had the same problem. See the entry above.

## 2026-12-22 — dim_entity uses a stable hash key, not row_number (final)

**Decision (final):** `dim_entity.entity_sk` is `fnv_hash(entity_type || '|' || source_system || '|' || source_pk)`. The `row_number()` key and the 1,000,000 offset for Partner rows are gone. `entity_type` is part of the key because a client legal entity and an institution can share a `source_pk` on the same portal (6,006 entities, 5,695 distinct keys without it).

**Why:** `fact_payment` is incremental and stores `entity_sk`, while `dim_entity` is rebuilt on every payments publish. On 2026-12-22 a client legal entity reimport added new rows, `row_number()` renumbered existing entities, and 298,482 payments pointed at the wrong client from about 10:53 to 11:17 UTC, until `fact_payment` was rebuilt. A relationship test does not catch this, because the old number still exists and belongs to another client.

**Applied:** `dim_entity`, `dim_account`, `dim_account_vessel`, `dim_entity_channel`, `fact_payment`, and the card models that store `entity_sk` were rebuilt once to take the new keys.

**Open:** `dim_card`, `dim_cardholder`, `dim_card_product`, `dim_card_scheme`, `dim_gid`, and `dim_vessel` still use `row_number()`. Rebuild everything that stores one of those keys whenever its dimension is rebuilt.

## 2026-12-16 — dim_account uses a stable hash key, not row_number (final)

**Decision (final):** `dim_account.account_sk` is `fnv_hash(source_system || '|' || source_pk)` instead of `row_number() over (order by source_system, source_pk)`.

**Why:** `dim_account` is rebuilt as a full table on every incremental payments publish, while `fact_payment` is incremental and stores `account_sk`. Whenever a full-reimport of `stg_b4b_companies` adds new companies whose string `source_pk` sorts inside the existing range, `row_number()` renumbers existing accounts (762 B4B accounts plus all B4S accounts on the 2026-12-16 reimport), silently breaking joins on unchanged `fact_payment` rows. Hashing `(source_system, source_pk)` matches `fact_payment.payment_sk` and keeps existing keys stable when new companies arrive. One-time full rebuild of `dim_account` and its downstream models (`fact_payment`, `fact_payment_reporting`, and cards/vessel dependents) updates stored keys to the hash.

## 2026-12-16 — Portal companies without a client legal entity stay out of dim_account (open gap)

**Decision (open gap, accepted for now):** `dim_account` keeps only portal companies with a `client_legal_entity_id`. 120 of 269 B4S companies have none, so about 69,100 B4S payments from October 2024 onward (14 companies) have a null `account_sk`. We are leaving them out for now, not guessing an entity for them. Their `entity_sk` test stays on `portal_b4b` and `portal_b4s` as it is.

**Why:** Including them would need an entity-less account and a relaxed `entity_sk` test on portal rows. Cube and BI would then show accounts with no legal entity, which we have not agreed how to report. Revisit once the B4S client legal entity data is fixed upstream or we decide how to report entity-less accounts.

**Related (not a model change):** 213 B4B payments from November to December 2026 point to companies created after the last companies reimport (`stg_b4b_companies` is a full-reimport table, staging max id 25492). A reimport of that table should clear them. Payments with no payment, deposit, or known VIBAN row (about 78,000) stay unattributed, pending a check against the MySQL replica.

## 2026-12-16 — 2022 HRK payments convert at a fixed peg, labelled approximate (final)

**Decision (final):** Croatia adopted the euro on 1 January 2023, and the PassFort/Yahoo catalogue has no HRK pair, so `fx_rate_spine` has no usable HRK rate for 2022. The three portal B4B HRK payments (bctn IDs 12752, 13500, 16945; about 52,800 HRK, about €7,000) convert at the fixed central rate of 7.5345 HRK per EUR (`var hrk_eur_peg`). GBP and USD come from the spine's EUR rate for the same date. Rows that use the peg are tagged `fx_path_* = 'hrk_peg'` and are approximate. Every other currency still uses the spine only. The peg applies only when the source is HRK and the spine has no EUR rate, so a future HRK rate in the spine takes precedence.

**Why:** Consolidated reporting rows must not stay null (see the 2026-11 reporting entry). A fixed rate over a closed currency is a better approximation than dropping the rows, and the tag keeps it visible.

**Tests:** existing `fact_payment_reporting` tests pass for these rows. The compiled logic was checked against the three payments: for example, 24,592 HRK → €3,263.92 → £2,739.63 → $3,332.23.

**Open:** Once the rows are rebuilt, confirm the amounts in Cube and BI, and footnote the 2022 HRK rows as approximate if they appear in a chart.

## 2026-11-03 — Channel is pos, atm, or Visa online; initiation is separate (final)

**Decision (final):** Supersedes the same-day “presentment channel uses remote” entry. `presentment_channel` is `pos`, `atm`, `online`, or `unknown`. `online` is only Visa `CardOnlineFinancial` (`source_system = gps_visa_online`). `initiation` is `remote` or `non_remote` from the portal ecommerce flag, and it does not change the channel. ATM still wins over pos. MCC 6010 and 6011 are `atm` when neither flag is set.

## 2026-11-03 — Presentment channel uses remote, not online (superseded)

**Decision (superseded 2026-11-03):** Replaced the same day. Ecommerce is `initiation = remote`, not a channel value.

## 2026-11-02 — activity_ts is the product-line clock (final)

**Decision (final):** `fact_payment.activity_ts` is the clock for the Payments trial product lines. Portal incoming is `company_deposits.created_at`, else the booking time (`event_ts`). Portal outgoing is `payments.updated_at` when the lifecycle is Processed, Rejected, Returned, Reversed, or Error, else the booking time. Oversight is the processed timestamp, else `created_at`. `event_ts` stays the booking date. `status_updated_at` stays the status clock and is still null on portal incoming.

## 2026-11-02 — fact_card_txn week prove-out (final for this slice)

**Decision (final for week prove-out):** `spike.fact_card_txn` is a derived incremental mart (not SoR). Grain: presentment = one `FinId`; decline = one EHI decline with no FinId. Auth attributes are optional and prefixed `auth_*`. First build uses vars `card_txn_week_start` / `card_txn_week_end` (default 2026-10-20 → 2026-10-26). GPS event clocks use `localdateutc` as MMDDHHMMSS with year from `localdate` (macro `gps_event_ts_utc`). Companion FX table is deferred and will not be named `*_reporting`.

## 2026-11-02 — fact_card_txn carries product + event_ts for Cards BI (final)

**Decision (final):** Materialize `product` (B4B|B4S|OVERSIGHT when resolvable), coalesced `event_ts`, `mcc_group`, and lifecycle gap flags (`missing_auth`, `missing_posting`, `decline_missing_auth`) on `fact_card_txn` so Cards dashboards share Payments-style filters. Window widened to 2026-10-01→2026-11-02 for the first hub default (last 30 days).

## 2026-11-02 — fact_card_txn denormalises LE / company for Cards BI (final for week prove-out)

**Decision (final for week prove-out):** Also store `b4b_legal_entity`, `company_name`, and `entity_name` on `fact_card_txn` (from `dim_account` / `dim_entity` at build) so Cards BI filters do not need Cube joins. Optional Cube joins to `accounts`/`entities` remain for explorers.

## 2026-11-02 — Cards history from 2025-01-01 for demo (final this cut)

**Decision (final this cut):** Widen derived `fact_card_txn` (and FX companions) from existing GPS/portal staging to **2025-01-01 → today**. No DMS re-run. Incremental ticks rewrite only a **7-day** lookback; FX rate ticks restate cards `*_reporting` without rebuilding txn facts. Supersedes the earlier open “~1 year after dashboards agree” plan for this demo.

## 2026-11-02 — Cards 1-year import after dashboard agreement (superseded)

**Decision (superseded 2026-11-02):** Replaced by history-from-2025-01-01 demo cut above.

## 2026-11-02 — Cards load/spend FX companions for Zoho pulse (final for this cut)

**Decision (final for this cut):** `fact_card_load_reporting` and `fact_card_balance_posting_reporting` convert amounts via `fx_rate_spine` (as-of). Cube exposes `portal_load_in_eur` and `ledger_spend_in_eur`. Facts also carry denormalised `product` / `b4b_legal_entity` / company / entity for thin BI SQL. Portal loads and GPS load confirmations stay separate measures (never added).

## 2026-11-02 — dim_currency carries ISO 4217 attributes (final)

**Decision (final):** `spike.dim_currency` exposes ISO 4217 explicitly: `iso_currency_code` (alpha-3, null for non-ISO tickers), `numeric_code` (numeric-3), `minor_units`. `currency_code` remains the catalogue natural key (fiat ISO alpha or crypto ticker). GPS/scheme joins use `currency_code_match` against iso alpha, catalogue code, or numeric. Cube `currencies` exposes all three.

## 2026-11-02 — Never aggregate mixed native currencies (final, standing)

**Decision (final):** Stack-wide: do not SUM mixed native money. Consolidated as-of FX (€ default) or single-currency filtered+labelled only. If the model cannot support that, flag and propose — do not ship. Rule: `no-mixed-currency-aggregates.mdc`.

## 2026-11-02 — Cards BI amounts are consolidated EUR only (final)

**Decision (final):** Never chart mixed native currencies on Cards reports. GPS currency codes are ISO numeric; join `dim_currency` on `numeric_code` or `currency_code`. Publish `fact_card_txn_reporting` (as-of FX via `fx_rate_spine`, same as payments) with settlement/fee in GBP/EUR/USD. Cards hub / lifecycle / mix / settlement-vs-ledger use Cube `settlement_in_eur` / `fee_in_eur` / `portal_load_in_eur` / `ledger_spend_in_eur`. Native `scheme_settlement` stays eng-only. Settlement-vs-ledger EUR conversion closed 2026-11-02.

## 2026-11-02 — B4B legal entity is first-class on the account (final)

**Decision (final):** Payments reporting filters by **B4B legal entity** = portal company `legal_entity_country` (**UK** | **US** | **LT**), promoted as `dim_account.b4b_legal_entity`. Account/company grain — not CLE. CLE `tm_incorporation_country` / `dim_entity.legal_entity_country` stay unused for this cut (currently empty; some CLEs span multiple B4B LEs). Same standing as Product across Cube and all Payments BI.

## 2026-10-30 — dim_country outriggers risk + geo + jurisdiction (demo final)

Thin ISO `dim_country`. Type-1 `dim_country_risk` (Compliance Master Sheet v3), `dim_country_geo` (GeoNames countryInfo), `dim_jurisdiction` (XK / UA-* / PT-*). File pipeline via data-engineering `run_country_ref_load.sh`. No risk SK on `fact_payment`. Industry feeds later.

## 2026-10-30 — EUR payment volume is a view over as-of Yahoo FX (final)

**Decision (final):** Do not store `amount_eur` on `fact_payment` — FX is late-arriving. Publish `fact_exchange_rate_daily` (incremental, grain `from_currency_sk`, `to_currency_sk`, `date_sk`, `vendor`) from `stg_passfort_fx_daily_rates`.

Yahoo pairs are USD-crossed (DKK_USD, USD_EUR, …), not direct DKK_EUR. Convert with identity / direct `from→reporting` / else `from→USD * USD→reporting`, as-of booking date.

**Locked (can change later):** Keep `fact_payment`. Slim **materialized** `fact_payment_reporting` — one row per `payment_sk` with `amount_gbp` / `amount_eur` / `amount_usd`; rebuild on FX cron; Cube/Superset conjoin 1:1. Interim `v_fact_payment_amount_eur` proved as-of via_usd. Pickup: data-engineering `docs/31_fx_reporting_pickup.md`.

Staging keeps up with the PassFort sync cron via watermark merge (`run_fx_incremental.sh`); dbt incremental uses `source_updated_at` plus a 3-day `rate_date` lookback.

## 2026-12-15 — OVERSIGHT reported amount is the transfer value, not the GBP debit (final)

**Decision (final):** Supersedes the 2026-11-01 entry below. For Oversight, `fact_payment.amount` / `currency_sk` use `p.amount` / `p.currency`, the amount sent to the beneficiary. This matches `analytics.Weavr_Payments_Txn`. The cash debited from the client account (`debtorInformation.debitAmount`, GBP for Pleo) stays on `instructed_amount` / `instructed_currency_sk`. The gap is the bank's FX rate (`debtorInformation.fxRate`), not a fee. On the Pleo sample, 216.32 EUR was debited as 187.70 GBP at 1.15246. Pleo has 1,365 outbound rows (about 1.1%) where the debit currency differs from `p.currency`. Weavr has none. The earlier premise that `p.amount` is "often EUR" did not hold: `p.amount`, the transfer, and the credit currency always match. Consolidated EUR comes from as-of FX in `fact_payment_reporting` on the `amount` currency. Transfer stays on `settled_amount` / `settled_currency_sk`.

**Status:** Model change on `feature/oversight-entity-link`. Existing Oversight rows change only when the model is rebuilt (weekly full refresh or a targeted rebuild). Not yet run on UAT.

## 2026-11-01 — OVERSIGHT native amount is debit, not transfer EUR (superseded 2026-12-15)

**Decision (superseded):** For Oversight, `fact_payment.amount` / `currency_sk` used `debtorInformation.debitAmount` when present. Replaced by the 2026-12-15 entry above.

## 2026-11-01 — fact_payment_reporting must fully convert (final)

**Decision (final):** Consolidated reporting rows must never leave `amount_gbp` / `amount_eur` / `amount_usd` null, and `fx_matched_*` must all be true. Missing FX paths are test failures, not soft gaps.

**Tests:** schema `not_null` + `fx_matched_*` accepted `true`; singular `fact_payment_reporting_unmatched_fx`, `fact_payment_reporting_coverage` (1:1 with `fact_payment`), `fact_payment_reporting_identity_amounts`.

**Resolved 2026-12-16:** the 3 historical B4B `HRK` payments (2022) now convert at the fixed HRK→EUR peg. See the 2026-12-16 entry above.

## 2026-10-30 — Counterparty grain is the account, and the other role is unknown (final for this phase)

**Decision (final for this phase):** From the council review of the same date. `dim_party` is one row per product and trimmed counterparty account for B4B and B4S, and one row per product and `beneficiary_id` for OVERSIGHT. The fact hashes that key from the payment row. A blank account hashes the single token `~unknown`. The name is a label, not part of the key.

The client stays on the fact as `account_sk` and `entity_sk`. There is no party bridge. Outgoing, including an Oversight row defaulted to Outgoing, writes the external key to `creditor_party_sk` and `~unknown` to `debtor_party_sk`. Incoming does the opposite. The client is not written into either role key.

The micro-batch may keep the spelling from the row that first inserts the key. The weekly refresh sets the display name to the most common non-blank spelling, and stores a client count and a name count. Those counts are not in the hash. A later spelling changes the label. The key and the amounts stay as booked. Financial institution and country are weekly attributes on the party. They are blank too often to be part of the hash. B4B institution is blank on 121,000 of 1,213,313 notifications, and country is blank on 49,864.

B4B and B4S stay separate until overlap is measured. Product is in the key, so a later collapse rewrites party keys already stored on the fact. OVERSIGHT uses `beneficiary_id` until a beneficiary table is staged. Whether one `beneficiary_id` is reused across clients is unmeasured.

In Cube, the external party on a fact row is the role key that is not `~unknown`. Questions about who pays a party, top counterparties, and whether two clients share a party exclude that token. A party that is a creditor on one payment and a debtor on another is the same party, so those questions read both role keys.

The account used by 1,398 B4B clients and the account that carries 775 names are separate maxima. They were not shown to be the same account, and what either is remains unknown. Payment count and value on each are unmeasured, so neither is treated as dominating the book.

## 2026-10-30 — New payment keys are hashes computed on the fact (final)

**Decision (final):** Each new payment surrogate key (`payment_status_sk`, `source_status_sk`, `payment_profile_sk`, `failure_reason_sk`, `payment_type_sk`, `debtor_party_sk`, `creditor_party_sk`, `debtor_country_sk`, `creditor_country_sk`) is `fnv_hash` of its natural key, calculated in `fact_payment`. The dimension uses the same expression. A null natural key hashes the token `~unknown`, and every new dimension carries that row.

The fact does not join a dimension to obtain the key. The dimension and the fact can build in either order, an incremental tick does not wait on a dimension refresh, and a rebuild does not renumber a key. `payment_sk` already works this way.

Schema work still waits on the open thin-fact gates in data-engineering `tasks/todo.md`.

## 2026-10-30 — Counterparty name is visible in Cube for now (final for this phase)

**Decision (final for this phase):** `dim_party` name, financial institution, and country go into the Cube payments model. Every person who can open B4B BI can see them. The account number stays off Cube; `dim_party` stores a hash of it.

Restrictions wait until the BI rollout. Cube has one SQL password and no per-user rules today, so there is no second role to attach the name to.

## 2026-10-30 — Payment fact stays thin (proposed, not final)

**Status:** open. Do not change `fact_payment` until this is accepted.

**Proposal:** `fact_payment` keeps surrogate keys, `source_system`, `source_payment_id`, additive amounts, and `loaded_at` / `batch_run_id`. Status labels, direction, SCA, names, account numbers, country names, and reason text move to dimensions. Rates and ratios are calculated in Cube.

Grain stays one BCTN for B4B and B4S, and one Oversight payment. Evidence and the column list are in data-engineering [30_payment_fact_gap_analysis.md](../../data-engineering/docs/30_payment_fact_gap_analysis.md).

Lifecycle status for a linked portal outgoing payment is `payments.status`, not BCTN `status`. BCTN `status` is only `pending` or `failed` and stays on the fact as the raw operational status until the status dimension exists. The outgoing status clock is `payments.updated_at`. Portal `transaction_date` is a date, so `event_ts` stays the booking date at midnight until charts move.

One external party per payment. The accepted party grain is the 30 Oct 2026 council decision above. Debtor and creditor are role keys, not a bridge. The client side remains `account_sk`. CLE country is not the payment country.

`fee_amount` is out until a payment fee source exists. `fact_exchange_rate` is for reporting conversion only, and it needs a refresh: the current 513,378 rows were loaded on 5 Aug 2026.

## 2026-10-30 — An incremental run drops a fact row whose source key is gone

**Decision:** Before `delete+insert`, an incremental `fact_payment` run deletes a row when its changed Oversight payment id or Banking Circle notification id is in `pipeline_changed_key` for this `pipeline_run_id` and is no longer in staging. A key that is still in staging is updated by the existing select. A full refresh does not use this delete.

## 2026-10-29 — fact_payment incremental keys (final for the micro-batch)

**Decision:** `fact_payment` is incremental with `unique_key` `(source_system, source_payment_id)` and `delete+insert`. `payment_sk` is `fnv_hash(source_system || '|' || source_payment_id)`, so a rebuild does not renumber the fact. An incremental run reads only the Banking Circle notification ids and Oversight payment ids in `spike.pipeline_changed_key` for `pipeline_run_id`. A full refresh ignores that filter. The full `payment_sk` uniqueness test is tagged `weekly_reconcile` and is not part of the micro-batch test selection.

## 2026-10-29 — dbt extension language server (final for this project)

**Decision (final):** The published project opts into dbt v2 static analysis so the dbt VS Code extension can run its full language server (column lineage, column go-to-definition, type checks).

- `dbt_project.yml` sets `+static_analysis: strict` on models, data tests, and sources.
- Property YAML uses `data_tests` (the `tests` key is the deprecated alias).
- `require-dbt-version` is `[">=1.12.0", "<3.0.0"]` so dbt v2 can parse the project. The UAT runner stays `dbt-core==1.12.6` in `~/.local/share/dbt/venv`. dbt version ranges are a single AND, so the project file can no longer exclude the 1.13 beta by itself.

Strict mode is enforced by dbt v2. dbt 1.12 stores the config and does not run static analysis.

## 2026-10-28 — Product is first-class (final)

**Decision (final):** **Product** is a native reporting attribute for payments and party dims. Dashboards and Cube must filter / break down by product without inventing joins.

| Code | Meaning |
|---|---|
| `B4B` | Bread for Business portal |
| `B4S` | Bread for Scrap portal |
| `OVERSIGHT` | Oversight |

**Not the same as** `source_system` (`portal_b4b` / `portal_b4s` / `oversight`) — that is technical lineage. Product is the business lens users see.

**Model:**

- `dim_entity.platform` holds these codes. As of 29 Oct 2026 the mart also selects `product` with the same value. Cube `entities.product` reads `product`. `platform` stays so older SQL still runs.
- Facts must always resolve to a product (via entity, or a denormalised `product` on the fact).
- Cube exposes a **`product`** dimension on payments and entities (not only `source_system`).

Related: Airbyte not in active path (2026-10-28); no user-facing “star” naming.

## 2026-10-29 — Oversight null payment_direction defaults to Outgoing (final)

Oversight rows without `banking_circle_api_response.payment.classification` are failed BC error payloads (no payment object). Product is outbound initiation; coalesce those to `Outgoing` in `fact_payment` instead of leaving null.
