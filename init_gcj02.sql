-- ==============================================================================
-- TeslaMate PostgreSQL 坐标纠偏扩展函数 (WGS-84 -> GCJ-02 火星坐标)
-- 用于 Grafana 仪表盘地图精确定位，纠正国内地图 500 米偏差
-- ==============================================================================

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
