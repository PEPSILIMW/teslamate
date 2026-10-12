/**
 * TeslaMate 中文高德地图增强补丁 (teslamate-zh-plugin)
 * 功能：
 * 1. 瓦片自动重定向为高德地图 (webrd01.is.autonavi.com)
 * 2. 车辆实时 GPS 原始坐标自动纠偏为火星坐标系 (WGS84 -> GCJ-02)
 * 3. 替换外链为高德地图网页版搜索标注
 * 4. 自动修复 Grafana 导航跳转链接
 */
(function () {
  'use strict';

  // --- 1. 坐标转换算法 (WGS84 -> GCJ-02) ---
  const a = 6378245.0;
  const ee = 0.00669342162296594323;
  const PI = Math.PI;

  function outOfChina(lat, lng) {
    if (lng < 72.004 || lng > 137.8347) return true;
    if (lat < 0.8293 || lat > 55.8271) return true;
    return false;
  }

  function transformLat(x, y) {
    let ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * Math.sqrt(Math.abs(x));
    ret += ((20.0 * Math.sin(6.0 * x * PI) + 20.0 * Math.sin(2.0 * x * PI)) * 2.0) / 3.0;
    ret += ((20.0 * Math.sin(y * PI) + 40.0 * Math.sin((y / 3.0) * PI)) * 2.0) / 3.0;
    ret += ((160.0 * Math.sin((y / 12.0) * PI) + 320 * Math.sin((y * PI) / 30.0)) * 2.0) / 3.0;
    return ret;
  }

  function transformLng(x, y) {
    let ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * Math.sqrt(Math.abs(x));
    ret += ((20.0 * Math.sin(6.0 * x * PI) + 20.0 * Math.sin(2.0 * x * PI)) * 2.0) / 3.0;
    ret += ((20.0 * Math.sin(x * PI) + 40.0 * Math.sin((x / 3.0) * PI)) * 2.0) / 3.0;
    ret += ((150.0 * Math.sin((x / 12.0) * PI) + 300.0 * Math.sin((x / 30.0) * PI)) * 2.0) / 3.0;
    return ret;
  }

  function wgs84togcj02(lat, lng) {
    lat = Number(lat);
    lng = Number(lng);
    if (isNaN(lat) || isNaN(lng) || outOfChina(lat, lng)) return [lat, lng];
    let dlat = transformLat(lng - 105.0, lat - 35.0);
    let dlng = transformLng(lng - 105.0, lat - 35.0);
    const radlat = (lat / 180.0) * PI;
    let magic = Math.sin(radlat);
    magic = 1 - ee * magic * magic;
    const sqrtmagic = Math.sqrt(magic);
    dlat = (dlat * 180.0) / (((a * (1 - ee)) / (magic * sqrtmagic)) * PI);
    dlng = (dlng * 180.0) / ((a / sqrtmagic) * Math.cos(radlat) * PI);
    return [lat + dlat, lng + dlng];
  }

  // --- 2. 瓦片请求劫持：自动重定向到高德地图 ---
  const origSrcDesc = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, 'src');
  if (origSrcDesc && origSrcDesc.set) {
    Object.defineProperty(HTMLImageElement.prototype, 'src', {
      set: function (url) {
        if (typeof url === 'string' && (url.includes('openstreetmap.org') || url.includes('/osm/'))) {
          const match = url.match(/\/(\d+)\/(\d+)\/(\d+)\.png/);
          if (match) {
            const z = match[1], x = match[2], y = match[3];
            const s = (parseInt(x) + parseInt(y)) % 4 + 1;
            url = `https://webrd0${s}.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x=${x}&y=${y}&z=${z}`;
          }
        }
        return origSrcDesc.set.call(this, url);
      },
      get: function () {
        return origSrcDesc.get.call(this);
      }
    });
  }

  // --- 3. 坐标自动纠偏：车辆实时定位坐标拦截 ---
  const origValDesc = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
  if (origValDesc && origValDesc.get) {
    Object.defineProperty(HTMLInputElement.prototype, 'value', {
      get: function () {
        const val = origValDesc.get.call(this);
        if (this.id && this.id.startsWith('position_') && typeof val === 'string' && val.includes(',')) {
          const parts = val.split(',');
          if (parts.length >= 2) {
            const lat = parseFloat(parts[0]);
            const lng = parseFloat(parts[1]);
            if (!isNaN(lat) && !isNaN(lng) && !outOfChina(lat, lng)) {
              const [glat, glng] = wgs84togcj02(lat, lng);
              const heading = parts[2] !== undefined ? parts[2] : '';
              return `${glat},${glng},${heading}`;
            }
          }
        }
        return val;
      },
      set: function (newVal) {
        return origValDesc.set.call(this, newVal);
      }
    });
  }

  // --- 4. 修正外部地图链接与 Grafana 导航链接 ---
  function fixLinks() {
    // 替换地图链接为高德网页版
    document.querySelectorAll('a[href*="google.com/maps"], a[href*="openstreetmap.org"]').forEach(link => {
      const href = link.getAttribute('href');
      let lat = null, lng = null;

      const gMatch = href.match(/q=([-\d.]+),([-\d.]+)/);
      if (gMatch) {
        lat = parseFloat(gMatch[1]);
        lng = parseFloat(gMatch[2]);
      } else {
        const osmMatch = href.match(/mlat=([-\d.]+)&mlon=([-\d.]+)/);
        if (osmMatch) {
          lat = parseFloat(osmMatch[1]);
          lng = parseFloat(osmMatch[2]);
        }
      }

      if (lat !== null && lng !== null) {
        const [glat, glng] = wgs84togcj02(lat, lng);
        const isMobile = /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent);
        const amapUrl = isMobile
          ? `https://uri.amap.com/marker?position=${glng.toFixed(6)},${glat.toFixed(6)}&name=${encodeURIComponent('车辆位置')}&coordinate=gaode&callnative=0`
          : `https://www.amap.com/search?query=${glat.toFixed(6)},${glng.toFixed(6)}`;

        link.setAttribute('href', amapUrl);
        link.setAttribute('target', '_blank');
        link.setAttribute('rel', 'noopener noreferrer');
        link.setAttribute('data-tooltip', '在高德地图中查看位置');
        link.setAttribute('title', '在高德地图中查看位置');
      }
    });

    // 自动修正顶部导航栏中的 Grafana 仪表盘跳转链接
    const currentHost = window.location.hostname;
    document.querySelectorAll("a[href*='/d/'], a.navbar-item[data-uid]").forEach(link => {
      const href = link.getAttribute('href');
      if (href) {
        if (href.includes('grafana:3000') || href.includes('localhost:3000') || href.startsWith('/d/')) {
          const uidMatch = href.match(/\/d\/([a-zA-Z0-9_-]+)/);
          if (uidMatch) {
            link.setAttribute('href', `${window.location.protocol}//${currentHost}:3000/d/${uidMatch[1]}`);
          }
        }
      }
    });
  }

  // --- 5. 事件安全绑定 ---
  document.addEventListener('DOMContentLoaded', fixLinks);
  window.addEventListener('load', fixLinks);
  window.addEventListener('phx:page-loading-stop', fixLinks);
})();
