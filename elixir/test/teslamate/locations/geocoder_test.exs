defmodule TeslaMate.Locations.GeocoderTest do
  use ExUnit.Case, async: false

  alias TeslaMate.Locations.{Address, Geocoder}

  import Mock

  setup do
    original_key = System.get_env("AMAP_KEY")
    System.put_env("AMAP_KEY", "test-key")

    on_exit(fn ->
      if original_key, do: System.put_env("AMAP_KEY", original_key), else: System.delete_env("AMAP_KEY")
    end)
  end

  defp amap_geocoder_mock(location, body) do
    {Tesla.Adapter.Finch, [],
     call: fn %Tesla.Env{} = env, _opts ->
       assert env.url == "https://restapi.amap.com/v3/geocode/regeo"
       assert Keyword.get(env.query, :location) == location
       refute Keyword.has_key?(env.query, :coordsys)

       env = %Tesla.Env{
         body: Jason.encode!(body),
         headers: [
           {"content-type", "application/json; charset=UTF-8"}
         ],
         status: 200
       }

       {:ok, env}
     end}
  end

  test "does a reverse lookup of the given coordinates using Amap API" do
    lat = 39.990425
    lon = 116.481232

    raw_response = %{
      "status" => "1",
      "info" => "OK",
      "infocode" => "10000",
      "regeocode" => %{
        "formatted_address" => "北京市朝阳区阜通东大街6号院4号楼望京SOHO",
        "addressComponent" => %{
          "country" => "中国",
          "province" => "北京市",
          "city" => [],
          "citycode" => "010",
          "district" => "朝阳区",
          "adcode" => "110105",
          "township" => "望京街道",
          "towncode" => "110105007000",
          "neighborhood" => %{
            "name" => "望京SOHO",
            "type" => "商务住宅;楼宇;商务写字楼"
          },
          "building" => %{
            "name" => "望京SOHO",
            "type" => "商务住宅;楼宇;商务写字楼"
          },
          "streetNumber" => %{
            "street" => "阜通东大街",
            "number" => "6号",
            "location" => "116.481232,39.990425"
          }
        },
        "pois" => [
          %{
            "id" => "B000A83U6P",
            "name" => "望京SOHO",
            "type" => "商务住宅;楼宇;商务写字楼",
            "address" => "阜通东大街6号",
            "location" => "116.481358,39.990472"
          }
        ]
      }
    }

    with_mocks [amap_geocoder_mock("116.487320,39.991705", raw_response)] do
      assert {:ok, address} = Geocoder.reverse_lookup(lat, lon)
      assert address.display_name == "北京市朝阳区阜通东大街6号院4号楼望京SOHO"
      assert address.city == "朝阳区"
      assert address.state == "北京市"
      assert address.county == "朝阳区"
      assert address.road == "阜通东大街"
      assert address.house_number == "6号"
      assert address.name == "望京SOHO"
      assert address.osm_type == "amap"
      assert is_integer(address.osm_id)
      assert address.country == "中国"
    end
  end

  test "resolves non-municipality city" do
    lat = Decimal.new("31.298886")
    lon = Decimal.new("120.585316")

    raw_response = %{
      "status" => "1",
      "info" => "OK",
      "infocode" => "10000",
      "regeocode" => %{
        "formatted_address" => "江苏省苏州市姑苏区干将西路",
        "addressComponent" => %{
          "country" => "中国",
          "province" => "江苏省",
          "city" => "苏州市",
          "district" => "姑苏区",
          "adcode" => "320508",
          "township" => "沧浪街道",
          "streetNumber" => %{
            "street" => "干将西路",
            "number" => "100号"
          }
        },
        "pois" => []
      }
    }

    with_mocks [amap_geocoder_mock("120.589493,31.296701", raw_response)] do
      assert {:ok, address} = Geocoder.reverse_lookup(lat, lon)
      assert address.city == "苏州市"
      assert address.state == "江苏省"
      assert address.county == "姑苏区"
      assert address.road == "干将西路"
    end
  end

  test "falls back to Nominatim in the requested language after an Amap error" do
    lat = 39.990425
    lon = 116.481232

    raw_response = %{
      "status" => "0",
      "info" => "INVALID_USER_KEY",
      "infocode" => "10001"
    }

    {adapter, opts, [call: amap_request]} = amap_geocoder_mock("116.487320,39.991705", raw_response)

    request = fn
      %{url: "https://restapi.amap.com/v3/geocode/regeo"} = env, opts ->
        amap_request.(env, opts)

      %{url: "https://nominatim.openstreetmap.org/reverse"} = env, _opts ->
        assert {"accept-language", "de"} in env.headers
        assert Keyword.get(env.query, :lat) == lat
        {:ok, osm_response(osm_address())}
    end

    with_mocks [{adapter, opts, call: request}] do
      assert {:ok, %{osm_id: 42, osm_type: "way"}} = Geocoder.reverse_lookup(lat, lon, "de")
    end
  end

  test "looks up existing OSM addresses by provider ID with Amap enabled" do
    request = fn env, _opts ->
      assert env.url == "https://nominatim.openstreetmap.org/lookup"
      assert Keyword.get(env.query, :osm_ids) == "W42"
      assert {"accept-language", "de"} in env.headers
      {:ok, osm_response([osm_address()])}
    end

    with_mocks [{Tesla.Adapter.Finch, [], call: request}] do
      addresses = [%Address{osm_type: "way", osm_id: 42}, %Address{osm_type: "amap", osm_id: 43}]

      assert {:ok, [%{osm_type: "way", osm_id: 42}]} = Geocoder.details(addresses, "de")
    end
  end

  test "a failed overseas lookup does not fabricate an address" do
    request = fn env, _opts ->
      assert env.url == "https://nominatim.openstreetmap.org/reverse"
      {:error, :timeout}
    end

    with_mocks [{Tesla.Adapter.Finch, [], call: request}] do
      assert {:error, :timeout} = Geocoder.reverse_lookup(52.5, 13.4)
    end
  end

  defp osm_response(body) do
    %Tesla.Env{
      status: 200,
      headers: [{"content-type", "application/json"}],
      body: Jason.encode!(body)
    }
  end

  defp osm_address do
    %{
      "osm_type" => "way",
      "osm_id" => 42,
      "display_name" => "Example",
      "address" => %{"city" => "Example"}
    }
  end
end
