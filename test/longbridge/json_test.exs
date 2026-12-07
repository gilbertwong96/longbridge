defmodule Longbridge.JSONTest do
  use ExUnit.Case, async: false

  import Longbridge.JSON

  alias Longbridge.TestSupport.{ErrorJSON, StubJSON}

  setup do
    Application.delete_env(:longbridge, :json_library)
    on_exit(fn -> Application.delete_env(:longbridge, :json_library) end)
    :ok
  end

  defp use_library(module), do: Application.put_env(:longbridge, :json_library, module)

  test "library/0 defaults to the built-in JSON module" do
    assert library() == JSON
  end

  test "library/0 treats an explicit nil as the default" do
    use_library(nil)
    assert library() == JSON
  end

  test "library/0 rejects a non-atom setting" do
    use_library("Torque")

    assert_raise ArgumentError, ~r/:longbridge, :json_library/, fn ->
      library()
    end
  end

  test "library/0 rejects Longbridge.JSON as its own backend" do
    use_library(Longbridge.JSON)

    assert_raise ArgumentError, ~r/cannot be its own backend/, fn ->
      Longbridge.JSON.library()
    end
  end

  test "encode!/1 delegates to the configured backend" do
    use_library(StubJSON)
    assert encode!(%{name: "x"}) == ~s({"stub":true})
  end

  test "decode/1 delegates to the configured backend" do
    use_library(StubJSON)
    assert decode(~s({"code":0})) == {:ok, %{"stub" => true}}
  end

  test "decode/1 forwards a backend error unchanged" do
    use_library(ErrorJSON)
    assert decode("{}") == {:error, :stub_failure}
  end

  test "validate!/0 accepts a backend with both callbacks" do
    use_library(StubJSON)
    assert validate!() == :ok
  end

  test "validate!/0 names the missing callback" do
    use_library(ErrorJSON)

    assert_raise ArgumentError, ~r/missing encode!\/1/, fn ->
      validate!()
    end
  end

  test "validate!/0 lists every missing callback" do
    use_library(Enum)

    assert_raise ArgumentError, ~r/missing encode!\/1, decode\/1/, fn ->
      validate!()
    end
  end

  test "validate!/0 rejects Longbridge.JSON as its own backend" do
    use_library(Longbridge.JSON)

    assert_raise ArgumentError, ~r/cannot be its own backend/, fn ->
      Longbridge.JSON.validate!()
    end
  end

  test "validate!/0 rejects a module that cannot be loaded" do
    use_library(Does.Not.Exist)

    assert_raise ArgumentError, ~r/module cannot be loaded/, fn ->
      validate!()
    end
  end
end
