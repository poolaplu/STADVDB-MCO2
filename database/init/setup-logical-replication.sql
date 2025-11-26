-- ============================================
-- LOGICAL REPLICATION SETUP
-- Connect Reports DB to Primary DB
-- ============================================

-- Wait a bit for primary to be fully ready
SELECT pg_sleep(5);

-- Create foreign data wrapper connection to primary
CREATE EXTENSION IF NOT EXISTS postgres_fdw;

-- Create server connection to primary database
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_foreign_server WHERE srvname = 'primary_server') THEN
        CREATE SERVER primary_server
        FOREIGN DATA WRAPPER postgres_fdw
        OPTIONS (host 'postgres-primary', port '5432', dbname 'flight_booking');
    END IF;
END $$;

-- Create user mapping
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_user_mappings 
        WHERE srvname = 'primary_server' AND usename = 'admin'
    ) THEN
        CREATE USER MAPPING FOR admin
        SERVER primary_server
        OPTIONS (user 'admin', password 'admin123');
    END IF;
END $$;

-- Import foreign schema for reading data
IMPORT FOREIGN SCHEMA public
LIMIT TO (bookings, flight_instances, flights, airlines, routes, customers)
FROM SERVER primary_server
INTO public;

-- ============================================
-- TRIGGER FUNCTION: Sync Bookings to Reports DB
-- This will be called from Primary DB
-- ============================================

CREATE OR REPLACE FUNCTION sync_booking_to_reports()
RETURNS TRIGGER AS $$
BEGIN
    -- Insert or update booking in reports database
    INSERT INTO fact_bookings (
        booking_id,
        booking_date_key,
        flight_date_key,
        booking_status,
        booking_price,
        days_before_departure,
        customer_id,
        flight_id,
        flight_number,
        flight_class,
        airline_id,
        airline_name,
        route_id,
        origin_city,
        destination_city,
        booked_at,
        flight_date,
        is_cancelled,
        revenue
    )
    SELECT 
        NEW.booking_id,
        TO_CHAR(NEW.booked_at::DATE, 'YYYYMMDD')::INTEGER,
        TO_CHAR(fi.flight_date, 'YYYYMMDD')::INTEGER,
        NEW.booking_status,
        NEW.booking_price,
        NEW.days_before_departure,
        NEW.customer_id,
        f.flight_id,
        f.flight_number,
        f.flight_class,
        a.airline_id,
        a.airline_name,
        r.route_id,
        r.origin_city,
        r.destination_city,
        NEW.booked_at,
        fi.flight_date,
        (NEW.booking_status = 'cancelled'),
        CASE WHEN NEW.booking_status = 'cancelled' THEN 0 ELSE NEW.booking_price END
    FROM bookings b
    JOIN flight_instances fi ON b.instance_id = fi.instance_id
    JOIN flights f ON fi.flight_id = f.flight_id
    JOIN airlines a ON f.airline_id = a.airline_id
    JOIN routes r ON f.route_id = r.route_id
    WHERE b.booking_id = NEW.booking_id
    ON CONFLICT (booking_id) 
    DO UPDATE SET
        booking_status = EXCLUDED.booking_status,
        is_cancelled = EXCLUDED.is_cancelled,
        revenue = EXCLUDED.revenue,
        updated_at = CURRENT_TIMESTAMP;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- ============================================
-- SCHEDULED JOB: Periodic Sync from Primary
-- ============================================

CREATE OR REPLACE FUNCTION sync_all_bookings_from_primary()
RETURNS void AS $$
BEGIN
    -- Full sync of bookings from primary to reports
    INSERT INTO fact_bookings (
        booking_id,
        booking_date_key,
        flight_date_key,
        booking_status,
        booking_price,
        days_before_departure,
        customer_id,
        customer_name,
        customer_email,
        flight_id,
        flight_number,
        flight_class,
        airline_id,
        airline_name,
        route_id,
        origin_city,
        destination_city,
        booked_at,
        flight_date,
        is_cancelled,
        is_weekend_booking,
        is_weekend_flight,
        revenue
    )
    SELECT 
        b.booking_id,
        TO_CHAR(b.booked_at::DATE, 'YYYYMMDD')::INTEGER as booking_date_key,
        TO_CHAR(fi.flight_date, 'YYYYMMDD')::INTEGER as flight_date_key,
        b.booking_status,
        b.booking_price,
        b.days_before_departure,
        c.customer_id,
        c.full_name,
        c.email,
        f.flight_id,
        f.flight_number,
        f.flight_class,
        a.airline_id,
        a.airline_name,
        r.route_id,
        r.origin_city,
        r.destination_city,
        b.booked_at,
        fi.flight_date,
        (b.booking_status = 'cancelled') as is_cancelled,
        EXTRACT(DOW FROM b.booked_at) IN (0, 6) as is_weekend_booking,
        EXTRACT(DOW FROM fi.flight_date) IN (0, 6) as is_weekend_flight,
        CASE WHEN b.booking_status = 'cancelled' THEN 0 ELSE b.booking_price END as revenue
    FROM bookings b
    JOIN customers c ON b.customer_id = c.customer_id
    JOIN flight_instances fi ON b.instance_id = fi.instance_id
    JOIN flights f ON fi.flight_id = f.flight_id
    JOIN airlines a ON f.airline_id = a.airline_id
    JOIN routes r ON f.route_id = r.route_id
    ON CONFLICT (booking_id) 
    DO UPDATE SET
        booking_status = EXCLUDED.booking_status,
        is_cancelled = EXCLUDED.is_cancelled,
        revenue = EXCLUDED.revenue,
        updated_at = CURRENT_TIMESTAMP;
    
    -- Refresh materialized views
    PERFORM refresh_analytics_views();
    
    RAISE NOTICE 'Synced all bookings from primary database';
END;
$$ LANGUAGE plpgsql;

-- Initial sync
SELECT sync_all_bookings_from_primary();

-- Success message
DO $$
BEGIN
    RAISE NOTICE '========================================';
    RAISE NOTICE 'LOGICAL REPLICATION SETUP COMPLETE';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Foreign data wrapper connected to primary';
    RAISE NOTICE 'Initial data sync completed';
    RAISE NOTICE 'Reports database ready for analytics';
    RAISE NOTICE '========================================';
END $$;