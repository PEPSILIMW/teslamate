import os
import shutil
import asyncio
import logging
from typing import Optional
from fastapi import FastAPI, Request, Response, WebSocket, WebSocketDisconnect
from fastapi.responses import HTMLResponse, FileResponse, JSONResponse
import httpx
import websockets

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger("teslamate-zh-plugin")

app = FastAPI(title="TeslaMate 中文高德地图插件")

TESLAMATE_UPSTREAM = os.getenv("TESLAMATE_UPSTREAM", "http://teslamate:4000")
AMAP_KEY = os.getenv("AMAP_KEY", "")
DASHBOARDS_SRC = "/app/dashboards"
DASHBOARDS_DST = "/dashboards_out"
DASHBOARDS_INTERNAL_DST = "/dashboards_internal_out"
DASHBOARDS_REPORTS_DST = "/dashboards_reports_out"

# --- 1. 同步 Grafana 仪表盘 (Main / Internal / Reports) ---
def sync_dashboards():
    try:
        logger.info("正在同步中文高德仪表盘到 Grafana 挂载卷...")
        # 1. Main dashboards
        if os.path.exists(DASHBOARDS_DST):
            for item in os.listdir(DASHBOARDS_SRC):
                s = os.path.join(DASHBOARDS_SRC, item)
                if os.path.isfile(s) and item.endswith(".json"):
                    shutil.copy2(s, os.path.join(DASHBOARDS_DST, item))
        
        # 2. Internal dashboards
        src_int = os.path.join(DASHBOARDS_SRC, "internal")
        if os.path.exists(src_int) and os.path.exists(DASHBOARDS_INTERNAL_DST):
            for item in os.listdir(src_int):
                s = os.path.join(src_int, item)
                if os.path.isfile(s) and item.endswith(".json"):
                    shutil.copy2(s, os.path.join(DASHBOARDS_INTERNAL_DST, item))

        # 3. Reports dashboards
        src_rep = os.path.join(DASHBOARDS_SRC, "reports")
        if os.path.exists(src_rep) and os.path.exists(DASHBOARDS_REPORTS_DST):
            for item in os.listdir(src_rep):
                s = os.path.join(src_rep, item)
                if os.path.isfile(s) and item.endswith(".json"):
                    shutil.copy2(s, os.path.join(DASHBOARDS_REPORTS_DST, item))

        logger.info("✅ 中文高德仪表盘 (Main / Internal / Reports) 全部同步完成！")
    except Exception as e:
        logger.error(f"同步仪表盘失败: {e}")

DATABASE_USER = os.getenv("DATABASE_USER", "teslamate")
DATABASE_PASS = os.getenv("DATABASE_PASS", "password123")
DATABASE_NAME = os.getenv("DATABASE_NAME", "teslamate")
DATABASE_HOST = os.getenv("DATABASE_HOST", "database")
DATABASE_PORT = int(os.getenv("DATABASE_PORT", "5432"))

async def init_postgres_coord_functions():
    try:
        import asyncpg
        logger.info(f"正在连接数据库 {DATABASE_HOST}:{DATABASE_PORT}/{DATABASE_NAME} 安装高德坐标纠偏函数...")
        for attempt in range(12):
            try:
                conn = await asyncpg.connect(
                    user=DATABASE_USER,
                    password=DATABASE_PASS,
                    database=DATABASE_NAME,
                    host=DATABASE_HOST,
                    port=DATABASE_PORT,
                    timeout=5.0
                )
                sql = """
                CREATE OR REPLACE FUNCTION transform_lat(x double precision, y double precision) RETURNS double precision AS $$
                DECLARE
                    pi double precision := 3.1415926535897932384626;
                    ret double precision;
                BEGIN
                    ret := -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x));
                    ret := ret + ((20.0 * sin(6.0 * x * pi) + 20.0 * sin(2.0 * x * pi)) * 2.0) / 3.0;
                    ret := ret + ((20.0 * sin(y * pi) + 40.0 * sin((y / 3.0) * pi)) * 2.0) / 3.0;
                    ret := ret + ((160.0 * sin((y / 12.0) * pi) + 320.0 * sin((y * pi) / 30.0)) * 2.0) / 3.0;
                    RETURN ret;
                END;
                $$ LANGUAGE plpgsql IMMUTABLE;

                CREATE OR REPLACE FUNCTION transform_lon(x double precision, y double precision) RETURNS double precision AS $$
                DECLARE
                    pi double precision := 3.1415926535897932384626;
                    ret double precision;
                BEGIN
                    ret := 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x));
                    ret := ret + ((20.0 * sin(6.0 * x * pi) + 20.0 * sin(2.0 * x * pi)) * 2.0) / 3.0;
                    ret := ret + ((20.0 * sin(x * pi) + 40.0 * sin((x / 3.0) * pi)) * 2.0) / 3.0;
                    ret := ret + ((150.0 * sin((x / 12.0) * pi) + 300.0 * sin((x / 30.0) * pi)) * 2.0) / 3.0;
                    RETURN ret;
                END;
                $$ LANGUAGE plpgsql IMMUTABLE;

                CREATE OR REPLACE FUNCTION wgs84_to_gcj02_lat(lat double precision, lon double precision) RETURNS double precision AS $$
                DECLARE
                    a double precision := 6378245.0;
                    ee double precision := 0.00669342162296594323;
                    pi double precision := 3.1415926535897932384626;
                    dlat double precision;
                    radlat double precision;
                    magic double precision;
                    sqrtmagic double precision;
                BEGIN
                    IF lat IS NULL OR lon IS NULL THEN RETURN NULL; END IF;
                    IF lon < 72.004 OR lon > 137.8347 OR lat < 0.8293 OR lat > 55.8271 THEN
                        RETURN lat;
                    END IF;
                    dlat := transform_lat(lon - 105.0, lat - 35.0);
                    radlat := (lat / 180.0) * pi;
                    magic := sin(radlat);
                    magic := 1.0 - ee * magic * magic;
                    sqrtmagic := sqrt(magic);
                    dlat := (dlat * 180.0) / (((a * (1.0 - ee)) / (magic * sqrtmagic)) * pi);
                    RETURN lat + dlat;
                END;
                $$ LANGUAGE plpgsql IMMUTABLE;

                CREATE OR REPLACE FUNCTION wgs84_to_gcj02_lon(lat double precision, lon double precision) RETURNS double precision AS $$
                DECLARE
                    a double precision := 6378245.0;
                    ee double precision := 0.00669342162296594323;
                    pi double precision := 3.1415926535897932384626;
                    dlng double precision;
                    radlat double precision;
                    magic double precision;
                    sqrtmagic double precision;
                BEGIN
                    IF lat IS NULL OR lon IS NULL THEN RETURN NULL; END IF;
                    IF lon < 72.004 OR lon > 137.8347 OR lat < 0.8293 OR lat > 55.8271 THEN
                        RETURN lon;
                    END IF;
                    dlng := transform_lon(lon - 105.0, lat - 35.0);
                    radlat := (lat / 180.0) * pi;
                    magic := sin(radlat);
                    magic := 1.0 - ee * magic * magic;
                    sqrtmagic := sqrt(magic);
                    dlng := (dlng * 180.0) / ((a / sqrtmagic) * cos(radlat) * pi);
                    RETURN lon + dlng;
                END;
                $$ LANGUAGE plpgsql IMMUTABLE;
                """
                await conn.execute(sql)
                await conn.close()
                logger.info("✅ 数据库高德坐标纠偏函数 (wgs84_to_gcj02_lat / wgs84_to_gcj02_lon) 初始化成功！")
                break
            except Exception as e:
                logger.warning(f"等待数据库就绪 (尝试 {attempt+1}/12): {e}")
                await asyncio.sleep(2)
    except Exception as e:
        logger.error(f"初始化数据库函数失败: {e}")

@app.on_event("startup")
async def startup_event():
    sync_dashboards()
    logger.info(f"TeslaMate 中文高德地图插件已启动，上游地址: {TESLAMATE_UPSTREAM}")
    if AMAP_KEY:
        logger.info("✅ 高德地图 API Key 已配置")
    else:
        logger.warning("⚠️ 未配置 AMAP_KEY，逆地理编码将使用基础模式")
    
    # 异步在后台初始化 Postgres 坐标纠偏函数
    asyncio.create_task(init_postgres_coord_functions())

# --- 2. 静态补丁文件路由 ---
@app.get("/__amap_plugin__/patch.js")
async def get_patch_js():
    patch_path = os.path.join(os.path.dirname(__file__), "static", "patch.js")
    return FileResponse(patch_path, media_type="application/javascript")

# --- 3. Nominatim 逆地理编码服务适配器 (Mock OSM Nominatim -> 高德地图) ---
@app.get("/reverse")
@app.get("/nominatim/reverse")
async def mock_nominatim_reverse(lat: Optional[float] = None, lon: Optional[float] = None, format: str = "jsonv2"):
    if lat is None or lon is None:
        return JSONResponse({"error": "Missing coordinates"}, status_code=400)
    
    if AMAP_KEY:
        try:
            async with httpx.AsyncClient(timeout=10.0) as client:
                url = f"https://restapi.amap.com/v3/geocode/regeo?key={AMAP_KEY}&location={lon},{lat}&coordsys=gps&extensions=all"
                resp = await client.get(url)
                if resp.status_code == 200:
                    data = resp.json()
                    if data.get("status") == "1" and "regeocode" in data:
                        regeo = data["regeocode"]
                        comp = regeo.get("addressComponent", {})
                        pois = regeo.get("pois", [])
                        
                        name = (pois[0]["name"] if pois else "") or comp.get("neighborhood", {}).get("name") or comp.get("building", {}).get("name") or regeo.get("formatted_address")
                        street_num = comp.get("streetNumber", {})
                        road = street_num.get("street") if isinstance(street_num, dict) else ""
                        house_number = street_num.get("number") if isinstance(street_num, dict) else ""
                        
                        city = comp.get("city")
                        province = comp.get("province", "")
                        if not isinstance(city, str) or not city:
                            city = province
                        
                        osm_id = abs(hash((round(lat, 4), round(lon, 4), regeo.get("formatted_address")))) % (10**9)
                        
                        nominatim_format = {
                            "place_id": osm_id,
                            "licence": "Data © AutoNavi 高德地图",
                            "osm_type": "node",
                            "osm_id": osm_id,
                            "lat": str(lat),
                            "lon": str(lon),
                            "display_name": regeo.get("formatted_address"),
                            "name": name,
                            "address": {
                                "road": road,
                                "house_number": house_number,
                                "suburb": comp.get("township"),
                                "city_district": comp.get("district"),
                                "city": city,
                                "state": province,
                                "postcode": comp.get("adcode"),
                                "country": comp.get("country") or "中国",
                                "country_code": "cn"
                            }
                        }
                        return JSONResponse(nominatim_format)
        except Exception as e:
            logger.error(f"高德逆地理编码请求失败: {e}")
    
    # 默认回退
    return JSONResponse({
        "place_id": 0,
        "osm_type": "node",
        "osm_id": 0,
        "lat": str(lat),
        "lon": str(lon),
        "display_name": f"位置 ({lat:.5f}, {lon:.5f})",
        "address": {"country": "中国", "country_code": "cn"}
    })

# --- 4. WebSocket 代理支持 (Phoenix LiveView 稳定透传) ---
@app.websocket("/live/websocket")
@app.websocket("/socket/websocket")
async def websocket_proxy(client_ws: WebSocket):
    await client_ws.accept()
    upstream_url = TESLAMATE_UPSTREAM.replace("http://", "ws://").replace("https://", "wss://")
    path = client_ws.url.path
    query = client_ws.url.query
    full_upstream_ws = f"{upstream_url}{path}" + (f"?{query}" if query else "")

    headers = dict(client_ws.headers)
    headers.pop("host", None)
    headers.pop("sec-websocket-key", None)
    headers.pop("sec-websocket-version", None)
    headers.pop("sec-websocket-extensions", None)
    headers.pop("upgrade", None)
    headers.pop("connection", None)
    
    # 注入中文 Cookie
    cookie_str = headers.get("cookie", "")
    if "gettext_locale=" not in cookie_str:
        cookie_str = f"gettext_locale=zh_Hans; {cookie_str}".strip("; ")
        headers["cookie"] = cookie_str

    try:
        from websockets.asyncio.client import connect as ws_connect
        connect_ctx = ws_connect(
            full_upstream_ws,
            additional_headers=headers,
            ping_interval=20,
            ping_timeout=20,
            max_size=10 * 1024 * 1024
        )
    except Exception:
        connect_ctx = websockets.connect(
            full_upstream_ws,
            additional_headers=headers,
            ping_interval=20,
            ping_timeout=20,
            max_size=10 * 1024 * 1024
        )

    try:
        async with connect_ctx as upstream_ws:
            async def forward_to_upstream():
                try:
                    while True:
                        data = await client_ws.receive()
                        if data.get("type") == "websocket.receive":
                            if "text" in data and data["text"] is not None:
                                await upstream_ws.send(data["text"])
                            elif "bytes" in data and data["bytes"] is not None:
                                await upstream_ws.send(data["bytes"])
                        elif data.get("type") == "websocket.disconnect":
                            break
                except (WebSocketDisconnect, websockets.ConnectionClosed, asyncio.CancelledError):
                    pass
                except Exception as e:
                    logger.debug(f"Upstream forward error: {e}")

            async def forward_to_client():
                try:
                    async for msg in upstream_ws:
                        if isinstance(msg, bytes):
                            await client_ws.send_bytes(msg)
                        else:
                            await client_ws.send_text(msg)
                except (WebSocketDisconnect, websockets.ConnectionClosed, asyncio.CancelledError):
                    pass
                except Exception as e:
                    logger.debug(f"Client forward error: {e}")

            await asyncio.gather(forward_to_upstream(), forward_to_client(), return_exceptions=True)
    except Exception as e:
        logger.warning(f"WebSocket 代理连接断开: {e}")
    finally:
        try:
            await client_ws.close()
        except Exception:
            pass

# --- 5. 通用 HTTP 反向代理 (带原生中文 Header 注入与前端 JS 补丁注入) ---
@app.api_route("/{path:path}", methods=["GET", "POST", "PUT", "DELETE", "PATCH", "OPTIONS", "HEAD"])
async def proxy_all(request: Request, path: str):
    target_url = f"{TESLAMATE_UPSTREAM}/{path}"
    if request.url.query:
        target_url += f"?{request.url.query}"

    headers = dict(request.headers)
    headers.pop("host", None)
    headers.pop("content-length", None)
    
    # 强制中文语言协商 Header
    headers["accept-language"] = "zh-Hans,zh-CN;q=0.9,zh;q=0.8,en;q=0.5"
    
    # 注入中文 Cookie
    cookie_str = headers.get("cookie", "")
    if "gettext_locale=" not in cookie_str:
        cookie_str = f"gettext_locale=zh_Hans; {cookie_str}".strip("; ")
        headers["cookie"] = cookie_str

    body = await request.body()

    try:
        async with httpx.AsyncClient(follow_redirects=False, timeout=60.0) as client:
            resp = await client.request(
                method=request.method,
                url=target_url,
                headers=headers,
                content=body
            )

            resp_headers = dict(resp.headers)
            resp_headers.pop("content-encoding", None)
            resp_headers.pop("content-length", None)

            content_type = resp_headers.get("content-type", "")
            
            # HTML 内容注入高德前端补丁脚本与底图替换
            if "text/html" in content_type:
                html_text = resp.text
                
                # 替换 HTML 中出现的 OSM 瓦片与预连接地址
                html_text = html_text.replace(
                    "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
                    "https://webrd01.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x={x}&y={y}&z={z}"
                ).replace(
                    "tile.openstreetmap.org",
                    "webrd01.is.autonavi.com"
                )

                inject_script = '<script src="/__amap_plugin__/patch.js"></script></head>'
                if "</head>" in html_text:
                    html_text = html_text.replace("</head>", inject_script, 1)
                elif "</body>" in html_text:
                    html_text = html_text.replace("</body>", f"{inject_script}</body>", 1)
                return HTMLResponse(content=html_text, status_code=resp.status_code, headers=resp_headers)

            return Response(content=resp.content, status_code=resp.status_code, headers=resp_headers)
    except httpx.ConnectError:
        return HTMLResponse(
            "<h2>🔌 正在等待 TeslaMate 后端就绪，请稍后刷新页面...</h2>",
            status_code=502
        )
    except Exception as e:
        logger.error(f"代理请求异常: {e}")
        return HTMLResponse(f"<h2>代理错误: {str(e)}</h2>", status_code=500)

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=4000)
