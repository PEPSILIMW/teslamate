# TeslaMate 中文高德地图修正版 - NAS 部署指南 (Intel J4125 / x86_64)

本部署包专为 **Intel J4125（x86_64 / amd64）** 芯片的 NAS 设备（群晖 Synology、威联通 QNAP、绿联 UGOS、极空间 ZOS、Unraid 或 Linux 服务器）制作，已包含全部修改好的离线镜像，无需在 NAS 上联网编译！

---

## 📦 部署包文件清单

- **`teslamate-nas-images.tar`**：离线镜像包（包含 `teslamate-zh:latest`、`teslamate-grafana-zh:latest`、`postgres:18-trixie`、`eclipse-mosquitto:2` 共 4 个镜像）。
- **`nas_docker-compose.yml`**：NAS 专用 Docker Compose 配置文件（已适配本地存储目录）。
- **`load_images.sh`**：NAS Linux 终端一键导入镜像脚本。
- **`load_images.bat`**：Windows 环境一键导入脚本。

---

## 🚀 部署步骤

### 步骤一：上传文件至 NAS
1. 在 NAS 的 Docker 共享文件夹（例如 `/docker/teslamate` 或 `/volume1/docker/teslamate`）下新建文件夹 `teslamate`。
2. 将以下文件上传至该文件夹：
   - `teslamate-nas-images.tar`
   - `nas_docker-compose.yml`（可直接重命名为 `docker-compose.yml`）
   - `load_images.sh`

### 步骤二：导入离线镜像
通过 SSH 登录 NAS（或在 NAS 的 Web 终端中）进入该目录并执行：
```bash
cd /volume1/docker/teslamate   # 根据实际路径调整
chmod +x load_images.sh
./load_images.sh
```
> 亦可直接在 NAS 图形界面（如群晖 Container Manager -> 映像 -> 新增 -> 从文件添加）直接选中 `teslamate-nas-images.tar` 导入。

### 步骤三：修改配置文件（可选高德 Key）
用文本编辑器打开 `docker-compose.yml`：
- `AMAP_KEY`：填入在高德开放平台申请的 **Web服务** Key（用于高精度国内详细地址逆地理编码）。
- `ENCRYPTION_KEY`：用于加密 Tesla Token，建议修改为一段自定义随机字符。
- `DATABASE_PASS`：数据库密码（默认 `password123`，如修改请确保 `teslamate`、`database`、`grafana` 三处一致）。

### 步骤四：一键启动
在终端中执行：
```bash
docker compose -f nas_docker-compose.yml up -d
```
或直接在群晖 Container Manager 的「项目（Compose）」中选择上传的 `docker-compose.yml` 点击「构建/启动」。

---

## 🌐 访问服务

- **TeslaMate 中文后台**：`http://NAS_IP:4000`
- **Grafana 24 套中文仪表盘**：`http://NAS_IP:3000`
  - 默认账号：`admin`
  - 默认密码：`admin`
