defmodule Longbridge.TestSupport.ErrorJSON do
  @moduledoc false

  @spec decode(binary()) :: {:error, term()}
  def decode(_json), do: {:error, :stub_failure}
end
