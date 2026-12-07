# Replaceable JSON backend

Date: 2026-12-07
Status: proposed

## Intent

Let an application swap the JSON library the SDK encodes and decodes with, the
way Phoenix exposes `config :phoenix, :json_library, ...`. The concrete ask:
use Torque (sonic-rs NIF) to decode Longbridge JSON.

Today 14 modules in `lib/` call Elixir 1.20's built-in `JSON` directly — 28
`JSON.encode!`, 7 `JSON.decode`. The usage is narrow: bytes ↔ terms, no struct
encoding, and bodies must stay binaries because `HTTPClient` hashes them for
the request signature.

## Goals

- `config :longbridge, :json_library, Module`, defaulting to the stdlib `JSON`,
  so existing users see no change and the package gains no runtime dependency.
- A misconfigured backend fails at boot with a message naming the config key
  and the missing callbacks, not with an `UndefinedFunctionError` per request.
- Torque and Jason work with that one setting, proven by tests.
- Documented in README, AGENTS.md and CHANGELOG (0.4.0).

## Non-goals

- Separate encode and decode backends.
- A per-call backend argument.
- `encode_to_iodata!` in the contract — request bodies are signed byte-for-byte,
  so the SDK keeps binaries. Adding it would be a callback nothing calls.
- Decoding into structs or atom keys.
- Shipping Torque as a runtime dependency of the package.

## Constraints

- The contract is `encode!/1` + `decode/1` (non-raising). Call sites treat a
  decode failure as a value: `HTTPClient` falls back to the raw response body,
  OAuth returns `:invalid_json`. `decode!/1` (Phoenix's contract) would need
  try/rescue and would change those error shapes.
- `elixir: "~> 1.20"` in mix.exs, so the stdlib `JSON` is the natural default.
- `Application.get_env/3` is read per call, as Phoenix does: cheap next to
  network I/O, and it keeps tests free to override the backend.

## Approaches

1. **Facade `Longbridge.JSON`** — chosen. One module owns the contract, the
   default and the boot-time check; call sites read `Longbridge.JSON.encode!`.
2. Phoenix-verbatim `Longbridge.json_library/0` returning the module — less
   code, but the contract has no home in the docs and 35 call sites become
   `Longbridge.json_library().encode!(...)`.
3. Resolve once into `:persistent_term` at boot — fastest, but swapping the
   backend at runtime or in a test needs a restart and a bad config only
   surfaces at boot anyway.

## Design

- New `lib/longbridge/json.ex`:

  ```elixir
  def library, do: Application.get_env(:longbridge, :json_library, JSON)
  def encode!(term), do: library().encode!(term)
  def decode(json) when is_binary(json), do: library().decode(json)
  ```

  plus `validate!/0` (`@doc false`) that asserts the module is loadable and
  exports `encode!/1` and `decode/1`.
- `Longbridge.Application.start/2` runs `Longbridge.JSON.validate!/0` before
  starting its children, so a bad `:json_library` stops the app with a clear
  `ArgumentError`.
- The 14 calling modules switch `JSON.` to `Longbridge.JSON.`, without an alias,
  so the stdlib `JSON` is never shadowed. `test/support/fake_http_server.ex`
  and the tests keep using stdlib `JSON` — they stand in for the server.
- Tests: a recording fake backend in `test/support` proves delegation, the
  `HTTPClient` fallback path and OAuth decoding honour the config; a Torque
  test decodes a real payload. Both files are `async: false` and restore the
  app env in `on_exit`.
- `{:torque, "~> 0.5", only: [:dev, :test]}`. Torque fetches a precompiled NIF
  with an escript at compile time — one network step in CI. If that proves
  flaky, drop the dependency, keep the fake-backend tests, and leave Torque as
  a documented example.
- Docs: a "JSON backend" subsection under README's Configuration, a row plus an
  invariant in AGENTS.md. No CHANGELOG section here: this repo writes version
  sections in the `chore: prepare vX.Y.Z release` commit (0.3.0 landed that
  way); 0.4.0 is the next release.

## Left to the builder

- README wording.
- Whether `validate!/0` stays `@doc false`.
