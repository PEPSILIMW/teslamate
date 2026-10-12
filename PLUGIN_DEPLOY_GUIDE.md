# TeslaMate 中文高德地图插件版 (Docker 部署指南)

本方案采用 **独立微服务插件架构 (`teslamate-zh-plugin`)**：
* ✅ **TeslaMate 与 Grafana 保持 100% 官方原版**（`teslamate/teslamate:latest`、`teslamate/grafana:latest`）。
* ✅ **随时无痛升级**：后续官方发布新版本，直接 `docker compose pull` 即可升级，无需重新编译源码！
* ✅ **新版本自动检测与提示**：插件自动对比本机运行的 TeslaMate 与 GitHub 官方最新发布版本，有更新时在页面**版本栏**、**顶部导航栏**和**横幅**醒目提示并附带更新日志直达链接！
* ✅ **完全汉化 + 高德地图**：由插件在流量入口处自动完成页面汉化注入、高德底图替换、实时 WGS84 纠偏到火星坐标 (GCJ-02)，并向 Grafana 自动挂载 24 套中文高德仪表盘。
* ✅ **完美适配 J4125 等 x86_64 / amd64 架构 NAS**（群晖 Synology、威联通 QNAP、绿联、极空间、Unraid、飞牛 fnOS 等）。

---

## 一、文件清单

在你的目录中包含以下关键文件：
1. `teslamate-zh-plugin.tar`：中文高德插件 Docker 镜像包（仅约 100MB）。
2. `docker-compose-plugin.yml`：Docker Compose 编排配置文件。

---

## 二、部署步骤

### 第一步：将文件上传至 NAS
在 NAS 上创建一个专属文件夹（例如 `/docker/teslamate` 或 `/volume1/docker/teslamate`），将 `teslamate-zh-plugin.tar` 和 `docker-compose-plugin.yml` 上传至该目录。

### 第二步：导入插件镜像
SSH 登录 NAS 或在 NAS Docker 终端中进入该目录，运行：
```bash
docker load -i teslamate-zh-plugin.tar
```
> 验证导入成功：运行 `docker images`，会看到 `teslamate-zh-plugin:latest`。

### 第三步：配置 `docker-compose-plugin.yml`
使用文本编辑器（或 NAS Docker 管理套件）打开 `docker-compose-plugin.yml`：
1. **`ENCRYPTION_KEY`**：设置一段随机字符串（用于加密保存你的 Tesla 凭据）。
2. **`DATABASE_PASS` / `POSTGRES_PASSWORD`**：设置数据库密码（两处需保持一致，如 `MySecurePass2026`）。
3. **`AMAP_KEY`**（可选但强烈建议）：
   - 前往 [高德开放平台](https://console.amap.com) 免费注册开发者。
   - 创建应用并添加 Key，服务平台选择 **“Web服务”**。
   - 将 Key 填入 `AMAP_KEY` 环境变量中，即可启用高德逆地理编码（解析精准中文路名/地名）。

### 第四步：启动容器
在终端中执行：
```bash
docker compose -f docker-compose-plugin.yml up -d
```
Docker 会自动从 Docker Hub 拉取官方镜像（`teslamate:latest`、`grafana:latest`、`postgres:18-trixie`、`eclipse-mosquitto:2`），并启动所有 5 个容器。

---

## 三、访问与使用

* **TeslaMate 汉化控制台**：`http://<NAS_IP>:4000`
  - 进入设置页面完成 Tesla 账户授权登录。
  - 地图已自动切换为高德地图，轨迹点已做坐标纠偏，无偏移。
* **Grafana 汉化数据大屏**：`http://<NAS_IP>:3000`
  - 默认用户名：`admin`，默认密码：`admin`（首次登录提示修改）。
  - 内置 24 套已全部汉化并修正高德地图底图的仪表盘（包含：行车记录、充电详情、电池健康衰减、效率统计、访问地点等）。

---

## 四、后续升级官方版本
当 TeslaMate 或 Grafana 官方发布新版时，升级极为简单，只需一行命令：
```bash
docker compose -f docker-compose-plugin.yml pull teslamate grafana
docker compose -f docker-compose-plugin.yml up -d
```
所有汉化与高德纠偏依然由插件自动生效！
