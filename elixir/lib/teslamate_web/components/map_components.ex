defmodule TeslaMateWeb.MapComponents do
  @moduledoc """
  Base maps for the web interface: the hooks read the catalog from
  `data-tile-layer`, plus preconnect hints. The catalog itself lives in
  `TeslaMate.Maps.Basemaps`.

  `:map_tile_source` (`WEB_MAP_TILE_SOURCE`) picks the default entry; each
  browser may choose another one on the car overview page. `coord` tells the
  hooks which coordinate system the tiles use, so they pick the matching
  projection; stored coordinates stay WGS-84.
  """

  use Phoenix.Component

  alias TeslaMate.Maps.Basemaps

  @doc "The basemaps as JSON for the `data-tile-layer` attribute of a map hook."
  def tile_layer do
    Jason.encode!(%{layers: Basemaps.all(), default: default_key()})
  end

  @doc "Tile server origins, for the preconnect hints."
  def tile_origins do
    Basemaps.all() |> Enum.map(&tile_origin(&1.url, &1.options)) |> Enum.uniq()
  end

  defp default_key do
    configured = Application.get_env(:teslamate, :map_tile_source)

    case Basemaps.fetch(configured) do
      {:ok, %{key: key}} -> key
      :error -> "osm"
    end
  end

  # Expand the `{s}` subdomain template: preconnect only accepts a real host.
  defp tile_origin(url, %{subdomains: [first | _]}),
    do: host_of(String.replace(url, "{s}", first))

  defp tile_origin(url, _options), do: host_of(url)

  defp host_of(url) do
    %URI{scheme: scheme, host: host, port: port} = URI.parse(url)
    URI.to_string(%URI{scheme: scheme, host: host, port: port})
  end

  @doc "Starts DNS and TLS to the tile servers while the page loads."
  def tile_preconnect(assigns) do
    assigns = assign(assigns, :origins, tile_origins())

    ~H"""
    <link :for={origin <- @origins} rel="preconnect" href={origin} />
    """
  end
end
