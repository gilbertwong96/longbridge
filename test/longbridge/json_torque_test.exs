defmodule Longbridge.JSONTorqueTest do
  use ExUnit.Case, async: false

  import Longbridge.JSON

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
    assert validate!() == :ok
  end

  test "a Longbridge response decodes through Torque" do
    payload =
      ~s({"code":0,"data":{"id":"abc","price":12.5,"count":3,"active":true,"tags":[],"note":null}})

    assert decode(payload) ==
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
    body = encode!(%{symbol: "700.HK", side: "Buy", quantity: 100})
    assert {:ok, %{"symbol" => "700.HK", "side" => "Buy", "quantity" => 100}} = decode(body)
  end

  test "invalid JSON returns an error tuple rather than raising" do
    assert {:error, _reason} = decode("{not json")
  end
end
