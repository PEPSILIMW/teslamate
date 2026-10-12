defmodule TeslaMate.Locations.Coordinate do
  @moduledoc """
  WGS-84 to GCJ-02 and GCJ-02 to WGS-84 coordinate transformation.
  """

  @a 6378245.0
  @ee 0.00669342162296594323
  @pi :math.pi()

  @doc """
  Determines if a coordinate is outside China mainland.
  """
  def out_of_china?(lat, lon) when is_number(lat) and is_number(lon) do
    lon < 72.004 or lon > 137.8347 or lat < 0.8293 or lat > 55.8271
  end

  def out_of_china?(_lat, _lon), do: false

  @doc """
  Converts WGS-84 coordinates to GCJ-02 (Mars coordinates used by Amap).
  """
  def wgs84_to_gcj02(nil, nil), do: {nil, nil}

  def wgs84_to_gcj02(%Decimal{} = lat, %Decimal{} = lon) do
    {glat, glon} = wgs84_to_gcj02(Decimal.to_float(lat), Decimal.to_float(lon))
    {Decimal.from_float(glat), Decimal.from_float(glon)}
  end

  def wgs84_to_gcj02(lat, lon) when is_binary(lat) and is_binary(lon) do
    with {lat_f, ""} <- Float.parse(lat),
         {lon_f, ""} <- Float.parse(lon) do
      {glat, glon} = wgs84_to_gcj02(lat_f, lon_f)
      {to_string(glat), to_string(glon)}
    else
      _ -> {lat, lon}
    end
  end

  def wgs84_to_gcj02(lat, lon) when is_number(lat) and is_number(lon) do
    lat = lat * 1.0
    lon = lon * 1.0

    if out_of_china?(lat, lon) do
      {lat, lon}
    else
      dlat = transform_lat(lon - 105.0, lat - 35.0)
      dlon = transform_lon(lon - 105.0, lat - 35.0)
      radlat = lat / 180.0 * @pi
      magic = :math.sin(radlat)
      magic = 1 - @ee * magic * magic
      sqrtmagic = :math.sqrt(magic)
      dlat = (dlat * 180.0) / ((@a * (1 - @ee)) / (magic * sqrtmagic) * @pi)
      dlon = (dlon * 180.0) / (@a / sqrtmagic * :math.cos(radlat) * @pi)
      {lat + dlat, lon + dlon}
    end
  end

  def wgs84_to_gcj02(lat, lon), do: {lat, lon}

  @doc """
  Converts GCJ-02 coordinates back to WGS-84.
  """
  def gcj02_to_wgs84(nil, nil), do: {nil, nil}

  def gcj02_to_wgs84(%Decimal{} = lat, %Decimal{} = lon) do
    {wlat, wlon} = gcj02_to_wgs84(Decimal.to_float(lat), Decimal.to_float(lon))
    {Decimal.from_float(wlat), Decimal.from_float(wlon)}
  end

  def gcj02_to_wgs84(lat, lon) when is_binary(lat) and is_binary(lon) do
    with {lat_f, ""} <- Float.parse(lat),
         {lon_f, ""} <- Float.parse(lon) do
      {wlat, wlon} = gcj02_to_wgs84(lat_f, lon_f)
      {to_string(wlat), to_string(wlon)}
    else
      _ -> {lat, lon}
    end
  end

  def gcj02_to_wgs84(lat, lon) when is_number(lat) and is_number(lon) do
    lat = lat * 1.0
    lon = lon * 1.0

    if out_of_china?(lat, lon) do
      {lat, lon}
    else
      {wlat, wlon} = wgs84_to_gcj02(lat, lon)
      dlat = wlat - lat
      dlon = wlon - lon
      {lat - dlat, lon - dlon}
    end
  end

  def gcj02_to_wgs84(lat, lon), do: {lat, lon}

  defp transform_lat(x, y) do
    -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * :math.sqrt(abs(x)) +
      (20.0 * :math.sin(6.0 * x * @pi) + 20.0 * :math.sin(2.0 * x * @pi)) * 2.0 / 3.0 +
      (20.0 * :math.sin(y * @pi) + 40.0 * :math.sin(y / 3.0 * @pi)) * 2.0 / 3.0 +
      (160.0 * :math.sin(y / 12.0 * @pi) + 320.0 * :math.sin(y * @pi / 30.0)) * 2.0 / 3.0
  end

  defp transform_lon(x, y) do
    300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * :math.sqrt(abs(x)) +
      (20.0 * :math.sin(6.0 * x * @pi) + 20.0 * :math.sin(2.0 * x * @pi)) * 2.0 / 3.0 +
      (20.0 * :math.sin(x * @pi) + 40.0 * :math.sin(x / 3.0 * @pi)) * 2.0 / 3.0 +
      (150.0 * :math.sin(x / 12.0 * @pi) + 300.0 * :math.sin(x / 30.0 * @pi)) * 2.0 / 3.0
  end
end
