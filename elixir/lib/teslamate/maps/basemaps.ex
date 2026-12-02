defmodule TeslaMate.Maps.Basemaps do
  @moduledoc """
  Shared basemap catalog for the web interface (`TeslaMateWeb.MapComponents`,
  via `data-tile-layer` JSON) and the tile proxy (`TeslaMate.Maps.Tile`,
  via `/tile/:zoom/:x/:y?source=`): one new entry here covers both.

  `coord` selects the projection (`"wgs"` or `"gcj"`). The Grafana
  dashboards keep their own copy of this catalog (`map_catalog` in
  trip/visited/charging-stats.json): keep them in sync, and
  interpolate it as `${map_catalog}` with hand-written quotes.
  Values here must not contain single quotes.
  """

  @basemaps [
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
      url:
        "https://webrd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x={x}&y={y}&z={z}",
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
      # Roadmap tiles for China use the GCJ-02 grid.
      key: "google",
      label: "Google 地图",
      coord: "gcj",
      url: "https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}",
      options: %{
        subdomains: ["0", "1", "2", "3"],
        maxZoom: 20,
        attribution: "&copy; Google",
        referrerPolicy: "strict-origin-when-cross-origin"
      }
    },
    %{
      # Satellite imagery without labels is WGS-84, unlike the roadmap.
      key: "google_satellite",
      label: "Google 卫星",
      coord: "wgs",
      url: "https://mt{s}.google.com/vt/lyrs=s&x={x}&y={y}&z={z}",
      options: %{
        subdomains: ["0", "1", "2", "3"],
        maxZoom: 20,
        attribution: "&copy; Google",
        referrerPolicy: "strict-origin-when-cross-origin"
      }
    }
  ]

  @doc "All basemaps, in display order."
  def all, do: @basemaps

  @doc "Find a basemap by key. Returns `{:ok, entry}` or `:error`."
  def fetch(key) when is_binary(key) do
    case Enum.find(@basemaps, &(&1.key == key)) do
      nil -> :error
      entry -> {:ok, entry}
    end
  end

  def fetch(_), do: :error
end
