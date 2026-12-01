defmodule TeslaMateWeb.ApiRateLimitIntegrationTest do
  use TeslaMateWeb.ConnCase, async: false

  import Mock

  alias TeslaMate.Locations.Geocoder

  # 验证 :api pipeline 的 RateLimit 在路由层真实生效。
  # 通过 :rate_limits 配置把 :api 的限额压到 2，避免真实跑满 120 次。
  setup do
    start_supervised!(TeslaMateWeb.Plugs.RateLimit.Store)

    prev_limits = Application.get_env(:teslamate, :rate_limits)
    prev_xff = Application.get_env(:teslamate, :trust_forwarded_for)

    Application.put_env(:teslamate, :rate_limits, api: [max: 2, window_ms: 60_000])
    Application.put_env(:teslamate, :trust_forwarded_for, false)

    on_exit(fn ->
      if prev_limits == nil do
        Application.delete_env(:teslamate, :rate_limits)
      else
        Application.put_env(:teslamate, :rate_limits, prev_limits)
      end

      if prev_xff == nil do
        Application.delete_env(:teslamate, :trust_forwarded_for)
      else
        Application.put_env(:teslamate, :trust_forwarded_for, prev_xff)
      end
    end)

    :ok
  end

  test "超过窗口限额后 /api 返回 429", %{conn: _conn} do
    # 用独立 remote_ip，避免其他用例对 127.0.0.1 的 :api 桶计数干扰断言
    ip = {10, 99, 0, 1}

    with_mock Geocoder, reverse_lookup: fn _, _, _ -> {:ok, %{address: "Test Address"}} end do
      params = %{"lat" => "39.9042", "lon" => "116.4074"}

      conn1 =
        build_conn()
        |> Map.put(:remote_ip, ip)
        |> get("/api/location/geocoder/reverse", params)
      assert json_response(conn1, 200) == %{"address" => "Test Address"}

      conn2 =
        build_conn()
        |> Map.put(:remote_ip, ip)
        |> get("/api/location/geocoder/reverse", params)
      assert json_response(conn2, 200) == %{"address" => "Test Address"}

      conn3 =
        build_conn()
        |> Map.put(:remote_ip, ip)
        |> get("/api/location/geocoder/reverse", params)
      assert conn3.status == 429
    end
  end
end
