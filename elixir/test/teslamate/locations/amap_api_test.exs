defmodule TeslaMate.Locations.AmapApiTest do
  # Mock 以 meck 全局模式替换 Tesla.Adapter.Finch，不能与并发用例共享
  use ExUnit.Case, async: false

  alias TeslaMate.Locations.AmapApi

  import Mock

  @tag :amap
  test "test amap reverse lookup" do
    with_mock Tesla.Adapter.Finch,
      call: fn %Tesla.Env{} = env, _opts ->
        # location 为 WGS-84 转 GCJ-02 后的坐标；sig = MD5 大写(参数升序 k=v& 拼接 + SK)
        assert env.url == "https://restapi.amap.com/v3/geocode/regeo"

        assert env.query == [
                 key: "test",
                 location: "116.39732404556646,39.90873416399504",
                 output: :json,
                 extensions: :all,
                 radius: 500,
                 roadlevel: 0,
                 sig: "3D5E2626ED77D261FBF41CD9176B207D"
               ]

        {:ok,
         %Tesla.Env{
           body: %{
             "status" => "1",
             "regeocode" => %{
               "formatted_address" => "北京市东城区东华门街道天安门",
               "addressComponent" => %{
                 "province" => "北京市",
                 "city" => [],
                 "district" => "东城区",
                 "citycode" => "010",
                 "township" => "东华门街道",
                 "neighborhood" => %{"name" => ["东华门街道"]},
                 "streetNumber" => %{"street" => "中华路", "number" => "甲10号"},
                 "businessAreas" => [%{"name" => "前门"}]
               },
               "pois" => [
                 %{
                   "name" => "天安门",
                   "businessarea" => "前门",
                   "type" => "旅游景点;人文景观",
                   "address" => "北京市东城区长安街"
                 }
               ]
             }
           },
           headers: [{"content-type", "application/json"}],
           status: 200
         }}
      end do
      assert {:ok, address} =
               AmapApi.reverse_lookup(39.907333, 116.391083, "zh", %{key: "test", sig: "test"})

      assert address.display_name == "北京市东城区东华门街道天安门"
      assert address.name == "天安门"
      assert address.city == "北京市"
      assert address.county == "东城区"
      assert address.state == "北京市"
      assert address.country == "中国"
      assert address.road == "中华路"
      assert address.house_number == "甲10号"
      assert address.neighbourhood == "东华门街道"
      # 返回保持输入的 WGS-84 坐标
      assert address.latitude == 39.907333
      assert address.longitude == 116.391083
    end
  end

  @tag :amap
  test "does not sign the request when the private key is not set" do
    with_mock Tesla.Adapter.Finch,
      call: fn %Tesla.Env{} = env, _opts ->
        # 未设置签名私钥时不附加 sig
        assert env.query == [
                 key: "test",
                 location: "116.39732404556646,39.90873416399504",
                 output: :json,
                 extensions: :all,
                 radius: 500,
                 roadlevel: 0
               ]

        {:ok,
         %Tesla.Env{
           body: %{"status" => "1", "regeocode" => %{"formatted_address" => "北京市东城区"}},
           headers: [{"content-type", "application/json"}],
           status: 200
         }}
      end do
      assert {:ok, address} =
               AmapApi.reverse_lookup(39.907333, 116.391083, "zh", %{key: "test", sig: nil})

      assert address.display_name == "北京市东城区"
    end
  end
end
