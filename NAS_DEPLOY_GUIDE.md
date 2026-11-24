# TeslaMate 中文高德地图修正版 - NAS 部署指南 (Intel J4125 / x86_64)

本部署包专为 **Intel J4125（x86_64 / amd64）** 芯片的 NAS 设备（群晖 Synology、威联通 QNAP、绿联 UGOS、极空间 ZOS、Unraid 或 Linux 服务器）制作，已包含全部修改好的离线镜像，无需在 NAS 上联网编译！

---

## 📦 部署包文件清单

- **`teslamate-nas-images.tar`**：离线镜像包（包含 `teslamate-zh:4.5.0`、`teslamate-grafana-zh:4.5.0`、`postgres:18-trixie`、`eclipse-mosquitto:2` 共 4 个镜像）。升级时使用包含本次数据库迁移的新版镜像包。
- **`nas_docker-compose.yml`**：NAS 专用 Docker Compose 配置文件（已适配本地存储目录）。
- **`mosquitto.conf`**：与 Compose 文件放在同一目录。
- **`load_images.sh`**：NAS Linux 终端一键导入镜像脚本。
- **`load_images.bat`**：Windows 环境一键导入脚本。

---

## 🚀 部署步骤

### 步骤一：上传文件至 NAS
1. 在 NAS 的 Docker 共享文件夹（例如 `/docker/teslamate` 或 `/volume1/docker/teslamate`）下新建文件夹 `teslamate`。
2. 将以下文件上传至该文件夹：
   - `teslamate-nas-images.tar`
   - `nas_docker-compose.yml`
   - `mosquitto.conf`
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
用文本编辑器打开 `nas_docker-compose.yml`：
- `AMAP_KEY`：填入在高德开放平台申请的 **Web服务** Key（用于高精度国内详细地址逆地理编码）。
- `ENCRYPTION_KEY`：用于加密 Tesla Token，建议修改为一段自定义随机字符。
- `DATABASE_PASS`：数据库密码（默认 `password123`，如修改请确保 `teslamate`、`database`、`grafana` 三处一致）。

### 步骤四：一键启动
在终端中执行：
```bash
docker compose -f nas_docker-compose.yml up -d
```
或直接在群晖 Container Manager 的「项目（Compose）」中选择上传的 `nas_docker-compose.yml` 点击「构建/启动」。TeslaMate 首次启动会通过数据库迁移安装 Grafana 所需的高德坐标函数。

### 升级旧版 NAS 部署

PostgreSQL 18 默认把数据库文件写到容器内的 `/var/lib/postgresql/18/docker`。旧版 Compose 只绑定了 `/var/lib/postgresql/data`，实际数据可能位于匿名卷中。替换 Compose 或重建数据库容器之前，先从正在使用的数据库导出数据。下面的命令使用默认容器名、数据库名及用户。如已修改，请用当前配置替换。

```bash
docker stop teslamate
docker exec teslamate_db pg_dump -U teslamate --format=custom --no-owner teslamate > teslamate-before-upgrade.dump
docker exec -i teslamate_db pg_restore --list < teslamate-before-upgrade.dump
```

保留备份和旧卷。使用更新后的 Compose 仅启动数据库，等 `pg_isready` 返回可连接后，将备份恢复到新挂载目录中的空数据库。恢复成功后再启动 TeslaMate 和 Grafana。

```bash
docker compose -f nas_docker-compose.yml up -d database
docker exec teslamate_db pg_isready -U teslamate -d teslamate
docker exec -i teslamate_db pg_restore -U teslamate -d teslamate --no-owner --exit-on-error --single-transaction < teslamate-before-upgrade.dump
docker compose -f nas_docker-compose.yml up -d
```

### TeslaPad 等局域网 MQTT 客户端

默认 MQTT 仅可从 Compose 网络内访问。需要局域网连接时，在 `mosquitto.conf` 中设置 `allow_anonymous false`，挂载由 `mosquitto_passwd` 生成的密码文件并配置 `password_file`。为 TeslaMate 设置 `MQTT_USERNAME` 和 `MQTT_PASSWORD`，为外部客户端配置订阅账号及主题 ACL。然后在 `mosquitto` 的 `ports` 下按需发布端口，并绑定到 NAS 的局域网 IP。TCP 使用 `1883`，WebSocket 使用 `9002`。

---

## 🌐 访问服务

- **TeslaMate 中文后台**：`http://NAS_IP:4000`
- **Grafana 24 套中文仪表盘**：`http://NAS_IP:3000`
  - 默认账号：`admin`
  - 默认密码：`admin`
