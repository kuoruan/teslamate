defmodule TeslaMate.Maps.BasemapsTest do
  # Touches Application env, so cases cannot run concurrently.
  use ExUnit.Case, async: false

  alias TeslaMate.Maps.Basemaps
  alias TeslaMateWeb.MapComponents

  @expected_keys ["osm", "amap", "amap_satellite", "google", "google_satellite"]

  test "catalog keeps five basemaps in display order with wgs/gcj coords" do
    entries = Basemaps.all()

    assert Enum.map(entries, & &1.key) == @expected_keys
    assert Enum.map(entries, & &1.coord) == ["wgs", "gcj", "gcj", "gcj", "wgs"]
  end

  test "every entry has a label, a tile URL template and options" do
    for entry <- Basemaps.all() do
      assert is_binary(entry.label) and entry.label != ""
      assert entry.url =~ "https://" and entry.url =~ "{z}"
      assert is_map(entry.options)
    end
  end

  test "labels are unique (the layers control keys layers by label)" do
    labels = Enum.map(Basemaps.all(), & &1.label)
    assert length(Enum.uniq(labels)) == length(labels)
  end

  test "fetch resolves canonical keys" do
    for key <- @expected_keys do
      assert {:ok, %{key: ^key}} = Basemaps.fetch(key)
    end
  end

  test "fetch rejects retired providers and unknown values" do
    assert Basemaps.fetch("OpenStreetMap") == :error
    assert Basemaps.fetch("Amap") == :error
    assert Basemaps.fetch("Google") == :error
    assert Basemaps.fetch("Baidu") == :error
    assert Basemaps.fetch("Tencent") == :error
    assert Basemaps.fetch("nope") == :error
    assert Basemaps.fetch(nil) == :error
    assert Basemaps.fetch("") == :error
  end

  test "tile_layer JSON matches the single catalog" do
    previous = Application.get_env(:teslamate, :map_tile_source)
    on_exit(fn -> Application.put_env(:teslamate, :map_tile_source, previous) end)
    Application.put_env(:teslamate, :map_tile_source, "osm")

    decoded = MapComponents.tile_layer() |> Jason.decode!()
    assert decoded["default"] == "osm"
    assert decoded["layers"] == Jason.decode!(Jason.encode!(Basemaps.all()))
  end

  test "tile_layer default follows config, unknown falls back to osm" do
    previous = Application.get_env(:teslamate, :map_tile_source)
    on_exit(fn -> Application.put_env(:teslamate, :map_tile_source, previous) end)

    for {configured, expected} <- [
          {"amap", "amap"},
          {"google", "google"},
          {"Google", "osm"},
          {"nope", "osm"},
          {nil, "osm"}
        ] do
      Application.put_env(:teslamate, :map_tile_source, configured)
      assert MapComponents.tile_layer() |> Jason.decode!() |> Map.get("default") == expected
    end
  end

  test "tile URL templates only use z/x/y/s placeholders" do
    for entry <- Basemaps.all() do
      placeholders =
        Regex.scan(~r/\{(\w+)\}/, entry.url, capture: :all_but_first)
        |> List.flatten()
        |> Enum.uniq()
        |> Enum.sort()

      assert placeholders -- ["s", "x", "y", "z"] == []

      if "s" in placeholders do
        assert %{subdomains: [_ | _]} = entry.options
      else
        refute Map.has_key?(entry.options, :subdomains)
      end
    end
  end
end
