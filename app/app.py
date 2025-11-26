from flask import Flask, render_template, request, jsonify, redirect, url_for
import psycopg2
from psycopg2.extras import RealDictCursor
from psycopg2 import pool
import os
from datetime import datetime, timedelta

app = Flask(__name__)

# Database connection pool for better performance
db_pool = psycopg2.pool.SimpleConnectionPool(
    1, 20,  # min and max connections
    host='postgres-primary',
    database='flight_booking',
    user='admin',
    password='admin123'
)

def get_db():
    """Get database connection from pool"""
    return db_pool.getconn()

def return_db(conn):
    """Return connection to pool"""
    db_pool.putconn(conn)

# ============================================
# ROUTE: Home Page - Search Flights
# ============================================

@app.route('/')
def index():
    """Display available flights"""
    conn = get_db()
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            # Get unique routes for dropdown
            cur.execute("""
                SELECT DISTINCT r.route_id, r.origin_city, r.destination_city
                FROM routes r
                ORDER BY r.origin_city, r.destination_city
            """)
            routes = cur.fetchall()
            
            # Get available flights
            route_id = request.args.get('route_id', type=int)
            flight_date = request.args.get('flight_date')
            
            if route_id and flight_date:
                cur.execute("""
                    SELECT * FROM available_flights
                    WHERE origin_city = (SELECT origin_city FROM routes WHERE route_id = %s)
                      AND destination_city = (SELECT destination_city FROM routes WHERE route_id = %s)
                      AND flight_date = %s
                    ORDER BY departure_time
                """, (route_id, route_id, flight_date))
            else:
                # Show next 7 days of flights by default
                cur.execute("""
                    SELECT * FROM available_flights
                    WHERE flight_date BETWEEN CURRENT_DATE AND CURRENT_DATE + INTERVAL '7 days'
                    ORDER BY flight_date, departure_time
                    LIMIT 50
                """)
            
            flights = cur.fetchall()
            
        return render_template('index.html', routes=routes, flights=flights)
    finally:
        return_db(conn)

# ============================================
# ROUTE: Book Flight (CRITICAL - Race Condition Prevention)
# ============================================

@app.route('/book/<int:instance_id>', methods=['GET', 'POST'])
def book_flight(instance_id):
    """Book a flight - handles race conditions with proper locking"""
    conn = get_db()
    
    if request.method == 'GET':
        # Show booking form
        try:
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                cur.execute("SELECT * FROM available_flights WHERE instance_id = %s", (instance_id,))
                flight = cur.fetchone()
                
                cur.execute("SELECT * FROM customers ORDER BY full_name")
                customers = cur.fetchall()
                
            if not flight:
                return "Flight not found or no longer available", 404
                
            return render_template('booking.html', flight=flight, customers=customers)
        finally:
            return_db(conn)
    
    else:  # POST - Process booking
        customer_id = request.form.get('customer_id', type=int)
        seat_number = request.form.get('seat_number', '').strip()
        
        if not customer_id:
            return jsonify({'error': 'Customer required'}), 400
        
        try:
            # CRITICAL: Use transaction with proper isolation
            conn.autocommit = False
            conn.set_isolation_level(psycopg2.extensions.ISOLATION_LEVEL_SERIALIZABLE)
            
            with conn.cursor(cursor_factory=RealDictCursor) as cur:
                # STEP 1: Lock the flight instance row and decrement available seats
                # This is ATOMIC - prevents race conditions
                cur.execute("""
                    UPDATE flight_instances
                    SET available_seats = available_seats - 1,
                        updated_at = CURRENT_TIMESTAMP
                    WHERE instance_id = %s
                      AND available_seats > 0
                      AND status = 'scheduled'
                    RETURNING instance_id, available_seats, current_price
                """, (instance_id,))
                
                result = cur.fetchone()
                
                if not result:
                    # No seats available or flight not found
                    conn.rollback()
                    return jsonify({'error': 'Sorry, this flight is sold out or no longer available'}), 409
                
                # STEP 2: Create the booking
                booking_price = result['current_price']
                
                # Auto-assign seat if not provided
                if not seat_number:
                    seat_number = f"{(180 - result['available_seats'])}A"
                
                cur.execute("""
                    INSERT INTO bookings (instance_id, customer_id, seat_number, booking_price, booking_status)
                    VALUES (%s, %s, %s, %s, 'confirmed')
                    RETURNING booking_id
                """, (instance_id, customer_id, seat_number, booking_price))
                
                booking = cur.fetchone()
                booking_id = booking['booking_id']
                
                # STEP 3: Commit transaction
                conn.commit()
                
                return jsonify({
                    'success': True,
                    'message': 'Booking confirmed!',
                    'booking_id': booking_id,
                    'seats_remaining': result['available_seats']
                }), 200
                
        except psycopg2.IntegrityError as e:
            conn.rollback()
            # Seat already booked or other constraint violation
            return jsonify({'error': 'Seat already booked. Please choose another seat.'}), 409
        
        except psycopg2.extensions.TransactionRollbackError:
            conn.rollback()
            # Serialization failure - concurrent transaction conflict
            return jsonify({'error': 'Booking conflict detected. Please try again.'}), 409
        
        except Exception as e:
            conn.rollback()
            print(f"Booking error: {e}")
            return jsonify({'error': 'An error occurred. Please try again.'}), 500
        
        finally:
            conn.autocommit = True
            return_db(conn)

# ============================================
# ROUTE: My Bookings
# ============================================

@app.route('/my-bookings')
def my_bookings():
    """Show all bookings (simplified - no login, show all)"""
    conn = get_db()
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("""
                SELECT * FROM booking_details
                WHERE booking_status != 'cancelled'
                ORDER BY booked_at DESC
                LIMIT 100
            """)
            bookings = cur.fetchall()
        
        return render_template('my_bookings.html', bookings=bookings)
    finally:
        return_db(conn)

# ============================================
# ROUTE: Cancel Booking
# ============================================

@app.route('/cancel/<int:booking_id>', methods=['POST'])
def cancel_booking(booking_id):
    """Cancel a booking and restore seat"""
    conn = get_db()
    try:
        conn.autocommit = False
        
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            # Get booking details
            cur.execute("""
                SELECT instance_id, booking_status
                FROM bookings
                WHERE booking_id = %s
            """, (booking_id,))
            
            booking = cur.fetchone()
            
            if not booking:
                conn.rollback()
                return jsonify({'error': 'Booking not found'}), 404
            
            if booking['booking_status'] == 'cancelled':
                conn.rollback()
                return jsonify({'error': 'Booking already cancelled'}), 400
            
            # Cancel booking
            cur.execute("""
                UPDATE bookings
                SET booking_status = 'cancelled',
                    cancelled_at = CURRENT_TIMESTAMP
                WHERE booking_id = %s
            """, (booking_id,))
            
            # Restore seat to flight instance
            cur.execute("""
                UPDATE flight_instances
                SET available_seats = available_seats + 1,
                    updated_at = CURRENT_TIMESTAMP
                WHERE instance_id = %s
            """, (booking['instance_id'],))
            
            conn.commit()
            return jsonify({'success': True, 'message': 'Booking cancelled successfully'}), 200
            
    except Exception as e:
        conn.rollback()
        print(f"Cancel error: {e}")
        return jsonify({'error': 'Failed to cancel booking'}), 500
    finally:
        conn.autocommit = True
        return_db(conn)

# ============================================
# ROUTE: Analytics Dashboard
# ============================================

@app.route('/analytics')
def analytics():
    """Display analytics dashboard (will read from reports DB later)"""
    conn = get_db()
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            # Report 1: Revenue by Airline
            cur.execute("""
                SELECT 
                    a.airline_name,
                    COUNT(b.booking_id) AS total_bookings,
                    SUM(b.booking_price) AS total_revenue,
                    AVG(b.booking_price) AS avg_price
                FROM bookings b
                JOIN flight_instances fi ON b.instance_id = fi.instance_id
                JOIN flights f ON fi.flight_id = f.flight_id
                JOIN airlines a ON f.airline_id = a.airline_id
                WHERE b.booking_status = 'confirmed'
                GROUP BY a.airline_id, a.airline_name
                ORDER BY total_revenue DESC
            """)
            revenue_by_airline = cur.fetchall()
            
            # Report 2: Seat Occupancy Rate
            cur.execute("""
                SELECT 
                    ROUND(
                        (SUM(f.total_seats - fi.available_seats) * 100.0 / SUM(f.total_seats))::NUMERIC, 
                        2
                    ) AS occupancy_rate
                FROM flight_instances fi
                JOIN flights f ON fi.flight_id = f.flight_id
                WHERE fi.flight_date >= CURRENT_DATE
            """)
            occupancy = cur.fetchone()
            
            # Report 3: Booking Lead Time Analysis
            cur.execute("""
                SELECT 
                    AVG(days_before_departure) AS avg_lead_time,
                    MIN(days_before_departure) AS min_lead_time,
                    MAX(days_before_departure) AS max_lead_time
                FROM bookings
                WHERE booking_status = 'confirmed'
                  AND days_before_departure IS NOT NULL
            """)
            lead_time = cur.fetchone()
            
            # Report 4: Popular Routes
            cur.execute("""
                SELECT 
                    r.origin_city,
                    r.destination_city,
                    COUNT(b.booking_id) AS booking_count
                FROM bookings b
                JOIN flight_instances fi ON b.instance_id = fi.instance_id
                JOIN flights f ON fi.flight_id = f.flight_id
                JOIN routes r ON f.route_id = r.route_id
                WHERE b.booking_status = 'confirmed'
                GROUP BY r.route_id, r.origin_city, r.destination_city
                ORDER BY booking_count DESC
                LIMIT 10
            """)
            popular_routes = cur.fetchall()
        
        return render_template('analytics.html',
                             revenue=revenue_by_airline,
                             occupancy=occupancy,
                             lead_time=lead_time,
                             routes=popular_routes)
    finally:
        return_db(conn)

# ============================================
# API ENDPOINTS FOR TESTING
# ============================================

@app.route('/api/health')
def health_check():
    """Health check endpoint"""
    try:
        conn = get_db()
        with conn.cursor() as cur:
            cur.execute("SELECT 1")
        return_db(conn)
        return jsonify({'status': 'healthy', 'database': 'connected'}), 200
    except Exception as e:
        return jsonify({'status': 'unhealthy', 'error': str(e)}), 500

@app.route('/api/stats')
def stats():
    """Quick statistics for monitoring"""
    conn = get_db()
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("""
                SELECT 
                    (SELECT COUNT(*) FROM bookings WHERE booking_status = 'confirmed') AS total_bookings,
                    (SELECT COUNT(*) FROM flight_instances WHERE available_seats > 0) AS available_flights,
                    (SELECT COUNT(*) FROM customers) AS total_customers
            """)
            stats = cur.fetchone()
        return jsonify(stats), 200
    finally:
        return_db(conn)

# ============================================
# MAIN
# ============================================

if __name__ == '__main__':
    print("=" * 50)
    print("FLIGHT BOOKING SYSTEM - Starting")
    print("=" * 50)
    print("Access the app at: http://localhost:5000")
    print("=" * 50)
    app.run(host='0.0.0.0', port=5000, debug=True)