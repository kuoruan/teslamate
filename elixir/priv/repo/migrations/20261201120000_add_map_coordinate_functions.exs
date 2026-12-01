defmodule TeslaMate.Repo.Migrations.AddMapCoordinateFunctions do
  use Ecto.Migration

  # Coordinates are stored as WGS-84 and stay that way. The GCJ-02 basemap
  # (Amap) needs shifted coordinates, so the dashboards select a display
  # coordinate with these functions.
  #
  # Algorithm: the widely used public GCJ-02 obfuscation (eviltransform),
  # the same constants as lib/teslamate/locations/coord_converter.ex.
  # Outside China the coordinate is returned unchanged.
  def up do
    execute("""
    CREATE FUNCTION is_outside_china(lat double precision, lng double precision)
    RETURNS boolean
    AS $$
      SELECT lng < 72.004 OR lng > 137.8347 OR lat < 0.8293 OR lat > 55.8271;
    $$
    LANGUAGE SQL
    IMMUTABLE
    PARALLEL SAFE;
    """)

    execute("""
    CREATE FUNCTION wgs84_to_gcj02_lat(wgs_lat double precision, wgs_lng double precision)
    RETURNS double precision
    AS $$
    DECLARE
      a CONSTANT double precision := 6378245.0;
      ee CONSTANT double precision := 0.00669342162296594323;
      x double precision;
      y double precision;
      d double precision;
      magic double precision;
    BEGIN
      IF is_outside_china(wgs_lat, wgs_lng) THEN
        RETURN wgs_lat;
      END IF;

      x := wgs_lng - 105.0;
      y := wgs_lat - 35.0;

      d := -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x));
      d := d + (20.0 * sin(6.0 * x * pi()) + 20.0 * sin(2.0 * x * pi())) * 2.0 / 3.0;
      d := d + (20.0 * sin(y * pi()) + 40.0 * sin(y / 3.0 * pi())) * 2.0 / 3.0;
      d := d + (160.0 * sin(y / 12.0 * pi()) + 320.0 * sin(y * pi() / 30.0)) * 2.0 / 3.0;

      magic := 1.0 - ee * power(sin(wgs_lat / 180.0 * pi()), 2);
      d := (d * 180.0) / ((a * (1.0 - ee)) / (magic * sqrt(magic)) * pi());

      RETURN wgs_lat + d;
    END;
    $$
    LANGUAGE plpgsql
    IMMUTABLE
    STRICT
    PARALLEL SAFE;
    """)

    execute("""
    CREATE FUNCTION wgs84_to_gcj02_lng(wgs_lat double precision, wgs_lng double precision)
    RETURNS double precision
    AS $$
    DECLARE
      a CONSTANT double precision := 6378245.0;
      ee CONSTANT double precision := 0.00669342162296594323;
      x double precision;
      y double precision;
      d double precision;
      magic double precision;
    BEGIN
      IF is_outside_china(wgs_lat, wgs_lng) THEN
        RETURN wgs_lng;
      END IF;

      x := wgs_lng - 105.0;
      y := wgs_lat - 35.0;

      d := 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x));
      d := d + (20.0 * sin(6.0 * x * pi()) + 20.0 * sin(2.0 * x * pi())) * 2.0 / 3.0;
      d := d + (20.0 * sin(x * pi()) + 40.0 * sin(x / 3.0 * pi())) * 2.0 / 3.0;
      d := d + (150.0 * sin(x / 12.0 * pi()) + 300.0 * sin(x * pi() / 30.0)) * 2.0 / 3.0;

      magic := 1.0 - ee * power(sin(wgs_lat / 180.0 * pi()), 2);
      d := (d * 180.0) / (a / sqrt(magic) * cos(wgs_lat / 180.0 * pi()) * pi());

      RETURN wgs_lng + d;
    END;
    $$
    LANGUAGE plpgsql
    IMMUTABLE
    STRICT
    PARALLEL SAFE;
    """)

    # The wrappers take the selected basemap URL, so one dashboard variable
    # drives both the tiles and the coordinate conversion.
    execute("""
    CREATE FUNCTION lat_for_map(map_url text, wgs_lat double precision, wgs_lng double precision)
    RETURNS double precision
    AS $$
      SELECT CASE
        WHEN map_url ILIKE '%autonavi%'
        THEN wgs84_to_gcj02_lat(wgs_lat, wgs_lng)
        ELSE wgs_lat
      END;
    $$
    LANGUAGE SQL
    IMMUTABLE
    PARALLEL SAFE;
    """)

    execute("""
    CREATE FUNCTION lng_for_map(map_url text, wgs_lat double precision, wgs_lng double precision)
    RETURNS double precision
    AS $$
      SELECT CASE
        WHEN map_url ILIKE '%autonavi%'
        THEN wgs84_to_gcj02_lng(wgs_lat, wgs_lng)
        ELSE wgs_lng
      END;
    $$
    LANGUAGE SQL
    IMMUTABLE
    PARALLEL SAFE;
    """)
  end

  def down do
    execute("DROP FUNCTION IF EXISTS lat_for_map(text, double precision, double precision);")
    execute("DROP FUNCTION IF EXISTS lng_for_map(text, double precision, double precision);")
    execute("DROP FUNCTION IF EXISTS wgs84_to_gcj02_lat(double precision, double precision);")
    execute("DROP FUNCTION IF EXISTS wgs84_to_gcj02_lng(double precision, double precision);")
    execute("DROP FUNCTION IF EXISTS is_outside_china(double precision, double precision);")
  end
end