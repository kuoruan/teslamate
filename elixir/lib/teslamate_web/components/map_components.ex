defmodule TeslaMateWeb.MapComponents do
  @moduledoc """
  Defines the base maps of the web interface once, for all its consumers: the
  map hooks, which read the list from `data-tile-layer`, the base map selector,
  and the preconnect hints.

  `:map_tile_source` (`WEB_MAP_TILE_SOURCE`) picks the default entry; each
  browser may choose another one on the car overview page. `coord` tells the
  hooks which coordinate system the tiles use, so they pick the matching
  projection; stored coordinates stay WGS-84.
  """

  use Phoenix.Component
  use Gettext, backend: TeslaMateWeb.Gettext

  # Add a base map by adding an entry here; `coord` selects the projection.
  @layers [
    %{
      key: "osm",
      label: "OpenStreetMap",
      coord: "wgs",
      url: "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
      options: %{
        maxZoom: 19,
        attribution:
          ~s(&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors),
        referrerPolicy: "strict-origin-when-cross-origin"
      }
    },
    %{
      key: "amap",
      label: "高德地图",
      coord: "gcj",
      url: "https://webrd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}",
      options: %{
        subdomains: ["1", "2", "3", "4"],
        maxZoom: 18,
        attribution: "&copy; 高德地图",
        referrerPolicy: "strict-origin-when-cross-origin"
      }
    },
    %{
      key: "amap_satellite",
      label: "高德卫星",
      coord: "gcj",
      url: "https://webst0{s}.is.autonavi.com/appmaptile?style=6&x={x}&y={y}&z={z}",
      options: %{
        subdomains: ["1", "2", "3", "4"],
        maxZoom: 18,
        attribution: "&copy; 高德地图",
        referrerPolicy: "strict-origin-when-cross-origin"
      }
    },
    %{
      key: "google",
      label: "Google 地图",
      coord: "wgs",
      url: "https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}",
      options: %{
        subdomains: ["0", "1", "2", "3"],
        maxZoom: 20,
        attribution: "&copy; Google",
        referrerPolicy: "strict-origin-when-cross-origin"
      }
    }
  ]

  @doc "The base maps as JSON for the `data-tile-layer` attribute of a map hook."
  def tile_layer do
    Jason.encode!(%{layers: @layers, default: default_key()})
  end

  @doc "Tile server origins, for the preconnect hints."
  def tile_origins do
    @layers |> Enum.map(&tile_origin(&1.url, &1.options)) |> Enum.uniq()
  end

  defp default_key do
    configured = Application.get_env(:teslamate, :map_tile_source)

    if configured in Enum.map(@layers, & &1.key), do: configured, else: "osm"
  end

  # Expand the `{s}` subdomain template: preconnect only accepts a real host.
  defp tile_origin(url, %{subdomains: [first | _]}),
    do: host_of(String.replace(url, "{s}", first))

  defp tile_origin(url, _options), do: host_of(url)

  defp host_of(url) do
    %URI{scheme: scheme, host: host, port: port} = URI.parse(url)
    URI.to_string(%URI{scheme: scheme, host: host, port: port})
  end

  @doc """
  Base map selector for the browser preference. Switching reloads the page, so
  the new projection applies when the maps are created.
  """
  def base_map_select(assigns) do
    ~H"""
    <div class="level">
      <div class="level-right">
        <div class="select is-small">
          <select
            id="base-map-select"
            data-tile-layer={tile_layer()}
            phx-hook="BaseMapSelect"
            aria-label={gettext("Base map")}
          >
          </select>
        </div>
      </div>
    </div>
    """
  end

  @doc "Starts DNS and TLS to the tile servers while the page loads."
  def tile_preconnect(assigns) do
    assigns = assign(assigns, :origins, tile_origins())

    ~H"""
    <link :for={origin <- @origins} rel="preconnect" href={origin} />
    """
  end
end
