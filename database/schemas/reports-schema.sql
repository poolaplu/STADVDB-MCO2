-- ============================================
-- REPORTS DATABASE SCHEMA (OLAP - Denormalized)
-- Optimized for Analytics and Reporting
-- ============================================

-- Drop existing tables
DROP TABLE IF EXISTS fact_bookings CASCADE;
DROP TABLE IF EXISTS fact_revenue_summary CASCADE;
DROP TABLE IF EXISTS dim_date CASCADE;

-- ============================================
-- DATE DIMENSION (for time-based analysis)
-- ============================================
CREATE TABLE dim_date (
    date_key INTEGER PRIMARY KEY,
    full_date DATE NOT NULL UNIQUE,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    month INTEGER NOT NULL,
    month_name VARCHAR(20) NOT NULL,
    week INTEGER NOT NULL,
    day_of_month INTEGER NOT NULL,
    day_of_week INTEGER NOT NULL,
    day_name VARCHAR(20) NOT NULL,
    is_weekend BOOLEAN NOT NULL,
    is_holiday BOOLEAN DEFAULT FALSE
);

-- Populate date dimension for 2 years
INSERT INTO dim_date (date_key, full_date, year, quarter, month, month_name, 
                      week, day_of_month, day_of_week, day_name, is_weekend)
SELECT 
    TO_CHAR(date_series, 'YYYYMMDD')::INTEGER as date_key,
    date_series::DATE as full_date,
    EXTRACT(YEAR FROM date_series)::INTEGER as year,
    EXTRACT(QUARTER FROM date_series)::INTEGER as quarter,
    EXTRACT(MONTH FROM date_series)::INTEGER as month,
    TO_CHAR(date_series, 'Month') as month_name,
    EXTRACT(WEEK FROM date_series)::INTEGER as week,
    EXTRACT(DAY FROM date_series)::INTEGER as day_of_month,
    EXTRACT(DOW FROM date_series)::INTEGER as day_of_week,
    TO_CHAR(date_series, 'Day') as day_name,
    EXTRACT(DOW FROM date_series) IN (0, 6) as is_weekend
FROM generate_series(
    '2024-01-01'::DATE,
    '2026-12-31'::DATE,
    '1 day'::INTERVAL
) as date_series;

CREATE INDEX idx_dim_date_full_date ON dim_date(full_date);
CREATE INDEX idx_dim_date_year_month ON dim_date(year, month);

-- ============================================
-- FACT TABLE: Denormalized Bookings
-- ============================================
CREATE TABLE fact_bookings (
    booking_id INTEGER PRIMARY KEY,
    
    -- Date keys (for OLAP operations)
    booking_date_key INTEGER REFERENCES dim_date(date_key),
    flight_date_key INTEGER REFERENCES dim_date(date_key),
    
    -- Booking details
    booking_status VARCHAR(20),
    booking_price DECIMAL(10,2),
    days_before_departure INTEGER,
    
    -- Customer details (denormalized)
    customer_id INTEGER,
    customer_name VARCHAR(255),
    customer_email VARCHAR(255),
    
    -- Flight details (denormalized)
    flight_id INTEGER,
    flight_number VARCHAR(10),
    flight_class VARCHAR(20),
    
    -- Airline details (denormalized)
    airline_id INTEGER,
    airline_name VARCHAR(100),
    
    -- Route details (denormalized)
    route_id INTEGER,
    origin_city VARCHAR(50),
    destination_city VARCHAR(50),
    
    -- Timestamps
    booked_at TIMESTAMP,
    flight_date DATE,
    
    -- Flags for easy filtering
    is_cancelled BOOLEAN DEFAULT FALSE,
    is_weekend_booking BOOLEAN,
    is_weekend_flight BOOLEAN,
    
    -- Calculated fields
    revenue DECIMAL(10,2),
    
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_fact_bookings_airline ON fact_bookings(airline_id);
CREATE INDEX idx_fact_bookings_route ON fact_bookings(route_id);
CREATE INDEX idx_fact_bookings_booking_date ON fact_bookings(booking_date_key);
CREATE INDEX idx_fact_bookings_flight_date ON fact_bookings(flight_date_key);
CREATE INDEX idx_fact_bookings_status ON fact_bookings(booking_status);

-- ============================================
-- AGGREGATE TABLE: Revenue Summary
-- ============================================
CREATE TABLE fact_revenue_summary (
    summary_id SERIAL PRIMARY KEY,
    date_key INTEGER REFERENCES dim_date(date_key),
    airline_id INTEGER,
    airline_name VARCHAR(100),
    route_id INTEGER,
    origin_city VARCHAR(50),
    destination_city VARCHAR(50),
    
    -- Metrics
    total_bookings INTEGER DEFAULT 0,
    total_revenue DECIMAL(12,2) DEFAULT 0,
    avg_price DECIMAL(10,2) DEFAULT 0,
    total_cancelled INTEGER DEFAULT 0,
    cancellation_rate DECIMAL(5,2) DEFAULT 0,
    
    -- Seat metrics
    total_seats_sold INTEGER DEFAULT 0,
    avg_occupancy_rate DECIMAL(5,2) DEFAULT 0,
    
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    
    UNIQUE(date_key, airline_id, route_id)
);

CREATE INDEX idx_revenue_summary_date ON fact_revenue_summary(date_key);
CREATE INDEX idx_revenue_summary_airline ON fact_revenue_summary(airline_id);

-- ============================================
-- MATERIALIZED VIEW: Daily Analytics
-- ============================================
CREATE MATERIALIZED VIEW mv_daily_analytics AS
SELECT 
    d.full_date,
    d.year,
    d.month,
    d.month_name,
    COUNT(f.booking_id) as total_bookings,
    SUM(f.booking_price) as total_revenue,
    AVG(f.booking_price) as avg_ticket_price,
    COUNT(DISTINCT f.airline_id) as active_airlines,
    COUNT(DISTINCT f.route_id) as active_routes,
    SUM(CASE WHEN f.is_cancelled THEN 1 ELSE 0 END) as total_cancellations,
    ROUND(
        (SUM(CASE WHEN f.is_cancelled THEN 1 ELSE 0 END)::NUMERIC / 
         NULLIF(COUNT(f.booking_id), 0) * 100), 
        2
    ) as cancellation_rate
FROM fact_bookings f
JOIN dim_date d ON f.booking_date_key = d.date_key
GROUP BY d.full_date, d.year, d.month, d.month_name
ORDER BY d.full_date DESC;

CREATE UNIQUE INDEX idx_mv_daily_analytics_date ON mv_daily_analytics(full_date);

-- ============================================
-- MATERIALIZED VIEW: Airline Performance
-- ============================================
CREATE MATERIALIZED VIEW mv_airline_performance AS
SELECT 
    f.airline_id,
    f.airline_name,
    COUNT(f.booking_id) as total_bookings,
    SUM(f.revenue) as total_revenue,
    AVG(f.booking_price) as avg_price,
    COUNT(DISTINCT f.route_id) as routes_served,
    SUM(CASE WHEN f.is_cancelled THEN 1 ELSE 0 END) as cancellations,
    ROUND(
        (SUM(CASE WHEN f.is_cancelled THEN 1 ELSE 0 END)::NUMERIC / 
         NULLIF(COUNT(f.booking_id), 0) * 100), 
        2
    ) as cancellation_rate,
    AVG(f.days_before_departure) as avg_booking_lead_time
FROM fact_bookings f
GROUP BY f.airline_id, f.airline_name
ORDER BY total_revenue DESC;

CREATE UNIQUE INDEX idx_mv_airline_perf_id ON mv_airline_performance(airline_id);

-- ============================================
-- FUNCTIONS FOR REFRESHING MATERIALIZED VIEWS
-- ============================================
CREATE OR REPLACE FUNCTION refresh_analytics_views()
RETURNS void AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_daily_analytics;
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_airline_performance;
END;
$$ LANGUAGE plpgsql;

-- ============================================
-- GRANT PERMISSIONS
-- ============================================
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO admin;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO admin;

-- Success message
DO $$
BEGIN
    RAISE NOTICE '========================================';
    RAISE NOTICE 'REPORTS DATABASE SCHEMA CREATED';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Tables created:';
    RAISE NOTICE '  - dim_date (730 days populated)';
    RAISE NOTICE '  - fact_bookings (denormalized)';
    RAISE NOTICE '  - fact_revenue_summary';
    RAISE NOTICE '';
    RAISE NOTICE 'Materialized Views:';
    RAISE NOTICE '  - mv_daily_analytics';
    RAISE NOTICE '  - mv_airline_performance';
    RAISE NOTICE '========================================';
END $$;