defmodule Longbridge.JSONBackendTest do
  use ExUnit.Case, async: false

  alias Longbridge.{Config, HTTPClient, SharelistContext}
  alias Longbridge.TestSupport.{ClientIdJSON, EnvelopeJSON, ErrorJSON, FakeHTTPServer, StubJSON}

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

    use_library(EnvelopeJSON)

    assert {:ok, _} = SharelistContext.create(config(server), name: "watchlist")
    assert_receive {:request_body, body}
    assert body == ~s({"stub":true})
  end

  test "OAuth.register_client/1 decodes with the configured backend" do
    server =
      start_server(fn conn -> FakeHTTPServer.ok(conn, %{"client_id" => "server-value"}) end)

    use_library(ClientIdJSON)

    assert {:ok, "from-stub"} =
             Longbridge.OAuth.register_client(
               http_url: "http://127.0.0.1:#{server.port}",
               finch: FakeHTTPServer.current_finch()
             )
  end
end
