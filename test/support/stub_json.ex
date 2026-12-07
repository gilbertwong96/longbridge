defmodule Longbridge.TestSupport.StubJSON do
  @moduledoc false

  @spec encode!(term()) :: binary()
  def encode!(_term), do: ~s({"stub":true})

  @spec decode(binary()) :: {:ok, term()} | {:error, term()}
  def decode(_json), do: {:ok, %{"stub" => true}}
end
