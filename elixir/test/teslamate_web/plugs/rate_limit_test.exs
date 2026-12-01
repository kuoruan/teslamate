defmodule TeslaMateWeb.Plugs.RateLimitTest do
  # 启动具名 Store 并操作全局 Application env，不能与其他测试并发
  use ExUnit.Case, async: false

  import Plug.Conn

  alias TeslaMateWeb.Plugs.RateLimit

  @table :teslamate_rate_limit

  setup context do
    # 限流表由 Store 进程拥有；fail-closed 用例用 @tag no_store 跳过
    unless context[:no_store] do
      start_supervised!(RateLimit.Store)
    end

    restore_env(:trust_forwarded_for, false)

    :ok
  end

  defp restore_env(key, value) do
    previous = Application.get_env(:teslamate, key)
    Application.put_env(:teslamate, key, value)

    on_exit(fn ->
      if previous == nil do
        Application.delete_env(:teslamate, key)
      else
        Application.put_env(:teslamate, key, previous)
      end
    end)
  end

  defp call(opts, remote_ip, headers \\ []) do
    conn = Plug.Test.conn(:get, "/")
    conn = %{conn | remote_ip: remote_ip}

    conn = Enum.reduce(headers, conn, fn {k, v}, c -> put_req_header(c, k, v) end)

    RateLimit.call(conn, RateLimit.init(opts))
  end

  defp capture(conn) do
    case conn do
      %{halted: true} = halted -> {:halted, halted}
      conn -> {:ok, conn}
    end
  end

  test "Store 启动后创建限流表" do
    assert :ets.whereis(@table) != :undefined
  end

  test "放行窗口内前 max 个请求，其后返回 429" do
    opts = [name: :test_basic, max: 3, window_ms: 3_600_000]

    for _ <- 1..3, do: assert({:ok, %Plug.Conn{}} = capture(call(opts, {1, 2, 3, 4})))
    assert {:halted, conn} = capture(call(opts, {1, 2, 3, 4}))
    assert conn.status == 429
  end

  test "并发请求恰好放行 max 个" do
    opts = [name: :test_concurrent, max: 20, window_ms: 3_600_000]
    ip = {10, 0, 0, 1}

    results =
      1..50
      |> Enum.map(fn _ -> Task.async(fn -> capture(call(opts, ip)) end) end)
      |> Task.await_many(10_000)

    passed = Enum.count(results, &match?({:ok, _}, &1))
    halted = Enum.count(results, &match?({:halted, _}, &1))

    assert passed == 20
    assert halted == 30
  end

  test "旧窗口的计数不影响当前窗口" do
    opts = [name: :test_window, max: 1, window_ms: 60_000]
    ip = {10, 1, 0, 1}

    # window -1 早已过期（单调时钟非负，当前窗口不可能为 -1）：塞满也不应影响当前窗口
    :ets.insert(@table, {{:test_window, ip, -1}, 999_999, 1})

    assert {:ok, _} = capture(call(opts, ip))
    assert {:halted, _} = capture(call(opts, ip))
  end

  test "不同 IP 的计数桶相互隔离" do
    opts = [name: :test_ips, max: 1, window_ms: 60_000]

    assert {:ok, _} = capture(call(opts, {10, 2, 0, 1}))
    assert {:halted, _} = capture(call(opts, {10, 2, 0, 1}))
    assert {:ok, _} = capture(call(opts, {10, 2, 0, 2}))
  end

  test "不同 name 的计数桶相互隔离" do
    a = [name: :test_name_a, max: 1, window_ms: 60_000]
    b = [name: :test_name_b, max: 1, window_ms: 60_000]

    assert {:ok, _} = capture(call(a, {10, 3, 0, 1}))
    assert {:ok, _} = capture(call(b, {10, 3, 0, 1}))
    assert {:halted, _} = capture(call(a, {10, 3, 0, 1}))
  end

  test "默认不信任 X-Forwarded-For，不同伪造头共享同一桶" do
    opts = [name: :test_no_xff, max: 1, window_ms: 60_000]

    assert {:ok, _} = capture(call(opts, {10, 4, 0, 1}, [{"x-forwarded-for", "8.8.8.8"}]))
    assert {:halted, _} = capture(call(opts, {10, 4, 0, 1}, [{"x-forwarded-for", "9.9.9.9"}]))
  end

  test "trust_forwarded_for 开启后按 XFF 首 IP 计数" do
    Application.put_env(:teslamate, :trust_forwarded_for, true)
    opts = [name: :test_xff, max: 1, window_ms: 60_000]

    assert {:ok, _} =
             capture(call(opts, {10, 5, 0, 1}, [{"x-forwarded-for", "8.8.8.8, 10.5.0.1"}]))

    assert {:halted, _} = capture(call(opts, {10, 5, 0, 1}, [{"x-forwarded-for", "8.8.8.8"}]))
    assert {:ok, _} = capture(call(opts, {10, 5, 0, 1}, [{"x-forwarded-for", "9.9.9.9"}]))
    # 无 XFF 头时回退 remote_ip
    assert {:ok, _} = capture(call(opts, {10, 5, 0, 2}))
  end

  test "非法 XFF 值回退 remote_ip" do
    Application.put_env(:teslamate, :trust_forwarded_for, true)
    opts = [name: :test_bad_xff, max: 1, window_ms: 60_000]

    # 两个不同 remote_ip 各占一桶：证明非法头确实回退到 remote_ip，而非共享某个垃圾键
    assert {:ok, _} = capture(call(opts, {10, 6, 0, 1}, [{"x-forwarded-for", "not-an-ip"}]))
    assert {:ok, _} = capture(call(opts, {10, 6, 0, 2}, [{"x-forwarded-for", "not-an-ip"}]))
    assert {:halted, _} = capture(call(opts, {10, 6, 0, 1}, [{"x-forwarded-for", "not-an-ip"}]))
  end

  @tag no_store: true
  test "ETS 表不存在时返回 503（fail-closed），恢复后放行" do
    opts = [name: :test_no_table, max: 10, window_ms: 60_000]

    assert {:halted, conn} = capture(call(opts, {10, 7, 0, 1}))
    assert conn.status == 503

    start_supervised!(RateLimit.Store)

    assert {:ok, _} = capture(call(opts, {10, 7, 0, 1}))
  end

  test "cleanup 删除过期窗口条目，保留活跃条目" do
    now = System.monotonic_time(:millisecond)

    :ets.insert(@table, {{:test_cleanup, {10, 8, 0, 1}, 0}, 5, now - 60_000})
    :ets.insert(@table, {{:test_cleanup, {10, 8, 0, 2}, 1}, 5, now + 600_000})

    RateLimit.Store.cleanup()

    refute :ets.member(@table, {:test_cleanup, {10, 8, 0, 1}, 0})
    assert :ets.member(@table, {:test_cleanup, {10, 8, 0, 2}, 1})
  end

  test ":rate_limits 配置可覆盖同名限流参数（call 期生效）" do
    restore_env(:rate_limits, test_cfg: [max: 1])
    opts = [name: :test_cfg, max: 99, window_ms: 60_000]
    ip = {10, 9, 0, 1}

    assert {:ok, _} = capture(call(opts, ip))
    # plug 参数 max: 99 被配置 max: 1 覆盖
    assert {:halted, _} = capture(call(opts, ip))
  end
end