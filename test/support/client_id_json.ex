defmodule Longbridge.TestSupport.ClientIdJSON do
  @moduledoc false

  @spec encode!(term()) :: binary()
  def encode!(_term), do: ~s({"stub":true})

  @spec decode(binary()) :: {:ok, %{String.t() => String.t()}}
  def decode(_json), do: {:ok, %{"client_id" => "from-stub"}}
end
