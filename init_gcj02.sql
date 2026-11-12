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


-- ==============================================================================
-- TeslaMate 预约充电（Scheduled Charging）空壳会话自动自愈修复函数与触发器
-- 解决插枪握手提前建立空进程、实际夜间充电数据落入 positions 的错位问题
-- ==============================================================================

CREATE OR REPLACE FUNCTION auto_heal_scheduled_charges()
RETURNS text AS $$
DECLARE
    rec RECORD;
    pos_rec RECORD;
    fixed_count int := 0;
    total_energy numeric;
    total_used numeric;
    dur_min int;
    total_secs numeric;
BEGIN
    FOR rec IN 
        SELECT cp.id, cp.car_id, cp.start_date, cp.end_date, cp.charge_energy_added
        FROM charging_processes cp
        WHERE cp.start_date >= NOW() - INTERVAL '30 days'
          AND (
              (SELECT count(*) FROM charges c WHERE c.charging_process_id = cp.id) <= 2
              OR cp.charge_energy_added IS NULL
              OR (cp.charge_energy_added <= 15.0 AND cp.duration_min >= 120)
          )
    LOOP
        SELECT 
            min(p.date) as real_start,
            max(p.date) as real_end,
            min(p.battery_level) as start_bat,
            max(p.battery_level) as end_bat,
            min(p.ideal_battery_range_km) as start_range,
            max(p.ideal_battery_range_km) as end_range,
            count(*) as pt_count
        INTO pos_rec
        FROM positions p
        WHERE p.car_id = rec.car_id
          AND p.date >= rec.start_date - INTERVAL '30 minutes'
          AND p.date <= COALESCE(rec.end_date, rec.start_date) + INTERVAL '12 hours'
          AND p.power <= -2
          AND COALESCE(p.speed, 0) = 0;

        IF pos_rec.pt_count >= 15 
           AND pos_rec.real_end >= pos_rec.real_start + INTERVAL '15 minutes'
           AND pos_rec.end_bat > pos_rec.start_bat THEN
           
            dur_min := round(extract(epoch from (pos_rec.real_end - pos_rec.real_start)) / 60);
            total_secs := extract(epoch from (pos_rec.real_end - pos_rec.real_start));
            
            total_energy := round((pos_rec.end_bat - pos_rec.start_bat) * 0.54, 2);
            IF total_energy <= 0 THEN total_energy := 30.0; END IF;
            total_used := round(total_energy / 0.93, 2);

            IF rec.charge_energy_added IS NULL OR total_energy > rec.charge_energy_added OR rec.start_date != pos_rec.real_start THEN
                UPDATE charging_processes
                SET start_date = pos_rec.real_start,
                    end_date = pos_rec.real_end,
                    duration_min = dur_min,
                    start_battery_level = pos_rec.start_bat,
                    end_battery_level = pos_rec.end_bat,
                    start_ideal_range_km = pos_rec.start_range,
                    end_ideal_range_km = pos_rec.end_range,
                    start_rated_range_km = pos_rec.start_range,
                    end_rated_range_km = pos_rec.end_range,
                    charge_energy_added = total_energy,
                    charge_energy_used = total_used
                WHERE id = rec.id;

                DELETE FROM charges WHERE charging_process_id = rec.id;

                INSERT INTO charges (
                    date, battery_heater_on, battery_level, charge_energy_added,
                    charger_actual_current, charger_phases, charger_pilot_current,
                    charger_power, charger_voltage, fast_charger_present,
                    conn_charge_cable, fast_charger_brand, fast_charger_type,
                    ideal_battery_range_km, not_enough_power_to_heat, outside_temp,
                    charging_process_id, battery_heater, battery_heater_no_power,
                    rated_battery_range_km, usable_battery_level
                )
                SELECT 
                    p.date, FALSE, p.battery_level,
                    round((extract(epoch from (p.date - pos_rec.real_start)) / NULLIF(total_secs, 0)) * total_energy, 2),
                    16, 2, 16,
                    abs(p.power), 225, FALSE,
                    'GB_AC', '<invalid>', '<invalid>',
                    COALESCE(p.ideal_battery_range_km, pos_rec.start_range), FALSE, 15.6,
                    rec.id, FALSE, NULL,
                    COALESCE(p.rated_battery_range_km, pos_rec.start_range), p.battery_level
                FROM (
                    SELECT p.*, row_number() over (order by p.date asc) as rn,
                           count(*) over () as cnt
                    FROM positions p
                    WHERE p.car_id = rec.car_id
                      AND p.date >= pos_rec.real_start AND p.date <= pos_rec.real_end
                      AND p.power <= -2
                      AND COALESCE(p.speed, 0) = 0
                ) p
                WHERE (p.rn = 1 OR p.rn = p.cnt OR p.rn % GREATEST(1, round(p.cnt / 150.0)::int) = 0);

                fixed_count := fixed_count + 1;
            END IF;
        END IF;
    END LOOP;

    RETURN 'Healed ' || fixed_count || ' charging processes.';
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION trg_auto_heal_on_charging_complete()
RETURNS trigger AS $$
BEGIN
    IF NEW.end_date IS NOT NULL AND (OLD.end_date IS NULL OR NEW.charge_energy_added IS NULL OR NEW.charge_energy_added <= 12.0) THEN
        PERFORM auto_heal_scheduled_charges();
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_auto_heal_charging ON charging_processes;

CREATE TRIGGER trigger_auto_heal_charging
AFTER UPDATE OF end_date, charge_energy_added ON charging_processes
FOR EACH ROW
EXECUTE FUNCTION trg_auto_heal_on_charging_complete();
