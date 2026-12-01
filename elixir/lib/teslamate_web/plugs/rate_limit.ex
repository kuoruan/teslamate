defmodule TeslaMateWeb.Plugs.RateLimit do
  @moduledoc """
  基于 ETS 固定窗口的请求限流。

  按客户端 IP（可配置为信任 X-Forwarded-For）限制时间窗口内的请求数，
  超限返回 429。计数通过 `:ets.update_counter/4` 原子递增，并发请求不会
  越过上限；窗口条目由 `#{__MODULE__}.Store` 周期性清理，避免内存无限增长。

  限流表 `:teslamate_rate_limit` 由 Store 在应用启动时创建。
  表不可用视为部署异常，请求按失败关闭（fail-closed）处理，返回 503。

  ## 用法

      plug TeslaMateWeb.Plugs.RateLimit, name: :api, max: 120, window_ms: 60_000

  `name` 同时用于隔离计数桶，并允许通过配置覆盖同名限流参数：

      config :teslamate, :rate_limits, api: [max: 200, window_ms: 60_000]

  ## 反向代理

  默认不信任 `X-Forwarded-For`，限流键为 TCP 对端 IP。在反向代理后部署时，
  所有客户端会共享代理 IP 的桶，可显式开启信任（前提是入口代理会覆盖该头，
  否则客户端可伪造该头绕过限流）：

      config :teslamate, :trust_forwarded_for, true

  固定窗口的取舍：窗口边界附近最多可能放过约 2×max 的突发请求；
  如需任意时间窗内都严格不超过上限，需改为滑动窗口实现。
  """

  import Plug.Conn

  @table :teslamate_rate_limit

  def init(opts) do
    %{
      name: Keyword.get(opts, :name, :default),
      max: Keyword.get(opts, :max, 60),
      window_ms: Keyword.get(opts, :window_ms, 60_000)
    }
  end

  def call(conn, %{name: name, max: max, window_ms: window_ms}) do
    # 配置覆盖在 call 中读取：router pipeline 的 init 在编译期执行，读不到运行时配置
    configured = Keyword.get(Application.get_env(:teslamate, :rate_limits, []), name, [])

    max = Keyword.get(configured, :max, max)
    window_ms = Keyword.get(configured, :window_ms, window_ms)

    try do
      now = System.monotonic_time(:millisecond)
      window = div(now, window_ms)
      key = {name, client_ip(conn), window}

      # 条目在窗口结束后再保留一个窗口期，供清理进程回收
      count = :ets.update_counter(@table, key, {2, 1}, {key, 0, (window + 2) * window_ms})

      if count > max do
        conn
        |> put_resp_content_type("text/plain")
        |> send_resp(:too_many_requests, "Too Many Requests")
        |> halt()
      else
        conn
      end
    rescue
      e in ArgumentError ->
        # Store 进程退出会带走命名表（计数与取表之间的竞态）；
        # 仅在表确实不存在时降级为 503，其余 ArgumentError 照常抛出
        if :ets.whereis(@table) == :undefined do
          conn
          |> put_resp_content_type("text/plain")
          |> send_resp(:service_unavailable, "Rate limiter unavailable")
          |> halt()
        else
          reraise e, __STACKTRACE__
        end
    end
  end

  # --- 客户端 IP ---

  defp client_ip(conn), do: forwarded_ip(conn) || conn.remote_ip

  defp forwarded_ip(conn) do
    if Application.get_env(:teslamate, :trust_forwarded_for, false) do
      case get_req_header(conn, "x-forwarded-for") do
        [value | _] -> value |> String.split(",") |> List.first() |> String.trim() |> parse_ip()
        _ -> nil
      end
    end
  end

  defp parse_ip(value) do
    case :inet.parse_strict_address(String.to_charlist(value)) do
      {:ok, ip} -> ip
      _ -> nil
    end
  end

  # 表的所有者进程：创建命名表并周期清理过期窗口条目。
  # 独立成模块，避免与 Plug 回调 init/1 撞车。
  defmodule Store do
    use GenServer

    @table :teslamate_rate_limit
    @cleanup_interval_ms 60_000

    def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

    @impl true
    def init(_opts) do
      init_table()
      schedule_cleanup()
      {:ok, %{}}
    end

    @impl true
    def handle_info(:cleanup, state) do
      cleanup()
      schedule_cleanup()
      {:noreply, state}
    end

    defp schedule_cleanup, do: Process.send_after(self(), :cleanup, @cleanup_interval_ms)

    @doc false
    def init_table do
      if :ets.whereis(@table) == :undefined do
        :ets.new(@table, [
          :set,
          :public,
          :named_table,
          read_concurrency: true,
          write_concurrency: true
        ])
      end

      :ok
    end

    @doc false
    def cleanup do
      now = System.monotonic_time(:millisecond)

      :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:<, :"$1", now}], [true]}])

      :ok
    end
  end
end
