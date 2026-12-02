defmodule TeslaMate.Maps.TileUrlTest do
  # Mock 以 meck 全局模式替换 Tesla.Adapter.Finch，不能与并发用例共享；
  # MAP_TILE_SOURCE 环境变量在用例内改写，用 on_exit 还原。
  use ExUnit.Case, async: false

  alias TeslaMate.Maps.Tile

  import Mock

  @tile_body <<137, 80, 78, 71>>

  setup do
    previous = System.get_env("MAP_TILE_SOURCE")
    System.delete_env("MAP_TILE_SOURCE")

    on_exit(fn ->
      case previous do
        nil -> System.delete_env("MAP_TILE_SOURCE")
        _ -> System.put_env("MAP_TILE_SOURCE", previous)
      end
    end)

    :ok
  end

  test "each source maps to the Basemaps single catalog" do
    urls =
      for source <- ["osm", "amap", "amap_satellite", "google", "google_satellite"] do
        with_mock Tesla.Adapter.Finch,
          call: fn %Tesla.Env{url: url}, _opts ->
            send(self(), {:tile_url, url})
            {:ok, %Tesla.Env{status: 200, body: @tile_body, headers: []}}
          end do
          Tile.get_image(10, 512, 384, [], %{"source" => source})
          assert_received {:tile_url, url}
          {source, url}
        end
      end
      |> Map.new()

    assert urls["osm"] == "https://tile.openstreetmap.org/10/512/384.png"
    assert urls["amap"] =~ ~r{^https://webrd0[1234]\.is\.autonavi\.com/appmaptile\?.*x=512&y=384&z=10}
    assert urls["amap_satellite"] =~ ~r{^https://webst0[1234]\.is\.autonavi\.com/appmaptile\?.*x=512&y=384&z=10}
    assert urls["google"] =~ ~r{^https://mt[0123]\.google\.com/vt/lyrs=m&x=512&y=384&z=10}
    assert urls["google_satellite"] =~ ~r{^https://mt[0123]\.google\.com/vt/lyrs=s&x=512&y=384&z=10}

    for {_source, url} <- urls do
      refute url =~ "{s}"
      refute url =~ "{x}"
      refute url =~ "{y}"
      refute url =~ "{z}"
    end
  end

  test "retired and unknown sources fall back to osm" do
    for {source, expected_host} <- [
          {"OpenStreetMap", "tile.openstreetmap.org"},
          {"Amap", "tile.openstreetmap.org"},
          {"Google", "tile.openstreetmap.org"},
          {"Baidu", "tile.openstreetmap.org"},
          {"Tencent", "tile.openstreetmap.org"},
          {"nope", "tile.openstreetmap.org"},
          {"", "tile.openstreetmap.org"}
        ] do
      with_mock Tesla.Adapter.Finch,
        call: fn %Tesla.Env{url: url}, _opts ->
          send(self(), {:tile_url, url})
          {:ok, %Tesla.Env{status: 200, body: @tile_body, headers: []}}
        end do
        Tile.get_image(10, 512, 384, [], %{"source" => source})
        assert_received {:tile_url, url}
        assert url =~ expected_host, "#{source} -> #{url}"
      end
    end
  end

  test "query source wins over MAP_TILE_SOURCE env" do
    System.put_env("MAP_TILE_SOURCE", "amap")

    with_mock Tesla.Adapter.Finch,
      call: fn %Tesla.Env{url: url}, _opts ->
        send(self(), {:tile_url, url})
        {:ok, %Tesla.Env{status: 200, body: @tile_body, headers: []}}
      end do
      Tile.get_image(10, 512, 384, [], %{"source" => "google"})
      assert_received {:tile_url, url}
      assert url =~ "google.com"

      Tile.get_image(10, 512, 384, [], %{})
      assert_received {:tile_url, env_url}
      assert env_url =~ "autonavi"
    end
  end

  test "unknown env value falls back to osm" do
    System.put_env("MAP_TILE_SOURCE", "Baidu")

    with_mock Tesla.Adapter.Finch,
      call: fn %Tesla.Env{url: url}, _opts ->
        send(self(), {:tile_url, url})
        {:ok, %Tesla.Env{status: 200, body: @tile_body, headers: []}}
      end do
      Tile.get_image(10, 512, 384, [], %{})
      assert_received {:tile_url, url}
      assert url == "https://tile.openstreetmap.org/10/512/384.png"
    end
  end

  test "empty env falls back to osm" do
    with_mock Tesla.Adapter.Finch,
      call: fn %Tesla.Env{url: url}, _opts ->
        send(self(), {:tile_url, url})
        {:ok, %Tesla.Env{status: 200, body: @tile_body, headers: []}}
      end do
      Tile.get_image(10, 512, 384, [], %{})
      assert_received {:tile_url, url}
      assert url == "https://tile.openstreetmap.org/10/512/384.png"
    end
  end
end
