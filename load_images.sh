#!/bin/bash
echo "================================================="
echo "  正在导入 TeslaMate 中文高德版镜像 (Intel x86_64)..."
echo "================================================="

if [ -f "teslamate-nas-images.tar.gz" ]; then
    echo "📦 正在导入合集镜像包 teslamate-nas-images.tar.gz ..."
    docker load -i teslamate-nas-images.tar.gz
elif [ -f "teslamate-nas-images.tar" ]; then
    echo "📦 正在导入合集镜像包 teslamate-nas-images.tar ..."
    docker load -i teslamate-nas-images.tar
else
    for img in teslamate-zh-4.4.0.tar.gz teslamate-zh.tar teslamate-grafana-zh-4.4.0.tar.gz teslamate-grafana-zh.tar postgres-18-trixie.tar.gz postgres-18-trixie.tar eclipse-mosquitto-2.tar.gz eclipse-mosquitto-2.tar; do
        if [ -f "$img" ]; then
            echo "📦 正在导入 $img ..."
            docker load -i "$img"
        fi
    done
fi

echo ""
echo "✅ 镜像导入完成！当前可用镜像如下："
docker images | grep -E "teslamate-zh|teslamate-grafana-zh|postgres|eclipse-mosquitto"
