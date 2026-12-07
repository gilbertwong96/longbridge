# Replaceable JSON Backend Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let an application replace the SDK's JSON backend with one config line, so Torque (or Jason) can decode Longbridge JSON instead of the built-in `JSON`.

**Architecture:** A new `Longbridge.JSON` facade owns the contract (`encode!/1` + `decode/1`), reads `config :longbridge, :json_library` per call, and is validated once at boot by `Longbridge.Application`. Every `lib/` call site goes through the facade; nothing else changes.

**Tech Stack:** Elixir 1.20 (stdlib `JSON`), Torque 0.5 (dev/test only), ExUnit with a real Bandit-backed fake HTTP server (`Longbridge.TestSupport.FakeHTTPServer`).

**Spec:** `docs/superpowers/specs/2026-12-07-json-backend-design.md`

## Global Constraints

- Elixir `~> 1.20`; the default backend is the stdlib `JSON` module — the package gains no runtime dependency.
- Contract: `encode!/1` (term → binary, raising) and `decode/1` (binary → `{:ok, term()} | {:error, term()}`). No `decode!/1`.
- Config key is exactly `:longbridge, :json_library`; explicit `nil` means "use the default".
- Never write `alias Longbridge.JSON` in `lib/` or `test/` — call sites spell `Longbridge.JSON.encode!` / `.decode` so the stdlib `JSON` is never shadowed. Modules that call the facade more than twice may instead `import Longbridge.JSON, only: [encode!: 1, decode: 1]` and call it bare (`Credo.Check.Design.AliasUsage`); aliasing remains forbidden.
- Every public function gets an `@spec`; `validate!/0` is public with `@doc false`.
- Tests that touch app env are `async: false` and restore it in `on_exit`.
- No CHANGELOG section in this plan: this repo adds version sections in `chore: prepare vX.Y.Z release` commits (see `ea2cabf` for 0.3.0). Next release is 0.4.0.
- `mix ci` must exit 0 before the work is called done (AGENTS.md).
- Commit messages: conventional prefix, no mention of AI tooling.
- If `mix deps.get` cannot fetch the Torque NIF (no network / unsupported arch), stop and report; do not silently drop the dependency.

## Review Focus

- `:json_library` names a module that loads but lacks a callback → boot fails with an `ArgumentError` that names the missing function(s).
- `:json_library` is not an atom (a string, a list) → `library/0` raises `ArgumentError` naming the config key, not `UndefinedFunctionError` mid-request.
- A backend's `decode/1` returns `{:error, reason}` (Torque returns `{:error, binary}`) → `HTTPClient.request/5` keeps its raw-body fallback and OAuth keeps returning `:invalid_json`.
- `:json_library` is set to `nil` explicitly → falls back to stdlib `JSON`.
- A backend returns string-keyed maps (all three supported libraries do) → `HTTPClient.request_json/5`'s `%{"code" => 0, "data" => data}` unwrapping is unchanged (covered by the existing context suite).

---

### Task 1: `Longbridge.JSON` facade and boot validation

**Files:**
- Create: `lib/longbridge/json.ex`
- Create: `test/support/stub_json.ex`
- Create: `test/support/error_json.ex`
- Create: `test/longbridge/json_test.exs`
- Modify: `lib/longbridge/application.ex:7-9` (first line of `start/2`)

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `Longbridge.JSON.library() :: module()`
  - `Longbridge.JSON.encode!(term()) :: binary()`
  - `Longbridge.JSON.decode(binary()) :: {:ok, term()} | {:error, term()}`
  - `Longbridge.JSON.validate!() :: :ok` (`@doc false`)
  - `Longbridge.TestSupport.StubJSON` — `encode!/1` returns `~s({"stub":true})`, `decode/1` returns `{:ok, %{"stub" => true}}`
  - `Longbridge.TestSupport.ErrorJSON` — exports only `decode/1`, returning `{:error, :stub_failure}`

- [ ] **Step 1: Write the two test backends**

`test/support/stub_json.ex`:

```elixir
defmodule Longbridge.TestSupport.StubJSON do
  @moduledoc false

  @spec encode!(term()) :: binary()
  def encode!(_term), do: ~s({"stub":true})

  @spec decode(binary()) :: {:ok, term()} | {:error, term()}
  def decode(_json), do: {:ok, %{"stub" => true}}
end
```

`test/support/error_json.ex`:

```elixir
defmodule Longbridge.TestSupport.ErrorJSON do
  @moduledoc false

  @spec decode(binary()) :: {:error, term()}
  def decode(_json), do: {:error, :stub_failure}
end
```

- [ ] **Step 2: Write the failing test**

`test/longbridge/json_test.exs`:

In the committed test this uses `import Longbridge.JSON` with bare calls to satisfy `Credo.Check.Design.AliasUsage` (see Global Constraints).

```elixir
defmodule Longbridge.JSONTest do
  use ExUnit.Case, async: false

  alias Longbridge.TestSupport.{ErrorJSON, StubJSON}

  setup do
    Application.delete_env(:longbridge, :json_library)
    on_exit(fn -> Application.delete_env(:longbridge, :json_library) end)
    :ok
  end

  defp use_library(module), do: Application.put_env(:longbridge, :json_library, module)

  test "library/0 defaults to the built-in JSON module" do
    assert Longbridge.JSON.library() == JSON
  end

  test "library/0 treats an explicit nil as the default" do
    use_library(nil)
    assert Longbridge.JSON.library() == JSON
  end

  test "library/0 rejects a non-atom setting" do
    use_library("Torque")

    assert_raise ArgumentError, ~r/:longbridge, :json_library/, fn ->
      Longbridge.JSON.library()
    end
  end

  test "encode!/1 delegates to the configured backend" do
    use_library(StubJSON)
    assert Longbridge.JSON.encode!(%{name: "x"}) == ~s({"stub":true})
  end

  test "decode/1 delegates to the configured backend" do
    use_library(StubJSON)
    assert Longbridge.JSON.decode(~s({"code":0})) == {:ok, %{"stub" => true}}
  end

  test "decode/1 forwards a backend error unchanged" do
    use_library(ErrorJSON)
    assert Longbridge.JSON.decode("{}") == {:error, :stub_failure}
  end

  test "validate!/0 accepts a backend with both callbacks" do
    use_library(StubJSON)
    assert Longbridge.JSON.validate!() == :ok
  end

  test "validate!/0 names the missing callback" do
    use_library(ErrorJSON)

    assert_raise ArgumentError, ~r/missing encode!\/1/, fn ->
      Longbridge.JSON.validate!()
    end
  end

  test "validate!/0 lists every missing callback" do
    use_library(Enum)

    assert_raise ArgumentError, ~r/missing encode!\/1, decode\/1/, fn ->
      Longbridge.JSON.validate!()
    end
  end

  test "validate!/0 rejects a module that cannot be loaded" do
    use_library(Does.Not.Exist)

    assert_raise ArgumentError, ~r/module cannot be loaded/, fn ->
      Longbridge.JSON.validate!()
    end
  end
end
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `mix test test/longbridge/json_test.exs`
Expected: FAIL — `Longbridge.JSON.library/0 is undefined` (module does not exist).

- [ ] **Step 4: Implement the facade**

`lib/longbridge/json.ex` — exact module, with `library/0` handling the `nil` and non-atom cases, and `validate!/0` raising these exact reasons:

- module not loadable → `"module cannot be loaded"`
- missing callbacks → `"missing " <> Enum.join(missing, ", ")` where `missing` is built from `[encode!: 1, decode: 1]` in that order, rendered as `"encode!/1"` / `"decode/1"`
- message prefix for every case: `"config :longbridge, :json_library must be a module exporting encode!/1 and decode/1, got #{inspect(module)}"`

Full contract to write:

```elixir
defmodule Longbridge.JSON do
  @moduledoc """
  JSON backend used by every encoder and decoder in the SDK.

  The backend is a module set in your application config:

      config :longbridge, :json_library, Torque

  It must export:

    * `encode!/1` — term to a JSON binary, raising on failure
    * `decode/1` — JSON binary to `{:ok, term()}` or `{:error, reason}`

  Elixir's built-in `JSON` is the default, so this package needs no JSON
  dependency. `Jason` and `Torque` satisfy the same contract and both decode
  objects into string-keyed maps.

  The module is read on every call, so a test can swap it with
  `Application.put_env/3`. `Longbridge.Application` runs `validate!/0` at boot,
  so a bad setting stops the application with an `ArgumentError` naming the
  config key instead of failing on the first request.
  """
end
```

with, in the body:

```elixir
@default_library JSON

def library, do: ...   # Application.get_env/3, nil → @default_library, non-atom → raise
def encode!(term), do: library().encode!(term)
def decode(json) when is_binary(json), do: library().decode(json)
@doc false
def validate!(), do: ...
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `mix test test/longbridge/json_test.exs`
Expected: PASS — 10 tests, 0 failures.

- [ ] **Step 6: Wire validation into boot**

In `lib/longbridge/application.ex`, make `Longbridge.JSON.validate!/0` the first statement of `start/2`, before `children = [...]`.

- [ ] **Step 7: Run the touched checks**

Run: `mix compile --warnings-as-errors && mix format --check-formatted && mix test test/longbridge/json_test.exs`
Expected: exit 0 for all three.

- [ ] **Step 8: Commit**

```bash
git add lib/longbridge/json.ex lib/longbridge/application.ex test/support/stub_json.ex test/support/error_json.ex test/longbridge/json_test.exs
git commit -m "feat: add a configurable JSON backend" -m "Longbridge.JSON owns the encode!/1 + decode/1 contract, reads config :longbridge, :json_library per call, and defaults to the stdlib JSON module. Longbridge.Application validates the setting at boot so a bad module fails there instead of on the first request."
```

---

### Task 2: Route every `lib/` call site through the facade

**Files:**
- Modify (28 `encode!` + 7 `decode` call sites): `lib/longbridge/alert_context.ex`, `content_context.ex`, `dca_context.ex`, `fundamental_context.ex`, `http_client.ex`, `market_context.ex`, `oauth.ex`, `oauth/file_token_storage.ex`, `oauth/token_storage.ex`, `quote_http_context.ex`, `screener_context.ex`, `sharelist_context.ex`, `symbol.ex`, `trade_context.ex`
- Create: `test/longbridge/json_backend_test.exs`

**Interfaces:**
- Consumes: `Longbridge.JSON.encode!/1`, `Longbridge.JSON.decode/1`, `Longbridge.TestSupport.StubJSON`, `Longbridge.TestSupport.ErrorJSON` (Task 1).
- Produces: nothing new; all public API signatures and error shapes are unchanged.

- [ ] **Step 1: Write the failing wiring test**

`test/longbridge/json_backend_test.exs`:

```elixir
defmodule Longbridge.JSONBackendTest do
  use ExUnit.Case, async: false

  alias Longbridge.{Config, HTTPClient, SharelistContext}
  alias Longbridge.TestSupport.{ErrorJSON, FakeHTTPServer, StubJSON}

  setup do
    Application.delete_env(:longbridge, :json_library)
    on_exit(fn -> Application.delete_env(:longbridge, :json_library) end)
    :ok
  end

  defp use_library(module), do: Application.put_env(:longbridge, :json_library, module)

  defp start_server(handler) do
    server = FakeHTTPServer.start_with_finch(handler)
    on_exit(fn -> FakeHTTPServer.stop_with_finch(server) end)
    server
  end

  defp config(server) do
    %Config{
      token: "test-token",
      app_key: "test-key",
      app_secret: "test-secret",
      http_url: "http://127.0.0.1:#{server.port}"
    }
  end

  test "HTTPClient.request/5 decodes with the configured backend" do
    server = start_server(fn conn -> FakeHTTPServer.ok(conn, %{"code" => 0, "data" => %{}}) end)
    use_library(StubJSON)

    assert HTTPClient.request(:get, "/v1/sharelists", "", config(server)) ==
             {:ok, %{"stub" => true}}
  end

  test "HTTPClient.request/5 keeps the raw-body fallback when the backend rejects the body" do
    server = start_server(fn conn -> FakeHTTPServer.ok(conn, %{"code" => 0, "data" => %{}}) end)
    use_library(ErrorJSON)

    assert {:ok, raw} = HTTPClient.request(:get, "/v1/sharelists", "", config(server))
    assert raw == ~s({"code":0,"data":{}})
  end

  test "request bodies are encoded with the configured backend" do
    parent = self()

    server =
      start_server(fn conn ->
        %{body: body} = FakeHTTPServer.parse_conn(conn)
        send(parent, {:request_body, body})
        FakeHTTPServer.ok(conn, %{"code" => 0, "data" => %{}})
      end)

    use_library(StubJSON)

    assert {:ok, _} = SharelistContext.create(config(server), name: "watchlist")
    assert_receive {:request_body, body}
    assert body == ~s({"stub":true})
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `mix test test/longbridge/json_backend_test.exs`
Expected: FAIL — the assertions see the real payload (`%{"code" => 0, "data" => %{}}` / a real encoded body), because the call sites still bypass the facade.

- [ ] **Step 3: Rewrite the call sites with the AST tool, not text replacement**

Run `elixir_ast_replace` twice over `lib/`, dry-run first:

- pattern `JSON.encode!(term)` → replacement `Longbridge.JSON.encode!(term)`
- pattern `JSON.decode(term)` → replacement `Longbridge.JSON.decode(term)`

Then verify nothing bare remains (0 lines expected):

```bash
rg -n "JSON\.(encode!|decode)" lib/ | grep -v "Longbridge\.JSON\."
```

Also run `rg -n "import Longbridge\.JSON" lib/` and confirm only the six modules
`alert_context`, `dca_context`, `oauth`, `quote_http_context`,
`sharelist_context`, `trade_context` appear — bare calls are invisible to the
first check.

Also confirm no aliasing crept in: `rg -n "alias Longbridge.JSON" lib/ test/` → no matches.

- [ ] **Step 4: Run the test to verify it passes**

Run: `mix test test/longbridge/json_backend_test.exs`
Expected: PASS — 3 tests, 0 failures.

- [ ] **Step 5: Run the full suite and the cheap gates**
Run: `mix test && mix format --check-formatted && mix compile --warnings-as-errors`
Expected: exit 0 (648 tests plus the 13 new ones).

- [ ] **Step 6: Commit**

```bash
git add lib/ test/longbridge/json_backend_test.exs
git commit -m "refactor: route every JSON call through Longbridge.JSON" -m "Replaces the direct stdlib JSON calls in 14 modules with the facade, so config :longbridge, :json_library reaches the HTTP client, OAuth token storage, WS push decoding and every request body builder. Signatures and error shapes are unchanged."
```

---

### Task 3: Prove the backend on Torque

**Files:**
- Modify: `mix.exs:113-118` (deps list, next to `reach` / `bandit`)
- Create: `test/longbridge/json_torque_test.exs`

**Interfaces:**
- Consumes: `Longbridge.JSON.library/0`, `decode/1`, `encode!/1`, `validate!/0` (Task 1); `Torque.decode/1` returns `{:ok, term}` with string keys.
- Produces: `{:torque, "~> 0.5", only: [:dev, :test]}` in `mix.exs` + `mix.lock`.

- [ ] **Step 1: Write the failing test**

`test/longbridge/json_torque_test.exs`:

In the committed test this uses `import Longbridge.JSON` with bare calls to satisfy `Credo.Check.Design.AliasUsage` (see Global Constraints).

```elixir
defmodule Longbridge.JSONTorqueTest do
  use ExUnit.Case, async: false

  setup do
    previous = Application.fetch_env(:longbridge, :json_library)
    Application.put_env(:longbridge, :json_library, Torque)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:longbridge, :json_library, value)
        :error -> Application.delete_env(:longbridge, :json_library)
      end
    end)

    :ok
  end

  test "Torque is accepted at boot" do
    assert Longbridge.JSON.validate!() == :ok
  end

  test "a Longbridge response decodes through Torque" do
    payload = ~s({"code":0,"data":{"id":"abc","price":12.5,"count":3,"active":true,"tags":[],"note":null}})

    assert Longbridge.JSON.decode(payload) ==
             {:ok,
              %{
                "code" => 0,
                "data" => %{
                  "id" => "abc",
                  "price" => 12.5,
                  "count" => 3,
                  "active" => true,
                  "tags" => [],
                  "note" => nil
                }
              }}
  end

  test "request bodies round-trip through Torque" do
    body = Longbridge.JSON.encode!(%{symbol: "700.HK", side: "Buy", quantity: 100})
    assert {:ok, %{"symbol" => "700.HK", "side" => "Buy", "quantity" => 100}} = Longbridge.JSON.decode(body)
  end

  test "invalid JSON returns an error tuple rather than raising" do
    assert {:error, _reason} = Longbridge.JSON.decode("{not json")
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `mix test test/longbridge/json_torque_test.exs`
Expected: FAIL — `Torque` is not a dependency yet, so `validate!/0` raises `module cannot be loaded`.

- [ ] **Step 3: Add the dependency**

In the deps list of `mix.exs`, next to `reach` and `bandit`:

```elixir
{:torque, "~> 0.5", only: [:dev, :test]},
```

Run: `mix deps.get && mix deps.compile torque`
Expected: exit 0. Torque compiles a `:torque_nif` step that fetches a precompiled NIF with `escript`; it needs network access. If this fails, stop and report the exact error.

- [ ] **Step 4: Run the test to verify it passes**

Run: `mix test test/longbridge/json_torque_test.exs`
Expected: PASS — 4 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add mix.exs mix.lock test/longbridge/json_torque_test.exs
git commit -m "test: prove the JSON backend runs on Torque" -m "Torque is dev/test only. The test decodes a Longbridge-shaped response, round-trips a request body and keeps the non-raising error tuple, so the documented config is exercised by CI rather than only by the reader."
```

---

### Task 4: Document the backend

**Files:**
- Modify: `README.md` (new subsection at the end of `## Configuration`, after the `:headers` example, before `## Refreshing the access token`)
- Modify: `AGENTS.md` (module table row after `Longbridge.HTTPClient`, plus an invariant bullet)

**Interfaces:**
- Consumes: the `:longbridge, :json_library` key and default from Task 1; the Torque config proven in Task 3.
- Produces: nothing.

- [ ] **Step 1: Add the README subsection**

```markdown
### JSON backend

Every encoder and decoder in the SDK goes through `Longbridge.JSON`, which
defaults to Elixir's built-in `JSON` module. Point it at any module exporting
`encode!/1` and `decode/1`:

```elixir
# Torque — https://hex.pm/packages/torque
config :longbridge, :json_library, Torque

# or Jason
config :longbridge, :json_library, Jason
```

The setting is checked when the application starts: a module that cannot be
loaded or lacks a callback stops the boot with an `ArgumentError` naming
`config :longbridge, :json_library` and the missing function.
```

- [ ] **Step 2: Add the AGENTS.md row and invariant**

Table row, directly after the `Longbridge.HTTPClient` row:

```markdown
| `Longbridge.JSON` | JSON backend indirection. `library/0` reads `config :longbridge, :json_library` (default `JSON`); `encode!/1` / `decode/1` delegate. `Longbridge.Application` calls `validate!/0` at boot. |
```

Invariant bullet, at the end of `## Architecture invariants`:

```markdown
- **JSON goes through `Longbridge.JSON`.** `lib/` never calls the stdlib `JSON` (or Jason, or Torque) directly — that would pin the backend for the user. Add new call sites as `Longbridge.JSON.encode!` / `Longbridge.JSON.decode` and keep the contract to those two functions: the SDK treats a decode failure as a value (`HTTPClient` falls back to the raw body, OAuth returns `:invalid_json`), so a raising `decode!/1` is deliberately not required.
```

- [ ] **Step 3: Run the full gate**

Run: `mix ci`
Expected: exit 0, including `spec_lint` (no new warnings), `ex_dna`, and `reach.check --arch --dead-code --smells` (the new module is dead-code-free because `Longbridge.Application` calls `validate!/0` and the call sites use `encode!`/`decode`).

- [ ] **Step 4: Commit**

```bash
git add README.md AGENTS.md
git commit -m "docs: document the configurable JSON backend" -m "README shows the config key with Torque and Jason examples; AGENTS.md lists the module and the no-direct-JSON invariant so future call sites stay on the facade."
```

---

## Self-Review

- Spec coverage: facade + contract (Task 1), boot validation (Task 1), all 35 call sites (Task 2), Torque proof (Task 3), README/AGENTS (Task 4). The spec's "no CHANGELOG entry" deviation is recorded in Global Constraints.
- Types: `library/0 :: module()`, `encode!/1 :: binary()`, `decode/1 :: {:ok, term()} | {:error, term()}` are used consistently in every task; `validate!/0 :: :ok`.
- Review Focus mapping: encoder-only module → Task 1 `ErrorJSON` case; non-atom config → Task 1 `library/0` case; backend error propagation → Task 1 unit case + Task 2 `HTTPClient` raw-body fallback; explicit `nil` → Task 1 case; string-keyed unwrapping → existing context suite (Task 2 Step 5 runs it).
- Proportion: no task transcribes the implementation; Task 1 pins the message formats because tests assert them.
