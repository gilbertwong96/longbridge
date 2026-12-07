defmodule Longbridge.JSON do
  @moduledoc """
  JSON backend used by every encoder and decoder in the SDK.

  The backend is a module set in your application config:

      config :longbridge, :json_library, Torque

  It must export:

    * `encode!/1` — term to a JSON binary, raising on failure. It must return
      a binary: the request body is hashed for the request signature.
    * `decode/1` — JSON binary to `{:ok, term()}` or `{:error, reason}`. It
      must decode JSON objects into string-keyed maps: the SDK matches the
      `"code"`/`"data"` envelope and the stored token file by string key.

  Elixir's built-in `JSON` is the default, so this package needs no JSON
  dependency. `Jason` and `Torque` satisfy the same contract and both decode
  objects into string-keyed maps.

  The module is read on every call, so a test can swap it with
  `Application.put_env/3`. `Longbridge.Application` runs `validate!/0` at boot,
  so a bad setting stops the application with an `ArgumentError` naming the
  config key instead of failing on the first request.
  """

  @default_library JSON
  @callbacks [encode!: 1, decode: 1]
  @config_error "config :longbridge, :json_library must be a module exporting encode!/1 and decode/1"

  @spec library() :: module()
  def library do
    case Application.get_env(:longbridge, :json_library) do
      nil -> @default_library
      __MODULE__ -> raise ArgumentError, error_message(__MODULE__, "cannot be its own backend")
      module when is_atom(module) -> module
      other -> raise ArgumentError, "#{@config_error}, got #{inspect(other)}"
    end
  end

  @spec encode!(term()) :: binary()
  def encode!(term), do: library().encode!(term)

  @spec decode(binary()) :: {:ok, term()} | {:error, term()}
  def decode(json) when is_binary(json), do: library().decode(json)

  @doc false
  @spec validate!() :: :ok
  def validate! do
    module = library()

    if Code.ensure_loaded?(module) do
      case missing_callbacks(module) do
        [] ->
          :ok

        missing ->
          raise ArgumentError, error_message(module, "missing #{Enum.join(missing, ", ")}")
      end
    else
      raise ArgumentError, error_message(module, "module cannot be loaded")
    end
  end

  defp missing_callbacks(module) do
    for {fun, arity} <- @callbacks, not function_exported?(module, fun, arity) do
      "#{fun}/#{arity}"
    end
  end

  defp error_message(module, reason), do: "#{@config_error}, got #{inspect(module)}: #{reason}"
end
