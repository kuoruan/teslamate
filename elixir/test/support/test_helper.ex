defmodule TestHelper do
  import ExUnit.Assertions

  # Asserts that the page's map gets base maps, and that the page
  # preconnects to the servers of exactly those base maps.
  def assert_tile_preconnect(html) do
    document = Floki.parse_document!(html)

    assert [tile_layers] =
             document
             |> Floki.find("[data-tile-layer]")
             |> Floki.attribute("data-tile-layer")

    assert %{"layers" => layers} = Jason.decode!(tile_layers)

    for layer <- layers do
      %URI{scheme: scheme, host: host} = URI.parse(tile_url(layer))

      assert [_] =
               Floki.find(document, ~s(link[rel=preconnect][href="#{scheme}://#{host}"]))
    end
  end

  defp tile_url(layer) do
    case layer do
      %{"options" => %{"subdomains" => [first | _]}} ->
        String.replace(layer["url"], "{s}", first)

      _ ->
        layer["url"]
    end
  end

  # A lookup over the network (Nominatim, an SRTM tile download) takes a
  # while: a checked out DB connection would be held that long.
  def refute_checked_out!(lookup) do
    if TeslaMate.Repo.checked_out?(), do: raise("#{lookup} with a checked out DB connection")
  end

  def eventually(fun, opts \\ []) do
    eventually(fun, Keyword.get(opts, :attempts, 10), Keyword.get(opts, :delay, 100))
  end

  defp eventually(fun, attempts, delay) do
    fun.()
  rescue
    e in [ExUnit.AssertionError] ->
      if attempts == 1, do: reraise(e, __STACKTRACE__)
      Process.sleep(delay)
      eventually(fun, attempts - 1, delay)
  end

  # Drains all Home Assistant discovery config messages published by
  # MqttPublisherMock, so they don't leak into subsequent assertions.
  def drain_discovery_configs do
    receive do
      {MqttPublisherMock, {:publish, "homeassistant/" <> _, _, [retain: true, qos: 1]}} ->
        drain_discovery_configs()
    after
      200 -> :ok
    end
  end

  defmacro decimal(value) do
    value
    |> to_string()
    |> Decimal.new()
    |> Macro.escape()
  end
end
