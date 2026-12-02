defmodule TeslaMate.Maps.Tile do
  @moduledoc """
  Proxies tile requests (`/tile/:zoom/:x/:y?source=`) against the catalog
  in `TeslaMate.Maps.Basemaps`.

  https://github.com/htoooth/Leaflet.ChineseTmsProviders
  """

  require Logger

  alias TeslaMate.Maps.Basemaps

  defp client do
    Tesla.client(
      [
        {Tesla.Middleware.FollowRedirects, max_redirects: 3},
        {Tesla.Middleware.Logger, debug: true, level: &log_level/1}
      ],
      {Tesla.Adapter.Finch, name: TeslaMate.HTTP, receive_timeout: 30_000}
    )
  end

  @default_headers [
    {"user-agent",
     "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"},
    {"accept", "image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8"},
    {"accept-language", "zh-CN,zh-TW;q=0.9,zh;q=0.8,en-US;q=0.7,en;q=0.6"},
    {"accept-encoding", "gzip, deflate, br"}
  ]

  # 额外允许透传的缓存相关头部
  @cache_headers [
    "if-modified-since",
    "if-none-match",
    "cache-control",
    "pragma",
    "expires",
    "etag",
    "last-modified"
  ]

  @default_tile_source "osm"

  @doc """
  按整数 zoom/x/y 取瓦片，透传上游完整响应。

  底图取自 `opts["source"]`，缺省读 `MAP_TILE_SOURCE`，非法回退 `osm`。
  客户端请求头只透传白名单内的。返回 `{:ok, status, body, headers}`、
  `{:error, reason}` 或 `{:error, :invalid_coordinates}`。
  """
  def get_image(zoom, x, y, client_headers \\ [], opts \\ %{})

  def get_image(zoom, x, y, client_headers, opts)
      when is_integer(zoom) and is_integer(x) and is_integer(y) do
    headers = prepare_headers(client_headers)
    url = get_tile_url(zoom, x, y, opts)

    Logger.debug(
      "Getting tile image for zoom=#{zoom}, x=#{x}, y=#{y}, with opts=#{inspect(opts)}"
    )

    Logger.debug("Tile URL: #{url}")

    case Tesla.get(client(), url, headers: headers) do
      {:ok, %Tesla.Env{status: status, body: body, headers: response_headers}} ->
        {:ok, status, body, response_headers}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def get_image(_, _, _, _, _), do: {:error, :invalid_coordinates}

  defp prepare_headers(client_headers) do
    if Enum.empty?(client_headers) do
      @default_headers
    else
      allowed_header_names = create_allowed_headers_set()

      filtered_client_headers =
        client_headers
        |> Enum.filter(fn {name, _} ->
          String.downcase(name) in allowed_header_names
        end)

      merge_with_defaults(filtered_client_headers)
    end
  end

  # 创建允许的头部名称集合（默认头部 + 缓存头部）
  defp create_allowed_headers_set do
    default_names = Enum.map(@default_headers, fn {name, _} -> name end)
    MapSet.new(default_names ++ @cache_headers)
  end

  # 合并客户端头部和默认头部
  defp merge_with_defaults(client_headers) do
    if Enum.empty?(client_headers) do
      @default_headers
    else
      client_header_names =
        client_headers
        |> Enum.map(fn {name, _} -> String.downcase(name) end)
        |> MapSet.new()

      missing_defaults =
        @default_headers
        |> Enum.reject(fn {name, _} -> name in client_header_names end)

      # 客户端头部优先，补充缺失的默认头部
      client_headers ++ missing_defaults
    end
  end

  defp get_tile_url(zoom, x, y, opts) do
    %{url: template, options: options} = get_basemap(opts)

    # GCJ-02 and WGS-84 share tile numbering: zoom/x/y pass through, the
    # projection gap only affects plotted coordinates (handled by the web client).
    replacements = %{z: zoom, x: x, y: y, s: get_subdomain(options)}

    Enum.reduce(replacements, template, fn {pattern, value}, acc ->
      String.replace(acc, "{#{pattern}}", to_string(value))
    end)
  end

  defp get_subdomain(%{subdomains: subdomains}), do: Enum.random(subdomains)
  defp get_subdomain(_options), do: ""

  defp get_basemap(opts) do
    source =
      case Map.get(opts, "source") do
        source when is_binary(source) and source != "" -> source
        _ -> System.get_env("MAP_TILE_SOURCE", @default_tile_source)
      end

    case Basemaps.fetch(source) do
      {:ok, basemap} -> basemap
      :error -> {:ok, default} = Basemaps.fetch(@default_tile_source)
      default
    end
  end

  defp log_level({:ok, %Tesla.Env{} = env}) when env.status >= 400, do: :warning
  defp log_level({:ok, %Tesla.Env{}}), do: :info
  defp log_level({:error, _reason}), do: :error
end
