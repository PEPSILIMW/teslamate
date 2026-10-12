defmodule TeslaMate.Locations.Geocoder do
  alias TeslaMate.Locations.Address

  @amap_base_url "https://restapi.amap.com/v3"
  @osm_base_url "https://nominatim.openstreetmap.org"

  defp get_api_key do
    case System.get_env("AMAP_KEY") || System.get_env("AMAP_REST_KEY") || Application.get_env(:teslamate, :amap_key, "") do
      key when is_binary(key) -> String.trim(key)
      _ -> ""
    end
  end

  defp amap_client do
    Tesla.client(
      [
        {Tesla.Middleware.BaseUrl, @amap_base_url},
        {Tesla.Middleware.Headers, [{"user-agent", "TeslaMate/#{TeslaMate.Version.version()}"}]},
        Tesla.Middleware.JSON,
        {Tesla.Middleware.Logger, debug: false, level: &log_level/1}
      ],
      {Tesla.Adapter.Finch, name: TeslaMate.HTTP, receive_timeout: 10_000}
    )
  end

  defp osm_client do
    Tesla.client(
      [
        {Tesla.Middleware.BaseUrl, @osm_base_url},
        {Tesla.Middleware.Headers, [
          {"user-agent", "TeslaMate-Zh/#{TeslaMate.Version.version()} (teslamate-zh@github)"},
          {"accept-language", "zh-CN,zh;q=0.9"}
        ]},
        Tesla.Middleware.JSON,
        {Tesla.Middleware.Logger, debug: false, level: &log_level/1}
      ],
      {Tesla.Adapter.Finch, name: TeslaMate.HTTP, receive_timeout: 10_000}
    )
  end

  def reverse_lookup(lat, lon, lang \\ "zh-CN") do
    key = get_api_key()

    if key != "" do
      case amap_reverse_lookup(lat, lon, key) do
        {:ok, address} -> {:ok, address}
        {:error, reason} ->
          # AMap failed, fallback to OSM
          osm_reverse_lookup(lat, lon, lang)
      end
    else
      # No AMap Key configured, use OSM directly
      osm_reverse_lookup(lat, lon, lang)
    end
  end

  defp amap_reverse_lookup(lat, lon, key) do
    opts = [
      key: key,
      location: "#{lon},#{lat}",
      coordsys: "gps",
      extensions: "all",
      radius: 800,
      output: "JSON"
    ]

    with {:ok, %Tesla.Env{status: 200, body: %{"status" => "1", "regeocode" => _} = body}} <-
           Tesla.get(amap_client(), "/geocode/regeo", query: opts),
         {:ok, address} <- into_amap_address(body, lat, lon) do
      {:ok, address}
    else
      {:ok, %Tesla.Env{status: 200, body: %{"info" => info, "infocode" => code}}} ->
        {:error, {:amap_error, "#{info} (code: #{code})"}}

      {:error, reason} ->
        {:error, reason}

      _ ->
        {:error, :amap_lookup_failed}
    end
  end

  defp osm_reverse_lookup(lat, lon, _lang) do
    opts = [
      lat: lat,
      lon: lon,
      format: "jsonv2",
      "accept-language": "zh-CN"
    ]

    with {:ok, %Tesla.Env{status: 200, body: body}} when is_map(body) <-
           Tesla.get(osm_client(), "/reverse", query: opts),
         {:ok, address} <- into_osm_address(body, lat, lon) do
      {:ok, address}
    else
      _ ->
        # Ultimate fallback when all networks fail
        fallback_address(lat, lon)
    end
  end

  def details(addresses, lang) when is_list(addresses) do
    results =
      Enum.map(addresses, fn %Address{} = a ->
        lat = if is_struct(a.latitude, Decimal), do: Decimal.to_float(a.latitude), else: a.latitude
        lon = if is_struct(a.longitude, Decimal), do: Decimal.to_float(a.longitude), else: a.longitude

        case reverse_lookup(lat, lon, lang) do
          {:ok, address} -> address
          {:error, _reason} -> nil
        end
      end)

    {:ok, results}
  end

  defp into_amap_address(%{"status" => "1", "regeocode" => regeo} = raw, lat, lon) do
    comp = Map.get(regeo, "addressComponent", %{})
    formatted_address = Map.get(regeo, "formatted_address")

    first_aoi =
      case Map.get(regeo, "aois") do
        [first | _] when is_map(first) -> first
        _ -> nil
      end

    first_poi =
      case Map.get(regeo, "pois") do
        [first | _] when is_map(first) -> first
        _ -> nil
      end

    street_number = Map.get(comp, "streetNumber", %{})

    road =
      if is_map(street_number),
        do: Map.get(street_number, "street"),
        else: nil

    house_number =
      if is_map(street_number),
        do: Map.get(street_number, "number"),
        else: nil

    township = Map.get(comp, "township")

    name =
      (first_aoi && Map.get(first_aoi, "name")) ||
        (first_poi && Map.get(first_poi, "name")) ||
        get_nested(comp, ["neighborhood", "name"]) ||
        get_nested(comp, ["building", "name"]) ||
        (road && if(house_number, do: "#{road}#{house_number}", else: road)) ||
        (is_binary(township) && township != "" && township) ||
        formatted_address

    neighbourhood =
      (first_aoi && Map.get(first_aoi, "name")) ||
        get_nested(comp, ["neighborhood", "name"]) || township

    province = Map.get(comp, "province")

    district =
      case Map.get(comp, "district") do
        d when is_binary(d) and d != "" -> d
        _ -> nil
      end

    # Prefer district for municipalities (e.g. 嘉定区, 虹口区) so Grafana displays District
    city =
      district ||
      case Map.get(comp, "city") do
        c when is_binary(c) and c != "" -> c
        _ -> province
      end

    country =
      case Map.get(comp, "country") do
        c when is_binary(c) and c != "" -> c
        _ -> "中国"
      end

    osm_id =
      :erlang.phash2({
        Float.round(lat * 1.0, 4),
        Float.round(lon * 1.0, 4),
        formatted_address
      })

    address = %{
      display_name: formatted_address,
      osm_id: osm_id,
      osm_type: "amap",
      latitude: lat,
      longitude: lon,
      name: name,
      house_number: house_number,
      road: road,
      neighbourhood: neighbourhood,
      city: city,
      county: district,
      postcode: Map.get(comp, "adcode"),
      state: province,
      state_district: nil,
      country: country,
      raw: raw
    }

    {:ok, address}
  end

  defp into_osm_address(body, lat, lon) do
    addr = Map.get(body, "address", %{})
    display_name = Map.get(body, "display_name", "")

    name =
      Map.get(addr, "amenity") ||
      Map.get(addr, "residential") ||
      Map.get(addr, "building") ||
      Map.get(addr, "university") ||
      Map.get(addr, "college") ||
      Map.get(addr, "school") ||
      Map.get(addr, "highway") ||
      Map.get(addr, "road") ||
      Map.get(body, "name") ||
      Map.get(addr, "suburb") ||
      (case String.split(display_name, ",") do
         [first | _] when byte_size(first) > 0 -> String.trim(first)
         _ -> "地点"
       end)

    city =
      Map.get(addr, "district") ||
      Map.get(addr, "city_district") ||
      Map.get(addr, "city") ||
      Map.get(addr, "suburb") ||
      Map.get(addr, "county") ||
      Map.get(addr, "state") ||
      "中国"

    osm_id = Map.get(body, "osm_id") || :erlang.phash2({lat, lon})

    address = %{
      display_name: display_name,
      osm_id: osm_id,
      osm_type: Map.get(body, "osm_type", "node"),
      latitude: lat,
      longitude: lon,
      name: name,
      house_number: Map.get(addr, "house_number"),
      road: Map.get(addr, "road"),
      neighbourhood: Map.get(addr, "neighbourhood") || Map.get(addr, "suburb"),
      city: city,
      county: Map.get(addr, "county"),
      postcode: Map.get(addr, "postcode"),
      state: Map.get(addr, "state"),
      state_district: nil,
      country: Map.get(addr, "country", "中国"),
      raw: body
    }

    {:ok, address}
  end

  defp fallback_address(lat, lon) do
    osm_id = :erlang.phash2({lat, lon})
    address = %{
      display_name: "#{Float.round(lat * 1.0, 5)}, #{Float.round(lon * 1.0, 5)}",
      osm_id: osm_id,
      osm_type: "fallback",
      latitude: lat,
      longitude: lon,
      name: "地点",
      house_number: nil,
      road: nil,
      neighbourhood: nil,
      city: "中国",
      county: nil,
      postcode: nil,
      state: nil,
      state_district: nil,
      country: "中国",
      raw: %{}
    }
    {:ok, address}
  end

  defp get_nested(map, keys) when is_map(map) do
    case get_in(map, keys) do
      val when is_binary(val) and val != "" -> val
      _ -> nil
    end
  end

  defp get_nested(_not_map, _keys), do: nil

  defp log_level({:ok, %Tesla.Env{} = env}) when env.status >= 400, do: :warning
  defp log_level({:ok, %Tesla.Env{}}), do: :info
  defp log_level({:error, _reason}), do: :error
end
