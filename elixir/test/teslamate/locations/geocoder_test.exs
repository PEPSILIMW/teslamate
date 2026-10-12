defmodule TeslaMate.Locations.GeocoderTest do
  use ExUnit.Case, async: false

  alias TeslaMate.Locations.Geocoder

  import Mock

  defp amap_geocoder_mock(lat, lon, body) do
    {Tesla.Adapter.Finch, [],
     call: fn %Tesla.Env{} = env, _opts ->
       assert env.url == "https://restapi.amap.com/v3/geocode/regeo"
       assert Keyword.get(env.query, :location) == "#{lon},#{lat}"
       assert Keyword.get(env.query, :coordsys) == "gps"

       env = %Tesla.Env{
         body: body,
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

    with_mocks [amap_geocoder_mock(lat, lon, raw_response)] do
      assert {:ok, address} = Geocoder.reverse_lookup(lat, lon)
      assert address.display_name == "北京市朝阳区阜通东大街6号院4号楼望京SOHO"
      assert address.city == "北京市"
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
    lat = 31.298886
    lon = 120.585316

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

    with_mocks [amap_geocoder_mock(lat, lon, raw_response)] do
      assert {:ok, address} = Geocoder.reverse_lookup(lat, lon)
      assert address.city == "苏州市"
      assert address.state == "江苏省"
      assert address.county == "姑苏区"
      assert address.road == "干将西路"
    end
  end

  test "handles Amap API error" do
    lat = 39.990425
    lon = 116.481232

    raw_response = %{
      "status" => "0",
      "info" => "INVALID_USER_KEY",
      "infocode" => "10001"
    }

    with_mocks [amap_geocoder_mock(lat, lon, raw_response)] do
      assert {:error, {:amap_error, msg}} = Geocoder.reverse_lookup(lat, lon)
      assert String.contains?(msg, "INVALID_USER_KEY")
    end
  end
end
