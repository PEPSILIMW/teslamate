defmodule TeslaMateWeb.MapComponents do
  @moduledoc """
  Defines the tile layer of the maps once, for both its consumers: the map
  hooks, which read it from `data-tile-layer`, and the preconnect hint, which
  sets up the connection to the tile server before the hooks mount.
  """

  use Phoenix.Component

  @tile_url "https://webrd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x={x}&y={y}&z={z}"
  @subdomains ["1", "2", "3", "4"]

  @tile_layer Jason.encode!(%{
                url: @tile_url,
                options: %{
                  subdomains: @subdomains,
                  maxZoom: 18,
                  minZoom: 3,
                  attribution:
                    ~s(&copy; <a href="https://www.amap.com/" target="_blank">高德地图 AutoNavi</a>)
                }
              })

  @tile_origin "https://webrd01.is.autonavi.com"

  @doc "The tile layer as JSON for the `data-tile-layer` attribute of a map hook."
  def tile_layer, do: @tile_layer

  @doc "Starts DNS and TLS to the tile server while the page loads."
  def tile_preconnect(assigns) do
    assigns = assign(assigns, :href, @tile_origin)

    ~H"""
    <link rel="preconnect" href={@href} />
    """
  end
end
