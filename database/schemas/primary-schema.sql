-- ============================================
-- PRIMARY DATABASE SCHEMA (OLTP - Normalized)
-- Flight Booking System
-- ============================================

-- Drop tables if they exist (for rebuilds)
DROP TABLE IF EXISTS bookings CASCADE;
DROP TABLE IF EXISTS flight_instances CASCADE;
DROP TABLE IF EXISTS flights CASCADE;
DROP TABLE IF EXISTS routes CASCADE;
DROP TABLE IF EXISTS airlines CASCADE;
DROP TABLE IF EXISTS customers CASCADE;

-- ============================================
-- DIMENSION TABLES
-- ============================================

-- Airlines
CREATE TABLE airlines (
    airline_id SERIAL PRIMARY KEY,
    airline_name VARCHAR(100) NOT NULL UNIQUE,
    airline_code VARCHAR(10) NOT NULL UNIQUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_airlines_code ON airlines(airline_code);

-- Routes
CREATE TABLE routes (
    route_id SERIAL PRIMARY KEY,
    origin_city VARCHAR(50) NOT NULL,
    destination_city VARCHAR(50) NOT NULL,
    distance_km INTEGER,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT unique_route UNIQUE(origin_city, destination_city),
    CONSTRAINT different_cities CHECK (origin_city != destination_city)
);

CREATE INDEX idx_routes_origin ON routes(origin_city);
CREATE INDEX idx_routes_destination ON routes(destination_city);

-- Customers
CREATE TABLE customers (
    customer_id SERIAL PRIMARY KEY,
    email VARCHAR(255) UNIQUE NOT NULL,
    full_name VARCHAR(255) NOT NULL,
    phone VARCHAR(20),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_customers_email ON customers(email);

-- ============================================
-- FLIGHT TABLES
-- ============================================

-- Flights (Schedule - repeating flights)
CREATE TABLE flights (
    flight_id SERIAL PRIMARY KEY,
    airline_id INTEGER NOT NULL REFERENCES airlines(airline_id),
    route_id INTEGER NOT NULL REFERENCES routes(route_id),
    flight_number VARCHAR(10) NOT NULL,
    departure_time TIME NOT NULL,
    arrival_time TIME NOT NULL,
    total_seats INTEGER NOT NULL DEFAULT 180,
    base_price DECIMAL(10,2) NOT NULL,
    flight_class VARCHAR(20) DEFAULT 'Economy',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT check_positive_seats CHECK (total_seats > 0),
    CONSTRAINT check_positive_price CHECK (base_price > 0)
);

CREATE INDEX idx_flights_airline ON flights(airline_id);
CREATE INDEX idx_flights_route ON flights(route_id);
CREATE INDEX idx_flights_number ON flights(flight_number);

-- Flight Instances (Actual flight on specific date)
CREATE TABLE flight_instances (
    instance_id SERIAL PRIMARY KEY,
    flight_id INTEGER NOT NULL REFERENCES flights(flight_id),
    flight_date DATE NOT NULL,
    available_seats INTEGER NOT NULL,
    current_price DECIMAL(10,2) NOT NULL,
    status VARCHAR(20) DEFAULT 'scheduled',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT unique_flight_date UNIQUE(flight_id, flight_date),
    CONSTRAINT check_available_seats CHECK (available_seats >= 0),
    CONSTRAINT check_status CHECK (status IN ('scheduled', 'boarding', 'departed', 'cancelled', 'delayed'))
);

CREATE INDEX idx_instances_flight ON flight_instances(flight_id);
CREATE INDEX idx_instances_date ON flight_instances(flight_date);
CREATE INDEX idx_instances_status ON flight_instances(status);

-- ============================================
-- BOOKING TABLE (CRITICAL - Race Conditions Here!)
-- ============================================

CREATE TABLE bookings (
    booking_id SERIAL PRIMARY KEY,
    instance_id INTEGER NOT NULL REFERENCES flight_instances(instance_id),
    customer_id INTEGER NOT NULL REFERENCES customers(customer_id),
    seat_number VARCHAR(5),
    booking_status VARCHAR(20) DEFAULT 'confirmed',
    booking_price DECIMAL(10,2) NOT NULL,
    days_before_departure INTEGER,
    booked_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    cancelled_at TIMESTAMP,
    CONSTRAINT check_booking_status CHECK (booking_status IN ('confirmed', 'cancelled', 'checked_in', 'completed')),
    CONSTRAINT check_booking_price CHECK (booking_price > 0)
);

CREATE INDEX idx_bookings_instance ON bookings(instance_id);
CREATE INDEX idx_bookings_customer ON bookings(customer_id);
CREATE INDEX idx_bookings_status ON bookings(booking_status);
CREATE INDEX idx_bookings_date ON bookings(booked_at);

-- Unique constraint: One seat can only be booked once per flight
CREATE UNIQUE INDEX idx_unique_seat_booking 
    ON bookings(instance_id, seat_number) 
    WHERE booking_status != 'cancelled';

-- ============================================
-- TRIGGERS FOR AUTOMATIC UPDATES
-- ============================================

-- Trigger: Update updated_at timestamp on flight_instances
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER update_flight_instance_timestamp
BEFORE UPDATE ON flight_instances
FOR EACH ROW
EXECUTE FUNCTION update_updated_at_column();

-- Trigger: Calculate days_before_departure on booking
CREATE OR REPLACE FUNCTION calculate_days_before_departure()
RETURNS TRIGGER AS $$
BEGIN
    NEW.days_before_departure := (
        SELECT (fi.flight_date - CURRENT_DATE)
        FROM flight_instances fi
        WHERE fi.instance_id = NEW.instance_id
    );
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER set_days_before_departure
BEFORE INSERT ON bookings
FOR EACH ROW
EXECUTE FUNCTION calculate_days_before_departure();

-- ============================================
-- VIEWS FOR COMMON QUERIES
-- ============================================

-- View: Available flights with all details
CREATE OR REPLACE VIEW available_flights AS
SELECT 
    fi.instance_id,
    f.flight_number,
    a.airline_name,
    a.airline_code,
    r.origin_city,
    r.destination_city,
    fi.flight_date,
    f.departure_time,
    f.arrival_time,
    f.flight_class,
    fi.available_seats,
    fi.current_price,
    fi.status,
    (fi.flight_date - CURRENT_DATE) AS days_until_flight
FROM flight_instances fi
JOIN flights f ON fi.flight_id = f.flight_id
JOIN airlines a ON f.airline_id = a.airline_id
JOIN routes r ON f.route_id = r.route_id
WHERE fi.status = 'scheduled'
  AND fi.available_seats > 0
  AND fi.flight_date >= CURRENT_DATE
ORDER BY fi.flight_date, f.departure_time;

-- View: Booking details with full information
CREATE OR REPLACE VIEW booking_details AS
SELECT 
    b.booking_id,
    b.seat_number,
    b.booking_status,
    b.booking_price,
    b.days_before_departure,
    b.booked_at,
    c.customer_id,
    c.full_name AS customer_name,
    c.email AS customer_email,
    f.flight_number,
    a.airline_name,
    r.origin_city,
    r.destination_city,
    fi.flight_date,
    f.departure_time,
    f.arrival_time
FROM bookings b
JOIN customers c ON b.customer_id = c.customer_id
JOIN flight_instances fi ON b.instance_id = fi.instance_id
JOIN flights f ON fi.flight_id = f.flight_id
JOIN airlines a ON f.airline_id = a.airline_id
JOIN routes r ON f.route_id = r.route_id;

-- ============================================
-- GRANT PERMISSIONS
-- ============================================

-- Grant all privileges to admin user
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO admin;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO admin;

-- Display table creation summary
DO $$
BEGIN
    RAISE NOTICE '========================================';
    RAISE NOTICE 'PRIMARY DATABASE SCHEMA CREATED';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Tables created:';
    RAISE NOTICE '  - airlines';
    RAISE NOTICE '  - routes';
    RAISE NOTICE '  - customers';
    RAISE NOTICE '  - flights';
    RAISE NOTICE '  - flight_instances';
    RAISE NOTICE '  - bookings';
    RAISE NOTICE '';
    RAISE NOTICE 'Views created:';
    RAISE NOTICE '  - available_flights';
    RAISE NOTICE '  - booking_details';
    RAISE NOTICE '========================================';
END $$;