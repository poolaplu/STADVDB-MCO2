-- ============================================
-- SEED DATA FOR FLIGHT BOOKING SYSTEM
-- ============================================

-- Insert Airlines (Using your Phase 1 airlines)
INSERT INTO airlines (airline_name, airline_code) VALUES
('Air India', 'AI'),
('IndiGo', '6E'),
('SpiceJet', 'SG'),
('Vistara', 'UK'),
('Go First', 'G8'),
('AirAsia', 'I5');

-- Insert Routes (Popular Indian routes)
INSERT INTO routes (origin_city, destination_city, distance_km) VALUES
('Mumbai', 'Delhi', 1400),
('Delhi', 'Bangalore', 2100),
('Mumbai', 'Bangalore', 980),
('Delhi', 'Mumbai', 1400),
('Bangalore', 'Delhi', 2100),
('Bangalore', 'Mumbai', 980),
('Mumbai', 'Kolkata', 2000),
('Kolkata', 'Mumbai', 2000),
('Delhi', 'Kolkata', 1500),
('Kolkata', 'Delhi', 1500),
('Mumbai', 'Hyderabad', 710),
('Hyderabad', 'Mumbai', 710),
('Delhi', 'Hyderabad', 1580),
('Hyderabad', 'Delhi', 1580),
('Bangalore', 'Hyderabad', 570),
('Hyderabad', 'Bangalore', 570),
('Mumbai', 'Chennai', 1330),
('Chennai', 'Mumbai', 1330),
('Delhi', 'Chennai', 2180),
('Chennai', 'Delhi', 2180),
('Bangalore', 'Chennai', 350),
('Chennai', 'Bangalore', 350),
('Kolkata', 'Chennai', 1660),
('Chennai', 'Kolkata', 1660),
('Hyderabad', 'Chennai', 630),
('Chennai', 'Hyderabad', 630);

-- Insert Sample Customers (hardcoded for testing)
INSERT INTO customers (email, full_name, phone) VALUES
('john.doe@email.com', 'John Doe', '+91-9876543210'),
('jane.smith@email.com', 'Jane Smith', '+91-9876543211'),
('raj.kumar@email.com', 'Raj Kumar', '+91-9876543212'),
('priya.patel@email.com', 'Priya Patel', '+91-9876543213'),
('amit.sharma@email.com', 'Amit Sharma', '+91-9876543214'),
('neha.gupta@email.com', 'Neha Gupta', '+91-9876543215'),
('vikram.singh@email.com', 'Vikram Singh', '+91-9876543216'),
('anjali.reddy@email.com', 'Anjali Reddy', '+91-9876543217'),
('rahul.verma@email.com', 'Rahul Verma', '+91-9876543218'),
('pooja.iyer@email.com', 'Pooja Iyer', '+91-9876543219');

-- Insert Flights (Scheduled flights - templates)
-- Mumbai → Delhi route
INSERT INTO flights (airline_id, route_id, flight_number, departure_time, arrival_time, total_seats, base_price, flight_class) VALUES
(1, 1, 'AI-101', '06:00', '08:15', 180, 5500, 'Economy'),
(1, 1, 'AI-102', '14:00', '16:15', 180, 6000, 'Economy'),
(2, 1, '6E-201', '08:30', '10:45', 180, 4500, 'Economy'),
(2, 1, '6E-202', '18:00', '20:15', 180, 5000, 'Economy'),
(3, 1, 'SG-301', '12:00', '14:15', 180, 4000, 'Economy'),
(4, 1, 'UK-401', '09:00', '11:15', 180, 7000, 'Business');

-- Delhi → Bangalore route
INSERT INTO flights (airline_id, route_id, flight_number, departure_time, arrival_time, total_seats, base_price, flight_class) VALUES
(1, 2, 'AI-201', '07:00', '09:45', 180, 6500, 'Economy'),
(2, 2, '6E-301', '10:00', '12:45', 180, 5500, 'Economy'),
(3, 2, 'SG-401', '15:00', '17:45', 180, 5000, 'Economy'),
(4, 2, 'UK-501', '11:00', '13:45', 180, 8000, 'Business');

-- Mumbai → Bangalore route
INSERT INTO flights (airline_id, route_id, flight_number, departure_time, arrival_time, total_seats, base_price, flight_class) VALUES
(1, 3, 'AI-301', '06:30', '08:15', 180, 4500, 'Economy'),
(2, 3, '6E-401', '13:00', '14:45', 180, 3800, 'Economy'),
(5, 3, 'G8-501', '16:00', '17:45', 180, 3500, 'Economy'),
(6, 3, 'I5-601', '19:00', '20:45', 180, 3200, 'Economy');

-- Delhi → Mumbai route (return)
INSERT INTO flights (airline_id, route_id, flight_number, departure_time, arrival_time, total_seats, base_price, flight_class) VALUES
(1, 4, 'AI-103', '07:00', '09:15', 180, 5500, 'Economy'),
(2, 4, '6E-203', '12:00', '14:15', 180, 4500, 'Economy'),
(3, 4, 'SG-302', '17:00', '19:15', 180, 4000, 'Economy');

-- Bangalore → Delhi route (return)
INSERT INTO flights (airline_id, route_id, flight_number, departure_time, arrival_time, total_seats, base_price, flight_class) VALUES
(1, 5, 'AI-202', '06:00', '08:45', 180, 6500, 'Economy'),
(2, 5, '6E-302', '14:00', '16:45', 180, 5500, 'Economy'),
(4, 5, 'UK-502', '20:00', '22:45', 180, 8000, 'Business');

-- Bangalore → Mumbai route (return)
INSERT INTO flights (airline_id, route_id, flight_number, departure_time, arrival_time, total_seats, base_price, flight_class) VALUES
(1, 6, 'AI-302', '09:00', '10:45', 180, 4500, 'Economy'),
(2, 6, '6E-402', '15:30', '17:15', 180, 3800, 'Economy'),
(6, 6, 'I5-602', '21:00', '22:45', 180, 3200, 'Economy');

-- ============================================
-- Create Flight Instances (Next 30 days)
-- ============================================

-- Generate flight instances for the next 30 days for all flights
-- This creates actual bookable flights with varying prices based on demand

INSERT INTO flight_instances (flight_id, flight_date, available_seats, current_price, status)
SELECT 
    f.flight_id,
    CURRENT_DATE + (days.day_offset || ' days')::INTERVAL,
    f.total_seats,
    -- Dynamic pricing: Price increases as date approaches
    CASE 
        WHEN days.day_offset <= 3 THEN f.base_price * 1.5  -- 50% more for last-minute
        WHEN days.day_offset <= 7 THEN f.base_price * 1.3  -- 30% more for <1 week
        WHEN days.day_offset <= 14 THEN f.base_price * 1.15 -- 15% more for <2 weeks
        ELSE f.base_price
    END,
    'scheduled'
FROM flights f
CROSS JOIN (
    SELECT generate_series(1, 30) AS day_offset
) days;

-- ============================================
-- Create Sample Bookings (for testing analytics)
-- ============================================

-- Create 100 sample bookings spread across different flights and dates
DO $$
DECLARE
    i INTEGER;
    random_instance INTEGER;
    random_customer INTEGER;
    random_price DECIMAL(10,2);
BEGIN
    FOR i IN 1..100 LOOP
        -- Pick random flight instance that has available seats
        SELECT instance_id, current_price INTO random_instance, random_price
        FROM flight_instances
        WHERE available_seats > 0 
          AND flight_date >= CURRENT_DATE
        ORDER BY RANDOM()
        LIMIT 1;
        
        -- Pick random customer
        SELECT customer_id INTO random_customer
        FROM customers
        ORDER BY RANDOM()
        LIMIT 1;
        
        -- Create booking
        INSERT INTO bookings (instance_id, customer_id, seat_number, booking_price, booking_status)
        VALUES (
            random_instance,
            random_customer,
            CONCAT((RANDOM() * 29 + 1)::INTEGER, CASE WHEN RANDOM() < 0.5 THEN 'A' ELSE 'B' END),
            random_price,
            'confirmed'
        );
        
        -- Update available seats
        UPDATE flight_instances
        SET available_seats = available_seats - 1
        WHERE instance_id = random_instance;
    END LOOP;
    
    RAISE NOTICE 'Created 100 sample bookings for testing';
END $$;

-- ============================================
-- LOAD TEST TARGET (The "Race Condition" Flight)
-- ============================================

-- 1. First, DELETE the conflicting auto-generated flight for tomorrow
DELETE FROM flight_instances 
WHERE flight_id = 1 
  AND flight_date = CURRENT_DATE + INTERVAL '1 day';

-- 2. Now INSERT your specific target flight (ID 9999)
INSERT INTO flight_instances (instance_id, flight_id, flight_date, available_seats, current_price, status)
VALUES (9999, 1, CURRENT_DATE + INTERVAL '1 day', 5, 100.00, 'scheduled');

-- ============================================
-- Summary Statistics
-- ============================================

DO $$
DECLARE
    airline_count INTEGER;
    route_count INTEGER;
    flight_count INTEGER;
    instance_count INTEGER;
    customer_count INTEGER;
    booking_count INTEGER;
BEGIN
    SELECT COUNT(*) INTO airline_count FROM airlines;
    SELECT COUNT(*) INTO route_count FROM routes;
    SELECT COUNT(*) INTO flight_count FROM flights;
    SELECT COUNT(*) INTO instance_count FROM flight_instances;
    SELECT COUNT(*) INTO customer_count FROM customers;
    SELECT COUNT(*) INTO booking_count FROM bookings;
    
    RAISE NOTICE '========================================';
    RAISE NOTICE 'SEED DATA LOADED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Airlines: %', airline_count;
    RAISE NOTICE 'Routes: %', route_count;
    RAISE NOTICE 'Flight Schedules: %', flight_count;
    RAISE NOTICE 'Flight Instances (next 30 days): %', instance_count;
    RAISE NOTICE 'Customers: %', customer_count;
    RAISE NOTICE 'Sample Bookings: %', booking_count;
    RAISE NOTICE '========================================';
    RAISE NOTICE 'System ready for testing!';
    RAISE NOTICE '========================================';
END $$;