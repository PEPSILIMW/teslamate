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

  # Spaces the requests, see Nominatim's usage policy
  def now, do: System.monotonic_time(:millisecond)
  def pause(ms), do: Process.sleep(ms)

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

    # 严格按照显示地名逻辑依次匹配：
    # 1. 住宅综合体名称 (100分)
    # 2. 住宅小区名称 (90分)
    # 3. 商务楼栋 / 单位名称 (80分)
    # 4. 商业综合体名称 (70分)
    # 5. 交通站点名称 (60分)
    # 6. 景区/地标名称 (50分)
    # 7. 道路名称 / 其他 (30分)
    candidates =
      []
      |> collect_poi_candidates(Map.get(regeo, "aois", []))
      |> collect_poi_candidates(Map.get(regeo, "pois", []))
      |> maybe_add_comp_candidate(get_nested(comp, ["neighborhood", "name"]), 90)
      |> maybe_add_comp_candidate(get_nested(comp, ["building", "name"]), 80)
      |> Enum.sort_by(fn {score, _name, dist} -> {-score, dist} end)

    # 过滤掉被降权的附属/误导 POI（score == 0），其余按"分数降序、距离升序"已排好序
    non_obscure =
      Enum.filter(candidates, fn
        {score, name, _dist} when score > 0 and is_binary(name) and name != "" -> true
        _ -> false
      end)

    name =
      case non_obscure do
        [{_score, best_name, _dist} | _] -> best_name
        [] ->
          (road && if(house_number, do: "#{road}#{house_number}", else: road)) ||
            (is_binary(township) && township != "" && township) ||
            formatted_address
      end

    neighbourhood =
      case non_obscure do
        [{_score, best_name, _dist} | _] -> best_name
        [] -> township
      end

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

  defp collect_poi_candidates(acc, items) when is_list(items) do
    Enum.reduce(items, acc, fn item, inner_acc ->
      name = Map.get(item, "name")
      type = Map.get(item, "type", "")
      distance = parse_distance(item["distance"])
      if is_binary(name) and name != "" do
        score = score_amap_poi(name, type)
        [{score, name, distance} | inner_acc]
      else
        inner_acc
      end
    end)
  end

  defp collect_poi_candidates(acc, _), do: acc

  defp maybe_add_comp_candidate(acc, name, score) when is_binary(name) and name != "" do
    [{score, name, 0} | acc]
  end

  defp maybe_add_comp_candidate(acc, _, _), do: acc

  # 1. 住宅综合体名称 (100分)
  # 2. 住宅小区名称 (90分)
  # 3. 商务楼栋 / 单位名称 (80分)
  # 4. 商业综合体名称 (70分)
  # 5. 交通站点名称 (60分)
  # 6. 景区/地标名称 (50分)
  # 7. 道路名称 / 其他 (30分)
  defp score_amap_poi(name, type) do
    cond do
      # 0. 附属设施 / 易误导 POI：门卫、警卫室、岗亭、停车场、公厕、垃圾房等 → 直接归零，绝不选用
      obscure_poi?(name, type) -> 0
      # 1. 住宅综合体
      String.contains?(type, "商务住宅;住宅区") or
      String.contains?(type, "居住区") or
      name_contains?(name, ["理想之地", "万科", "金地", "保利", "中海", "华润", "绿城", "世茂", "龙湖", "大悦城"]) ->
        if name_contains?(name, ["小区", "弄", "苑", "坊", "里", "家园", "公寓", "新村", "花园", "别墅"]) do
          90
        else
          100
        end

      # 2. 住宅小区
      String.contains?(type, "住宅小区") or
      name_contains?(name, ["小区", "弄", "苑", "坊", "里", "家园", "公寓", "新村", "花园", "别墅"]) ->
        90

      # 3. 商务楼栋 / 单位名称 / 高校全称
      (name_contains?(name, ["大学", "学院"]) and name_contains?(name, ["校区", "分校"])) or
      (String.contains?(type, "高等院校") and not name_contains?(name, ["门", "路", "公厕", "停车场"])) ->
        85

      String.contains?(type, "学校") or
      String.contains?(type, "高等院校") or
      String.contains?(type, "科研机构") or
      String.contains?(type, "政府机构") or
      String.contains?(type, "社会团体") or
      String.contains?(type, "公司企业") or
      String.contains?(type, "商务楼宇") or
      String.contains?(type, "楼宇") or
      name_contains?(name, ["大学", "学院", "学校", "校区", "大厦", "大楼", "中心", "集团", "公司", "医院", "所", "局", "院", "馆", "总部"]) ->
        80

      # 4. 商业综合体名称
      String.contains?(type, "商场") or
      String.contains?(type, "购物中心") or
      String.contains?(type, "商业街") or
      name_contains?(name, ["印象城", "MEGA", "万达", "荟聚", "恒隆", "万象城", "百联", "天街", "广场", "天地", "奥特莱斯", "购物中心", "商厦", "百货"]) ->
        70

      # 5. 交通站点名称
      String.contains?(type, "地铁站") or
      String.contains?(type, "火车站") or
      String.contains?(type, "机场") or
      String.contains?(type, "公交车站") or
      name_contains?(name, ["地铁站", "火车站", "航站楼", "客运站", "高铁站", "站"]) ->
        60

      # 6. 景区 / 地标名称
      String.contains?(type, "风景名胜") or
      String.contains?(type, "公园广场") or
      String.contains?(type, "旅游景点") or
      name_contains?(name, ["度假区", "景区", "公园", "游乐园", "影视城", "迪士尼", "古镇", "博物馆", "纪念馆"]) ->
        50

      # 7. 交通地名（路口 / 桥 / 立交 / 隧道 / 道路名）→ 低于通用默认，让建筑 / 地标优先（仅当未命中上述具名档位时生效）
      traffic_name?(name, type) -> 20

      true ->
        30
    end
  end

  defp name_contains?(name, keywords) do
    Enum.any?(keywords, &String.contains?(name, &1))
  end

  # 附属设施 / 易误导 POI：高德常把它们当成"最近 POI"返回，但它们都不是用户实际到达的地标
  defp obscure_poi?(name, type) do
    name_contains?(name, [
      "门卫", "门岗", "警卫", "岗亭", "保安室", "保安", "传达室", "收发室",
      "停车场", "停车库", "地下车库", "车库", "车位", "泊位",
      "公厕", "卫生间", "厕所", "垃圾", "配电", "变电", "泵房", "消防",
      "监控室", "值班室", "养护", "道班"
    ]) or
      String.contains?(type, ["门卫", "警卫室", "公共厕所"]) or
      Regex.match?(~r/(?:[Pp]\d|区\d{2,}|[A-Za-z]区\d)/, name)
  end

  # 交通地名：路口 / 桥 / 立交 / 隧道 / 收费站 / 匝道 / 道路名 —— 诚实的地理线名，但不如建筑 / 地标能代表"到达点"
  defp traffic_name?(name, type) do
    name_contains?(name, ["路口", "立交", "高架", "隧道", "收费站", "匝道", "桥", "天桥", "人行"]) or
      String.contains?(type, ["道路", "路口", "立交桥", "隧道", "收费站"])
  end

  defp parse_distance(nil), do: 0
  defp parse_distance(v) when is_integer(v), do: v
  defp parse_distance(v) when is_binary(v) do
    case Integer.parse(v) do
      {n, _} -> n
      :error -> 0
    end
  end
  defp parse_distance(_), do: 0

  defp log_level({:ok, %Tesla.Env{} = env}) when env.status >= 400, do: :warning
  defp log_level({:ok, %Tesla.Env{}}), do: :info
  defp log_level({:error, _reason}), do: :error
end
