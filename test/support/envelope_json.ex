defmodule Longbridge.TestSupport.EnvelopeJSON do
  @moduledoc false

  @spec encode!(term()) :: binary()
  def encode!(_term), do: ~s({"stub":true})

  @spec decode(binary()) :: {:ok, term()}
  def decode(_json), do: {:ok, %{"code" => 0, "data" => %{"stub" => true}}}
end
