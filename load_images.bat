@echo off
chcp 65001 >nul
echo =================================================
echo   正在导入 TeslaMate 中文高德版镜像 (Intel x86_64)...
echo =================================================

if exist teslamate-nas-images.tar.gz (
    echo 📦 正在导入合集镜像包 teslamate-nas-images.tar.gz ...
    docker load -i teslamate-nas-images.tar.gz
) else if exist teslamate-nas-images.tar (
    echo 📦 正在导入合集镜像包 teslamate-nas-images.tar ...
    docker load -i teslamate-nas-images.tar
) else (
    if exist teslamate-zh-4.5.0.tar.gz (
        echo 📦 正在导入 teslamate-zh-4.5.0.tar.gz ...
        docker load -i teslamate-zh-4.5.0.tar.gz
    ) else if exist teslamate-zh.tar (
        echo 📦 正在导入 teslamate-zh.tar ...
        docker load -i teslamate-zh.tar
    )
    if exist teslamate-grafana-zh-4.5.0.tar.gz (
        echo 📦 正在导入 teslamate-grafana-zh-4.5.0.tar.gz ...
        docker load -i teslamate-grafana-zh-4.5.0.tar.gz
    ) else if exist teslamate-grafana-zh.tar (
        echo 📦 正在导入 teslamate-grafana-zh.tar ...
        docker load -i teslamate-grafana-zh.tar
    )
    if exist postgres-18-trixie.tar.gz (
        echo 📦 正在导入 postgres-18-trixie.tar.gz ...
        docker load -i postgres-18-trixie.tar.gz
    ) else if exist postgres-18-trixie.tar (
        echo 📦 正在导入 postgres-18-trixie.tar ...
        docker load -i postgres-18-trixie.tar
    )
    if exist eclipse-mosquitto-2.tar.gz (
        echo 📦 正在导入 eclipse-mosquitto-2.tar.gz ...
        docker load -i eclipse-mosquitto-2.tar.gz
    ) else if exist eclipse-mosquitto-2.tar (
        echo 📦 正在导入 eclipse-mosquitto-2.tar ...
        docker load -i eclipse-mosquitto-2.tar
    )
)

echo.
echo ✅ 镜像导入完成！
pause
