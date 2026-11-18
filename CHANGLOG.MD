# TeslaMateZh 4.5.0 变更日志与版本差异说明 (CHANGELOG)

本项目基于官方原版 [TeslaMate v4.5.0](https://github.com/teslamate-org/teslamate/releases/tag/v4.5.0)（Git Commit `83652a68`，2026-11-17 发布）进行深度本土化改造与定制优化，旨在为国内车主提供开箱即用、无偏移、零网络障碍的中文车机数据监控方案。

---

## 〇、v4.5.0 升级说明（2026-11-18）

本次以官方 `v4.4.0 → v4.5.0` 全量源码（341 个文件变更）为上游，通过 git 三方合并把 TeslaMateZh 4.4.0 的全部中文定制迁移到 4.5.0 基线，合并基为官方 `v4.4.0`（`42d187da`）。

| 项目 | 结果 |
| :--- | :--- |
| 上游源码 | 官方 `v4.5.0` 正式版（与 GitHub tag `cdfbb9e8` / commit `83652a68` 完全一致） |
| 官方变更 | 341 个文件全部带入；Grafana `13.3.1`、dashboard `pluginVersion 13.3.0`、Elixir `1.20.4-otp-29`，以及 battery-health / charge-level 的 SQL 修复等 |
| Grafana 仪表盘 | 24 套 JSON 全部可解析；**344 处中文译文 100% 保留**、**188 处官方 4.5.0 改动 100% 带入**、0 处真冲突 |
| 新增文案 | 4.5.0 新增列 `% of Usable (new)` 补译为「占新车可用容量」；无其他新增未翻译文案 |
| 合并冲突 | 共 8 个文件 / 12 个冲突块：高德外链优先保留、时间轴 geo-fence 链接按中文版移除、geocoder 保留高德优先反查并合入官方新增的 Nominatim 限流辅助函数 |
| 中文定制 | GCJ-02 双向纠偏、高德逆地理编码/POI 优选、预约充电状态机、国内镜像源 Dockerfile、NAS 离线部署脚本全部保留 |
| 版本同步 | `VERSION`、`nas_docker-compose.yml`、`load_images.sh/.bat` 同步至 4.5.0；`docker-compose.yml` 使用 `:latest` 无需改动 |

> 构建提示：Grafana 镜像基础版本已随官方升至 `grafana/grafana:13.3.1`；Elixir 构建镜像升至 `elixir:1.20.4-otp-29`。离线镜像包请按新版本号 `teslamate-zh-4.5.0.tar.gz` / `teslamate-grafana-zh-4.5.0.tar.gz` 重新导出。

---

## 历史版本：4.4.0 中文化改造说明

> 以下为 TeslaMateZh 4.4.0 的改造记录，4.5.0 版本完整继承其中全部能力。文中的 `4.4.0` 版本号、镜像包名与升级步骤仅适用于该历史版本，请以本文件开头的 4.5.0 说明为准。

---

## 一、核心特性对比总览 (Feature Comparison)

| 核心维度 | 官方原版 (Upstream v4.4.0) | TeslaMateZh 4.4.0 中文增强版 | 解决痛点与用户价值 |
| :--- | :--- | :--- | :--- |
| **界面语言** | 英文为主（部分德/法/西等多国语言） | **全界面深度汉化 (zh-Hans)** | Web 界面与 Grafana 24 套仪表盘彻底中文呈现，无语言障碍 |
| **地图服务** | OpenStreetMap (OSM) 瓦片 | **高德地图 (AMap) 极速矢量瓦片** | 国内极速访问，解决 OSM 慢、瓦片加载失败和空白问题 |
| **坐标体系** | 原始 WGS-84（国内地图严重偏移） | **WGS-84 ⇌ GCJ-02 双向全链路纠偏** | 彻底解决国内地图由于火星坐标系导致的几百米漂移偏位 |
| **逆地理编码** | OpenStreetMap Nominatim（国内道路信息缺失） | **高德 Web API + 智能 POI 优选算法** | 精准识别小区名、大厦名、商圈，杜绝“无名道路”与英文字串 |
| **POI 解析精度** | 默认选取距离最近物理点（常为公厕/门卫） | **自研权重择优打分机制 (`87c3ea06`)** | 附属设施归零，干线降权，优先锁定主体建筑（商圈/小区） |
| **预约充电逻辑** | 插枪时处于 `Starting` 状态即开启充电进程 | **严格判定 `Charging` 且 `power > 0` (`8c05a1a0`)** | 彻底修复预约充电插枪时刻误建会话导致整段采样缺失、显示为 DC 的 Bug |
| **Grafana 仪表盘**| 官方 24 套英文仪表盘（底层底图为 OSM/Stamen） | **24 套全量汉化 + 高德底图 + 高德 Web 导航外链** | 所有指标、变量、面板与地图直达链接全面国内本土化 |
| **Docker 构建** | 依赖外网 nodesource、Debian 官方源、Hex 官方源 | **内联 `node:22-slim` + 国内中科大/淘宝/又拍云镜像源** | 国内服务器或 NAS 本地极速编译，100% 避免因网络超时构建失败 |
| **NAS 部署生态** | 官方单机通用 Compose | **专属 `nas_docker-compose.yml` + `.tar.gz` 离线脚本** | 适配群晖、威联通、极空间、绿联等 NAS，一键导入离线镜像包 |

---

## 二、架构改造与代码修改详解 (Technical Details)

### 1. 地图渲染与火星坐标（GCJ-02）双向全链路纠偏体系

由于国内法律规范，所有正规公开电子地图（高德、腾讯等）均采用 GCJ-02（火星坐标系），而特斯拉车机通过 GPS/API 上报的原始经纬度为 WGS-84。官方原版直接渲染将导致 300~500 米的严重漂移。本项目建立了涵盖 **前端实时渲染、后端持久化、数据库查询** 的三层立体纠偏体系：

*   **前端双向纠偏算法库** ([`elixir/assets/js/coordtransform.js`](file:///elixir/assets/js/coordtransform.js))：
    *   新增中国国界判定 `out_of_china` 算法。
    *   提供标准的 `wgs84togcj02` 与 `gcj02towgs84` 高精度非线性偏移转换函数。
*   **Leaflet 交互 Hook 拦截与适配** ([`elixir/assets/js/hooks.js`](file:///elixir/assets/js/hooks.js))：
    *   **实时车辆卡片 (`SimpleMap`)**：自动将后端推送的车辆 WGS-84 经纬度转换为 GCJ-02 后再进行 Marker 绘制与居中渲染，保证车辆正确定位在高德道路图层上。
    *   **地理围栏交互 (`Map`)**：在创建/编辑电子围栏时，圆心与边界点由 GCJ-02 双向逆算，确保存入数据库的坐标基准与特斯拉车机判断保持一致。支持高德矢量与高德卫星双底图切换。
*   **后端坐标处理模块** ([`elixir/lib/teslamate/locations/coordinate.ex`](file:///elixir/lib/teslamate/locations/coordinate.ex))：
    *   提供 Elixir 版本的 `Coordinate.wgs84_to_gcj02/2` 与 `Coordinate.gcj02_to_wgs84/2` 转换模块，供服务内部在进行逆地理调用和外链拼接前无损转换。
    *   配套完整单元测试用例 [`elixir/test/teslamate/locations/coordinate_test.exs`](file:///elixir/test/teslamate/locations/coordinate_test.exs)。
*   **默认地图瓦片服务替换** ([`elixir/lib/teslamate_web/components/map_components.ex`](file:///elixir/lib/teslamate_web/components/map_components.ex))：
    *   将原版 `tile.openstreetmap.org` 替换为高德无偏移国内极速瓦片：`https://webrd0{s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}`。
*   **车辆位置外链本土化** ([`elixir/lib/teslamate_web/live/car_live/summary.html.heex`](file:///elixir/lib/teslamate_web/live/car_live/summary.html.heex))：
    *   原版点击车辆位置跳转至 Google Maps；修改后生成带纠偏坐标的高德 Web 标记卡片链接：
        ```elixir
        https://uri.amap.com/marker?position=#{gcj_lng},#{gcj_lat}&name=#{URI.encode_www_form(car_name)}&coordinate=gaode&callnative=0
        ```
*   **PostgreSQL 数据库级纠偏函数** ([`init_gcj02.sql`](file:///init_gcj02.sql))：
    *   在 Postgres 中注册 `wgs84_to_gcj02(lat, lon)` 存储过程，支持直接在 Grafana SQL 查询或分析脚本中秒级生成纠偏后的经纬度。

---

### 2. 高德逆地理编码与智能 POI 优选算法 (`87c3ea06`)

官方原版仅集成国外 OSM Nominatim 服务，国内地理名称解析极不理想。本项目全面重构了地理编码模块 ([`elixir/lib/teslamate/locations/geocoder.ex`](file:///elixir/lib/teslamate/locations/geocoder.ex))，集成高德逆地理 API，并自研了 **POI 智能打分排序算法**：

#### 解决痛点：
当车辆停放于小区内部、商业综合体地下车库或产业园内时，高德 API 默认返回物理直线距离最近的点，经常解析出毫无辨识度的 “XX公厕”、“XX号门卫室”、“停车场收费岗”、“XX路道路中心线” 等杂乱名称。

#### 核心算法逻辑：
1.  **无效/附属设施过滤归零 (Score = 0)**：
    *   对 `门卫`、`岗亭`、`收费处`、`出入口`、`公厕`、`洗手间`、`垃圾站`、`配电房` 等附属设施判定为垃圾 POI，权重打为 0 分排除。
2.  **交通干线/道路名降权 (Score = 20)**：
    *   对于过宽的主干道、高架、立交桥，即使物理距离近也给予较低权重，防止遮蔽真实的建筑物主体。
3.  **核心主体地标高权优先 (Score = 80 ~ 100)**：
    *   针对 `小区`、`家园`、`苑`、`村`、`花园`、`大厦`、`广场`、`购物中心`、`园区` 等主体建筑赋予最高权重。
4.  **距离与权重联合排序**：
    *   根据 `{-score, dist}` 进行元组排序。当高权重主体地标在合理范围（50~100m）内时，算法会智能略过几米处的门卫岗亭，直接将有辨识度的小区或商场名称作为当前停车地址。
5.  **高可用降级机制**：
    *   若未配置高德 Key 或配额用尽，系统自动平滑降级至 OSM 逆地理引擎，保证服务绝不抛异常。

---

### 3. 预约充电（Scheduled Charging）全链路长效机制与防御重构 (`8c05a1a0`, `a360eae1`, `HEAD`)

#### 官方原版与历史缺陷全景复盘：
国内车主普遍设置夜间波谷电价预约充电（如 22:00 开始）。傍晚 18:00 插枪后，官方原版存在双重致命缺陷：
1. **状态机脱节与伪离线补电截断**：
   * 傍晚 18:00 停车熄火后，车机迅速休眠进入离线待机；
   * 22:00 车机按预约唤醒大功率供电，但在状态机离线唤醒分支中，原版检测到续航增加，竟然直接误判定为“离线期间补电”，将 18:00 停车时刻强行作为 `start_date`，并直接调用 `complete_charging_process` 提前截断结案！
   * 导致整段充电进程在半途被强制关闭，后续充饱到 100% 的采样全部成为无主孤儿遗落在 `positions` 表中；
2. **交流慢充相数缺失引发 DC 误判**：
   * 截断会话因没有持续记录 `charges`，或相数字段为 NULL，Grafana 默认回退判定为黄色 **DC（直流快充）**。

#### TeslaMateZh 三位一体长效闭环机制：
1. **防线一：状态机彻底消除误判 ([`vehicle.ex`](file:///elixir/lib/teslamate/vehicles/vehicle.ex))**：
   * **在线充电主动接管**：车机唤醒时若检测到正在充电（`charging_state in ["Starting", "Charging"]` 或 `charger_power > 0`），坚决禁止当作离线补电提前结案！立即超时清理历史驾驶并直接转移至在线充电状态机，保障数百个电压、电流、功率监控点连续采集；
   * **放行预约启动**：只要电网开始注入正功率（`power > 0`），即使车机仍带有 pending 标志，坚决放行进入充电记录，彻底杜绝丢点；
   * **离线补电相数防空**：`put_charge_defaults` 对慢充补齐默认单相，彻底杜绝 Grafana 回退为 DC；
2. **防线二：数据库无人值守自愈触发器 ([`init_gcj02.sql`](file:///init_gcj02.sql))**：
   * 部署升级版 `auto_heal_scheduled_charges()`：引入车速静止（`speed = 0`）与连续大功率（`power <= -2`）约束，100% 过滤行驶动能回收；
   * 部署 `trigger_auto_heal_charging` 触发器：在 `charging_processes` 结案更新时毫秒级自动触发，若发现孤儿充电数据或异常短记录，自动从 `positions` 中回填交流相数并拉齐起止时间与电量，形成免人工干预的坚固兜底；
3. **防线三：Grafana 仪表盘原生防错 ([`charges.json`](file:///grafana/dashboards/charges.json))**：
   * 重构充电类型判定逻辑：即使相数偶发为空，只要平均功率或瞬时功率未超 30 kW，一律识别为绿色 **AC**，彻底杜绝界面误判。

#### 官方原版缺陷深度拆解：
国内车主普遍设置夜间波谷电价预约充电（如 22:00 开始）。当车主傍晚 18:00 插枪后，车机与国标交流桩进行 10~30 秒握手导引。
1. **握手假触发**：官方原版只要捕获到 `charging_state in ["Starting", "Charging"]` 即刻建会话，将插枪时刻强行记为 `start_date: 18:00`；
2. **休眠中断异常**：握手完毕车机断开供电进入休眠（Asleep）等待 22:00，原版收到 Asleep 认为异常中断（`"Vehicle went asleep while charging (?)"`），直接调用 `complete_charging_process` 强制关闭会话；
3. **唤醒脱节采样断流**：22:00 车机真正定时唤醒以 10 kW 充电时，状态机脱节，大功率数据未走充电采集管道，直接被当成普通位置散落写入 `positions` 表，`charges` 表记录全空（0 条）；
4. **DC 误判与电量失真**：由于 `charges` 表为 0 或相数 `charger_phases` 为空，Grafana 无法判定相数，错误回退为 **DC（黄色直流快充）**，且充入电量停在初始微弱值（如 3.8 kWh）。

#### TeslaMateZh 重构与自愈方案：
1. **严格收紧准入门槛 ([`vehicle.ex`](file:///elixir/lib/teslamate/vehicles/vehicle.ex))**：
   * 必须处于 `charging_state == "Charging"` 且 `charger_power > 0`；
   * 显式校验 `scheduled_charging_pending != true`，排除预约等待期的握手自检脉冲；
2. **交流慢充相数自动推断与防 NULL 补全 ([`vehicle.ex`](file:///elixir/lib/teslamate/vehicles/vehicle.ex))**：
   * 针对交流慢充桩（`fast_charger_present != true`），若接口上报 `charger_phases` 为 nil，自动根据电压与国标慢充特征补全相数（1 或 3 相），**彻底杜绝 Grafana 误判为黄色 DC**；
3. **空壳进程自动销毁与清理**：
   * 在 `:charging` 收到 `{:asleep, _}` 时，若检测到该进程采样数为 0，自动将其判定为误触建立的空壳直接调用 `Repo.delete(cproc)` 销毁，绝不残留垃圾记录；
4. **数据库与后端自愈闭环 ([`log.ex`](file:///elixir/lib/teslamate/log.ex) & [`init_gcj02.sql`](file:///init_gcj02.sql))**：
   * 部署 `auto_heal_scheduled_charges()` 存储过程，当会话结案检测到 `charges` 缺失时，自动从 `positions` 中大功率采样流（`power <= -1`）自动回填并校正起止时间与电量。

---

### 4. GrafanaZh 24 套仪表盘全量汉化与高德底图改造

*   **底座升级** ([`grafana/Dockerfile`](file:///grafana/Dockerfile))：
    *   升级至安全修复版 `grafana/grafana:13.2.4`。
    *   设置环境变量 `GF_USERS_DEFAULT_LANGUAGE=zh-Hans`，新登录用户默认使用中文界面。
*   **24 套全量仪表盘中文化与本土化改造**：

| 仪表盘文件 (`grafana/dashboards/`) | 对应仪表盘名称 | 汉化与适配亮点 |
| :--- | :--- | :--- |
| `overview.json` | 综合总览 (Overview) | 汉化所有统计 KPI、车辆状态卡片，支持直达高德 Web |
| `drives.json` | 行驶记录 (Drives) | 起点/终点地址列表汉化，下钻详情跳转，高德外链直达 |
| `drive-details.json` | 行驶详情 (Drive Details) | 轨迹图替换为高德底图，海拔/能耗/车速全中文显示 |
| `drive-stats.json` | 行程统计 (Drive Stats) | 里程、耗电、最高车速、气温统计全中文展示 |
| `charges.json` | 充电记录 (Charges) | 修复预约充电识别，充入电量、持续时长、充电机类型汉化 |
| `charge-details.json` | 充电详情 (Charge Details) | 充电机电压/电流/功率曲线、SOC 阶梯图彻底汉化 |
| `charging-stats.json` | 充电统计分析 (Charging Stats)| 交流/直流比例统计、充电总支出、能耗损失全面汉化 |
| `charge-level.json` | 充电电量分布 (Charge Level) | 电池电量区间分布直方图汉化 |
| `battery-health.json` | 电池健康状况 (Battery Health)| 额定满电续航衰减、电池容量曲线中文指标化 |
| `efficiency.json` | 能效分析 (Efficiency) | 气温与能耗关系图、百公里耗电、速度与能耗模型汉化 |
| `locations.json` | 常用地点 (Locations) | 电子围栏常驻地点停留时长与到访频次统计汉化 |
| `visited.json` | 足迹地图 (Visited) | **4.4.0 新特性**：国家/省份/城市驻留分析，替换高德底图 |
| `timeline.json` | 车辆活动时间轴 (Timeline) | 驾驶/充电/睡眠/哨兵状态甘特图深度中文化；**智能合并行程**（行驶途中短暂挂 P 档停歇 ≤ 3 分钟自动合并为连续行程，并自动过滤 < 3 分钟的伪停车条目） |
| `trip.json` | 旅途记录 (Trip) | 长途自驾路段划分、耗电估算、分段轨迹汉化 |
| `states.json` | 状态分布 (States) | 驻车休眠率、在线率、哨兵耗时饼图汉化 |
| `temperatures.json` | 内外温度统计 (Temperatures) | **4.4.0 新特性**：温度均值统计，车内/车外曲线汉化 |
| `vampire-drain.json` | 驻车吸血鬼掉电 (Vampire Drain)| 哨兵模式耗电、长时静置待机损耗中文指标化 |
| `mileage.json` | 里程分析 (Mileage) | 月度/季度行驶里程增长柱状图汉化 |
| `statistics.json` | 数据总览 (Statistics) | 全生命周期总行驶里程、总充电量、总电费统计汉化 |
| `updates.json` | 车机软件更新历史 (Updates) | 车机固件版本迭代历史、推送耗时记录汉化 |
| `projected-range.json` | 预估续航 (Projected Range) | 真实驾驶工况推算续航与表显续航对照图汉化 |
| `database-info.json` | 数据库信息 (Database Info) | 表体积、索引占用、数据条数系统信息汉化 |
| `reports/dutch-tax.json` | 出行税务报表 (Tax Report) | 商务/私人里程划分报表汉化 |
| `internal/home.json` | 导航主页 (Home) | 仪表盘快速跳转卡片全部中文展示 |

*   **4.4.0 原生字段同步更新**：
    *   全面适配了 4.4.0 引入的交流输入（AC Input）电压与电流指标，在直流快充时自动隐藏冗余参数，图表更规范美观。

---

### 5. Docker 镜像构建加速与 NAS 离线部署生态

*   **Dockerfile 阶段构建优化** ([`Dockerfile`](file:///Dockerfile))：
    *   原版在构建 Node 静态资源时调用外网 `nodesource.com` 脚本，国内环境频繁遭遇 TLS 握手失败；改造版直接使用官方 `node:22-slim` 作为构建底座。
    *   Debian 软件源全量替换为 **中国科学技术大学开源镜像源 (mirrors.ustc.edu.cn)**。
    *   Node 包管理器替换为 **npmmirror (registry.npmmirror.com)**。
    *   Elixir Hex / Rebar 替换为 **又拍云加速源 (hexpm.upyun.com)**。
    *   增加 `sed -i 's/\r$//' /entrypoint.sh`，彻底杜绝 Windows 与 Linux 换行符（CRLF 导致的 `/bin/sh^M: bad interpreter`）报错。
*   **NAS 部署生态支持**：
    *   新增 [`nas_docker-compose.yml`](file:///nas_docker-compose.yml)：针对群晖 (Synology)、威联通 (QNAP)、绿联 (UGreen)、极空间 (Zima/ZSpace) 等 NAS 进行了目录映射简化，去除了冗余环境变量依赖。
    *   新增离线部署脚本 [`load_images.bat`](file:///load_images.bat)（Windows 一键导入）与 [`load_images.sh`](file:///load_images.sh)（Linux/NAS 一键导入），自动检测并导入 `.tar.gz` 格式的压缩镜像包。

---

## 三、代码修改文件清单 (File Modification Matrix)

本次版本（对比官方 `v4.4.0`）共涉及 **48 个文件**的增删改造（+1,812 行，-1,387 行）：

### 1. 核心业务与地图纠偏 (Elixir / Web)
- `elixir/lib/teslamate/locations/coordinate.ex`: **[新增]** 后端 WGS-84 ⇌ GCJ-02 双向纠偏模块。
- `elixir/test/teslamate/locations/coordinate_test.exs`: **[新增]** 坐标纠偏算法单元测试。
- `elixir/lib/teslamate/locations/geocoder.ex`: **[修改]** 集成高德 API 与智能 POI 优选权重排序算法。
- `elixir/lib/teslamate/vehicles/vehicle.ex`: **[修改]** 预约充电会话开启判定条件收紧修复。
- `elixir/lib/teslamate_web/components/map_components.ex`: **[修改]** 地图底图瓦片切为高德。
- `elixir/lib/teslamate_web/live/car_live/summary.html.heex`: **[修改]** 车辆实时卡片跳转外链改为高德。
- `elixir/assets/js/coordtransform.js`: **[新增]** 前端 JavaScript 坐标纠偏核心算法。
- `elixir/assets/js/hooks.js`: **[修改]** LiveView Leaflet Hook 拦截，注入动态纠偏与双图层切换。
- `elixir/config/config.exs` & `runtime.exs`: **[修改]** 默认语言设置为 `zh_Hans`。
- `elixir/priv/gettext/zh_Hans/LC_MESSAGES/default.po`: **[修改]** 补齐与校准全界面中文翻译。

### 2. Grafana 仪表盘与可视化 (25 个文件)
- `grafana/Dockerfile`: **[修改]** 基础镜像锁定 `13.2.4`，强制全局中文语言。
- `grafana/dashboards/*.json` (共 24 个文件): **[修改]** 全量中文化翻译、Geomap 底图配置切换为高德瓦片、外链生成逻辑本土化。

### 3. 构建配置与数据库扩展
- `Dockerfile`: **[修改]** 采用多阶段加速构建与中科大/淘宝镜像源。
- `init_gcj02.sql`: **[新增]** PostgreSQL 数据库层 WGS-84 转 GCJ-02 函数。
- `mosquitto.conf`: **[新增]** MQTT 兼容连接配置文件。
- `docker-compose.yml` & `nas_docker-compose.yml`: **[新增/修改]** 本地调试与 NAS 部署编排配置。
- `load_images.bat` & `load_images.sh`: **[新增]** 跨平台离线镜像一键导入脚本。
- `NAS_DEPLOY_GUIDE.md`: **[新增]** NAS 离线部署实战指南。
- `VERSION`: **[修改]** 标定为 `4.4.0`。

---

## 四、升级指南与注意事项 (Upgrade Guide)

### 从旧版 TeslaMateZh 4.3.0 升级
1. 停止当前运行容器：
   ```bash
   docker compose down
   ```
2. 导入新版 `4.4.0` 离线镜像包（或拉取最新编译的镜像）：
   ```bash
   # Windows
   load_images.bat
   # Linux / NAS
   bash load_images.sh
   ```
3. 启动并自动执行数据库迁移：
   ```bash
   docker compose up -d
   ```
4. 数据库升级完全平滑，无须清空数据，历史行驶和充电数据完整保留。

> [!TIP]
> 针对历史已记录的预约充电异常条目（如 0 采样点被识别为 DC 的记录），可通过执行数据库修复脚本，从 `positions` 表中提取对应时段的电流、电压采样点进行无缝回填，即可自动修复为 AC 并恢复完整的功率曲线。
