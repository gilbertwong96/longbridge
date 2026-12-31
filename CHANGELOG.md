# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.1] - 2027-01-01

### Changed

- **`protox` 2.1.0 → 2.2.0, with `lib/generated/longbridge_protos.ex` regenerated.** The package now requires `protox` `~> 2.2` (previously `~> 2.0`), because the regenerated modules assert protox's generator version 3 and no 2.0.x or 2.1.x runtime accepts it. Decoding a singular embedded message carried across multiple wire occurrences no longer copies quadratically, and packed repeated fields decode faster.

### Security

- **`mint` 1.11.0 → 1.12.2 and `hpax` 1.1.0 → 1.1.1.** mint 1.12.0 fixes six vulnerabilities in the HTTP client the SDK's REST transport uses (CA trust-anchor handling, HTTP/2 header-block lifetime, quadratic HTTP/1 line and `connection`/`transfer-encoding` parsing, and the HTTP/2 `PING`-flood and `content-length` error paths), and mint 1.12.2 bounds server-supplied `content-length` values (CVE-2026-155482). hpax 1.1.1 fixes three HPACK vulnerabilities (CVE-2026-144493, CVE-2026-129527, CVE-2026-139970) in the HTTP/2 header compression.

## [0.4.0] - 2026-12-07

### Added

- **Replaceable JSON backend.** Every JSON encode and decode now goes through `Longbridge.JSON`, which reads `config :longbridge, :json_library` on each call. The default is Elixir's built-in `JSON` module, so no dependency is added and behavior is unchanged unless you set the key:

  ```elixir
  # Torque (sonic-rs NIF) or Jason
  config :longbridge, :json_library, Torque
  ```

  A backend exports `encode!/1` (term to a binary — request bodies are hashed for the request signature) and `decode/1` (JSON binary to `{:ok, term}` or `{:error, reason}`, with objects decoded to string-keyed maps, which is how the `"code"`/`"data"` envelope and the stored token file are read). Neither Torque nor Jason is a runtime dependency of this package — add whichever you choose to your own deps.

- **Boot-time validation of `:json_library`.** `Longbridge.Application.start/2` checks the setting before the supervision tree starts. A module that cannot be loaded, a loaded module missing either callback, and `Longbridge.JSON` itself all stop the application with an `ArgumentError` naming the config key, instead of failing on the first request.

## [0.3.0] - 2026-10-04

### Changed

- **`protox` 2.0.9 → 2.1.0, with `lib/longbridge/_protos.ex` regenerated** —
  protox 2.1.0 raises its generator version to 2, so the pre-generated modules
  were rebuilt against it. Same 98 modules; the file shrinks from 27,584 to
  23,965 lines. Decoding changes callers can observe: a known field number
  carrying an unexpected wire type is now kept as an unknown field instead of
  being parsed with the field's expected parser (matching the reference Go and
  Rust implementations), and a map entry whose key or value sub-field uses an
  unsupported wire type now raises `%Protox.DecodingError{}` instead of
  `CaseClauseError`. `%Protox.EncodingError{}` is also returned for more
  invalid field values, so callers matching the exact exception struct inside
  `Protox.encode/1`'s `{:error, exception}` tuple may see a different type.
  Measured locally against v0.2.1 on this SDK's own message types
  (`scripts/bench_proto.exs`, three runs per tree, identical per-workload
  checksums): encoding is 13–23% faster with 29–37% fewer reductions, and
  decoding is 37–39% faster with 60–70% fewer reductions and 31–46% less
  allocation. Method and raw numbers are in the
  [v0.3.0 benchmark report](https://github.com/gilbertwong96/longbridge/blob/main/benchmarks/v0.3.0.md).

### Fixed

- **`TradeContext.start_link/2` no longer makes a network call in `init/1`** —
  it previously fetched the WebSocket one-time password there, so a single
  transient connect timeout (Mint/Finch `:timeout` after ~5s) failed `init/1`
  and took the caller's supervision tree down with it.
  `Longbridge.WSConnection` fetches its own OTP during its own init and keeps
  returning `{:ok, _}` with a scheduled reconnect when that fetch fails — the
  path `QuoteContext` already used. `skip_connection: true` performs no network
  call either, and the internal `state.ws_config` field is gone
  (`state.http_config` holds the original config).

### Security

- **`mint` 1.9.3 → 1.11.0 and `finch` 0.23.0 → 0.24.0** — mint 1.11.0 fixes
  three vulnerabilities in the HTTP client the SDK's REST transport uses
  (unbounded HTTP/2 header-list allocation, unbounded HTTP/2 frame buffering,
  and HTTP/1 chunked-framing divergence). finch 0.24.0 is the release that
  closes the stale-connection window mint 1.11 exposes, so the two move
  together.

## [0.2.1]

### Fixed

- **Reconnect after an idle timeout no longer uses a stale OTP** — the
  one-time password was previously written over `config.token`, so
  reconnects reused the spent OTP and failed auth (status 5), and the
  follow-up token refresh failed with 401 as well. The OTP now lives in
  a separate `socket_token` field and is re-derived on every connect.
- **`order_type` atoms map to the Longbridge enum names** (`:lo` →
  `"LO"`, `:elo` → `"ELO"`, `:market` → `"MO"`, ...) instead of being
  camelized, so typed order submission sends the correct wire values.
- **HTTP POST/PUT requests send `Content-Type: application/json`** —
  the server ignored JSON bodies without the header, breaking order
  placement and other write endpoints.
- **`order_changed` push events are decoded from the real server
  format** (topic `private`, `event`/`data` wrapper) — `on_order_changed`
  callbacks now receive the order payload itself.
- **Stopping a `TradeContext` or `QuoteContext` also stops its WebSocket
  connection** — previously the connection kept reconnecting in the
  background after the context process exited.

## [0.2.0]

### Added

- **`Longbridge.QuoteContext.candlesticks_paginated/3`** — fetch up to N
  K-line bars across multiple `candlesticks/3` calls. Deduplicates by
  timestamp to avoid infinite loops when the API returns the same recent
  bars on every call (e.g. paper-trading accounts where the historical
  window is unavailable), and returns candles sorted oldest-first.
  Rate-limited by the SDK's connection-level throttle.

### Fixed

- **`mix credo --strict` `FunctionArity` finding** —
  `Longbridge.QuoteContext.paginate/9` took 9 parameters, exceeding
  the max-8 limit and causing the strict Credo run to exit with rc=8.
  The two loop-state arguments (`acc`, `seen`) have been collapsed
  into a single `state` map, dropping the arity to 8. Public API is
  unchanged.
- **README `Longbridge.TradeContext.cancel_order/2` example** — the
  install/quickstart snippet destructured the return as `:ok`; the
  function's `@spec` returns `{:ok, map()}`. The snippet now pattern-
  matches the actual tuple shape.

## [0.1.2]

### Changed

- **Pre-generated protobuf modules** — `lib/longbridge/_protos.ex` now ships
  the compiled output of `mix protox.generate` instead of using `use Protox,
  files: [...]`. **Downstream consumers no longer need `protoc` installed** to
  compile the SDK. `protoc` is only required for maintainers regenerating the
  modules after a `.proto` change (run `mix gen_protos`). The `protos/` source
  files are kept in the package so consumers can inspect the schema.
- **Removed the `protoc` build-time requirement** from the README installation
  instructions (no longer needed thanks to pre-generated modules).

## [0.1.1]

### Changed

- **Dropped the `jason` dependency** in favor of the built-in `JSON` module
  (Elixir 1.20+). All encode/decode call sites in `lib/` and `test/` now use
  `JSON.encode!/1` / `JSON.decode/1`. `jason` remains only as a transitive
  dependency of `req` and `ex_doc`.
- **Removed the redundant License section** from the README; the MIT LICENSE
  file now ships with the package and is linked via the badge.

## [0.1.0] — Initial beta release

Initial public beta. The SDK implements the Longbridge OpenAPI binary protocol
over WebSocket for the **quote** and **trade** endpoints, plus 8 HTTP-backed
context modules for alerts, asset, calendar, content, DCA, fundamental,
market, portfolio, screener, sharelist, and quote-HTTP endpoints.

The SDK is feature-complete against the upstream protocol for the pinned
`longbridge/openapi-protobufs@gen/go/v0.7.0` protobuf definitions.

### Added

- **`Longbridge.QuoteContext` realtime push-data cache** — `realtime_quote/2`,
  `realtime_depth/2`, `realtime_brokers/2`, `realtime_trades/3`, and
  `reset_realtime_cache/1`. Mirrors the in-memory store pattern from the
  upstream Rust/Go SDKs, backed by an ETS table owned by the context.
- **`Longbridge.QuoteContext.RealtimeStore`** — internal GenServer that owns
  the `:longbridge_quote_realtime` ETS table.
- **`Longbridge.QuoteHTTPContext.filings/2`** — regulatory filings for a
  symbol (e.g. SEC 10-K, 10-Q). Mirrors `Filings` from upstream.
- **`Longbridge.QuoteHTTPContext.symbol_to_counter_ids/2`** — HTTP-only
  batch symbol → counter_id lookup. For local-first resolution with
  embedded directory + cache, use `Longbridge.Symbol.resolve_counter_ids/2`.
- **`Longbridge.OAuth.InMemoryTokenStorage`** — in-memory implementation of
  the `Longbridge.OAuth.TokenStorage` behaviour for tests and ephemeral CLI
  sessions. Mirrors the v4.2.0 in-memory storage patterns from upstream.
- **`Longbridge.TradeContext` HTTP 401 auto-refresh + retry** — all HTTP
  calls (`order_detail`, `today_orders`, `submit_order`, etc.)
  automatically retry once on a `401 Unauthorized` response after refreshing
  the access token via `Config.refresh_access_token/2`.
- **`Longbridge.OAuth.load_token/2` `:refresh_skew` option** — refresh
  tokens proactively when within `:refresh_skew` seconds of expiry.
  Default `0` (only refresh after expiry).
- **`Longbridge.OAuth.load_token/2` error wrapping** — refresh failures are
  now wrapped as `{:error, {:refresh_failed, reason}}` (network/parse
  errors) or `{:error, {:refresh_token_revoked, error, data}}` (server
  rejected, user must re-authorize). Previously these were indistinguishable
  from "no token file" errors.

### Changed

- **`Longbridge.QuoteHTTPContext.option_volume` paths renamed** —
  `GET /v1/quote/option-volume` → `/v1/quote/option-volume-stats` and
  `/v1/quote/option-volume-daily` → `/v1/quote/option-volume-stats/daily`.
  Params renamed `start_date`/`end_date` → `start`/`end`. Response shapes
  updated. Mirrors upstream renaming.
- **`Longbridge.TradeContext.estimate_max_purchase_quantity/2` endpoint
  corrected** — `POST /v1/trade/estimate` → `GET /v1/trade/estimate/buy_limit`
  with query params (matches upstream).
- **`Longbridge.TradeContext.replace_order` and `cancel_order` HTTP methods
  corrected** — both were using `POST /v1/trade/order/{replace,cancel}`
  which don't exist. Now use `PUT /v1/trade/order` and
  `DELETE /v1/trade/order?order_id=...` matching upstream.

### Endpoints

- **QuoteContext** (28 methods) — static_info, quote, option_quote,
  warrant_quote, depth, brokers, participant_broker_ids, trades, intraday,
  candlesticks, history_candlesticks_by_offset, history_candlesticks_by_date,
  option_chain_date, option_chain_strike_info, warrant_issuer_info,
  warrant_list, calc_index, capital_flow_intraday, capital_flow_distribution,
  market_trade_period, market_trade_day, subscription, subscribe, unsubscribe,
  user_quote_profile, typed push callbacks
  (`set_on_quote/depth/brokers/trades`)
- **TradeContext** (16 methods) — submit_order, replace_order, cancel_order,
  history_orders, today_orders, history_executions, today_executions,
  order_detail, account_balance, cash_flow, fund_positions, stock_positions,
  margin_ratio, estimate_max_purchase_quantity, subscribe/unsubscribe (push)
- **QuoteHTTPContext** (15 methods) — short_positions, option_volume,
  option_volume_daily, security_list, watchlist_groups CRUD + update_pinned,
  market_temperature, history_market_temperature, short_trades
- **Other HTTP contexts** — AlertContext, AssetContext, CalendarContext,
  ContentContext, DCAContext, FundamentalContext, MarketContext,
  PortfolioContext, ScreenerContext, SharelistContext

### Transport

- WebSocket transport via Mint + Finch (binary protocol with custom
  11/10/5-byte header layouts, gzip-compressed response bodies)
- HTTP transport via Finch for REST endpoints (HMAC-SHA256 signed)
- Pluggable OAuth token storage (`Longbridge.OAuth.TokenStorage` behaviour)
  with default `Longbridge.OAuth.FileTokenStorage`

### Test coverage

- 642 tests pass, 0 credo, 0 dialyzer, 0 ex_dna, 0 reach.
- Total coverage: 90.8% (above 89% threshold).
- `Longbridge.TradeContext`: 95.9%.
- `Longbridge.QuoteContext.RealtimeStore`: 100%.

[0.3.0]: https://github.com/gilbertwong96/longbridge/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/gilbertwong96/longbridge/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/gilbertwong96/longbridge/compare/v0.1.2...v0.2.0
[0.1.2]: https://github.com/gilbertwong96/longbridge/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/gilbertwong96/longbridge/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/gilbertwong96/longbridge/releases/tag/v0.1.0
