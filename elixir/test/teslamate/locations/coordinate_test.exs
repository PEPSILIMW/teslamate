defmodule TeslaMate.Locations.CoordinateTest do
  use ExUnit.Case, async: true

  alias TeslaMate.Locations.Coordinate

  test "out of china check" do
    # Beijing
    assert Coordinate.out_of_china?(39.9042, 116.4074) == false
    # Shanghai
    assert Coordinate.out_of_china?(31.2304, 121.4737) == false
    # New York
    assert Coordinate.out_of_china?(40.7128, -74.0060) == true
    # London
    assert Coordinate.out_of_china?(51.5074, -0.1278) == true
  end

  test "wgs84 to gcj02 and gcj02 to wgs84 roundtrip" do
    # Beijing Tiananmen coordinates (WGS-84)
    wgs_lat = 39.908722
    wgs_lon = 116.397496

    {gcj_lat, gcj_lon} = Coordinate.wgs84_to_gcj02(wgs_lat, wgs_lon)

    # Offset should exist within China
    assert abs(gcj_lat - wgs_lat) > 0.0001
    assert abs(gcj_lon - wgs_lon) > 0.0001

    # Convert back to WGS-84
    {restored_lat, restored_lon} = Coordinate.gcj02_to_wgs84(gcj_lat, gcj_lon)

    # Precision should be high (less than 1 meter / 0.00001 degrees)
    assert abs(restored_lat - wgs_lat) < 0.00001
    assert abs(restored_lon - wgs_lon) < 0.00001
  end

  test "out of china coordinates are not transformed" do
    # Berlin
    lat = 52.5200
    lon = 13.4050

    assert Coordinate.wgs84_to_gcj02(lat, lon) == {lat, lon}
    assert Coordinate.gcj02_to_wgs84(lat, lon) == {lat, lon}
  end

  test "handles Decimal types" do
    lat = Decimal.new("39.908722")
    lon = Decimal.new("116.397496")

    {glat, glon} = Coordinate.wgs84_to_gcj02(lat, lon)
    assert is_struct(glat, Decimal)
    assert is_struct(glon, Decimal)
  end
end
