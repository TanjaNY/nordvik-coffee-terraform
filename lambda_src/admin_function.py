"""
Admin Lambda function for customer database management
Provides read-only access to customer data with filtering and statistics
"""
import json
import os
import boto3
import psycopg2
from psycopg2.extras import RealDictCursor
from datetime import datetime

secrets_client = boto3.client('secretsmanager')
db_connection = None
db_secret = None

def get_db_secret():
    """Get database credentials from Secrets Manager"""
    global db_secret
    if db_secret is None:
        secret_arn = os.environ['DB_SECRET_ARN']
        response = secrets_client.get_secret_value(SecretId=secret_arn)
        db_secret = json.loads(response['SecretString'])
    return db_secret

def get_db_connection():
    """Get or create database connection"""
    global db_connection
    if db_connection is None or db_connection.closed:
        secret = get_db_secret()
        db_connection = psycopg2.connect(
            host=secret['host'],
            port=secret['port'],
            database=secret['dbname'],
            user=secret['username'],
            password=secret['password'],
            sslmode='require',
            connect_timeout=10
        )
    return db_connection

def _response(status_code, body_obj):
    """Standard API response"""
    return {
        "statusCode": status_code,
        "headers": {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*"
        },
        "body": json.dumps(body_obj, default=str)
    }

def handle_list_customers(query_params):
    """GET /admin/customers - List all customers with pagination"""
    try:
        try:
            limit = int(query_params.get('limit', '50'))
            offset = int(query_params.get('offset', '0'))
        except ValueError:
            return _response(400, {"error": "limit and offset must be integers"})
        limit = max(1, min(limit, 1000))  # cap result size
        offset = max(0, offset)
        search = query_params.get('search', '').strip()
        
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        # Build query with optional search
        where_clause = "WHERE deleted_at IS NULL"
        params = []
        
        if search:
            where_clause += " AND (email ILIKE %s OR first_name ILIKE %s OR last_name ILIKE %s)"
            search_pattern = f"%{search}%"
            params.extend([search_pattern, search_pattern, search_pattern])
        
        # Get total count
        cursor.execute(f"SELECT COUNT(*) as total FROM customers {where_clause}", params)
        total = cursor.fetchone()['total']
        
        # Get customers
        params.extend([limit, offset])
        cursor.execute(f"""
            SELECT customer_id, email, first_name, last_name, phone, city, postal_code,
                   consent_marketing, consent_analytics, created_at
            FROM customers
            {where_clause}
            ORDER BY created_at DESC
            LIMIT %s OFFSET %s
        """, params)
        
        customers = [dict(row) for row in cursor.fetchall()]
        
        return _response(200, {
            "customers": customers,
            "total": total,
            "limit": limit,
            "offset": offset,
            "hasMore": (offset + limit) < total
        })
        
    except Exception as e:
        print(f"Error listing customers: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_get_customer_details(customer_id):
    """GET /admin/customers/{id} - Get detailed customer info with audit logs"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        # Get customer
        cursor.execute("""
            SELECT * FROM customers
            WHERE customer_id = %s
        """, [customer_id])
        
        customer = cursor.fetchone()
        if not customer:
            return _response(404, {"error": "Customer not found"})
        
        # Get audit logs
        cursor.execute("""
            SELECT action, performed_by, details, timestamp
            FROM audit_logs
            WHERE customer_id = %s
            ORDER BY timestamp DESC
            LIMIT 50
        """, [customer_id])
        
        audit_logs = [dict(row) for row in cursor.fetchall()]
        
        return _response(200, {
            "customer": dict(customer),
            "auditLogs": audit_logs
        })
        
    except Exception as e:
        print(f"Error getting customer details: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_get_statistics():
    """GET /admin/stats - Get database statistics"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        # Total customers
        cursor.execute("SELECT COUNT(*) as total FROM customers WHERE deleted_at IS NULL")
        total_customers = cursor.fetchone()['total']
        
        # Deleted customers
        cursor.execute("SELECT COUNT(*) as total FROM customers WHERE deleted_at IS NOT NULL")
        deleted_customers = cursor.fetchone()['total']
        
        # Consent statistics
        cursor.execute("""
            SELECT 
                COUNT(CASE WHEN consent_marketing THEN 1 END) as marketing_consent,
                COUNT(CASE WHEN consent_analytics THEN 1 END) as analytics_consent
            FROM customers WHERE deleted_at IS NULL
        """)
        consent_stats = cursor.fetchone()
        
        # Recent registrations (last 30 days)
        cursor.execute("""
            SELECT COUNT(*) as count
            FROM customers
            WHERE created_at >= NOW() - INTERVAL '30 days'
            AND deleted_at IS NULL
        """)
        recent_registrations = cursor.fetchone()['count']
        
        # Registrations by day (last 7 days)
        cursor.execute("""
            SELECT 
                DATE(created_at) as date,
                COUNT(*) as count
            FROM customers
            WHERE created_at >= NOW() - INTERVAL '7 days'
            AND deleted_at IS NULL
            GROUP BY DATE(created_at)
            ORDER BY date DESC
        """)
        daily_registrations = [dict(row) for row in cursor.fetchall()]
        
        # Top cities
        cursor.execute("""
            SELECT city, COUNT(*) as count
            FROM customers
            WHERE city IS NOT NULL AND deleted_at IS NULL
            GROUP BY city
            ORDER BY count DESC
            LIMIT 10
        """)
        top_cities = [dict(row) for row in cursor.fetchall()]
        
        return _response(200, {
            "totalCustomers": total_customers,
            "deletedCustomers": deleted_customers,
            "consentStatistics": {
                "marketingConsent": consent_stats['marketing_consent'],
                "analyticsConsent": consent_stats['analytics_consent']
            },
            "recentRegistrations": recent_registrations,
            "dailyRegistrations": daily_registrations,
            "topCities": top_cities
        })
        
    except Exception as e:
        print(f"Error getting statistics: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_search_by_email(email):
    """GET /admin/search?email={email} - Find customer by email"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        cursor.execute("""
            SELECT customer_id, email, first_name, last_name, phone, city,
                   consent_marketing, consent_analytics, created_at, deleted_at
            FROM customers
            WHERE email ILIKE %s
            LIMIT 10
        """, [f"%{email}%"])
        
        customers = [dict(row) for row in cursor.fetchall()]
        
        return _response(200, {
            "customers": customers,
            "count": len(customers)
        })
        
    except Exception as e:
        print(f"Error searching by email: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def lambda_handler(event, context):
    """Main Lambda handler for admin operations"""
    try:
        http_method = event.get('requestContext', {}).get('http', {}).get('method', 'GET')
        path = event.get('requestContext', {}).get('http', {}).get('path', '')
        path_params = event.get('pathParameters') or {}
        query_params = event.get('queryStringParameters') or {}
        
        # Route to appropriate handler
        if http_method == 'GET':
            if '/admin/customers' in path and path_params.get('id'):
                return handle_get_customer_details(path_params['id'])
            elif '/admin/customers' in path:
                return handle_list_customers(query_params)
            elif '/admin/stats' in path:
                return handle_get_statistics()
            elif '/admin/search' in path:
                email = query_params.get('email', '')
                if email:
                    return handle_search_by_email(email)
                else:
                    return _response(400, {"error": "Email parameter required"})
        
        return _response(404, {"error": "Not found"})
        
    except Exception as e:
        print(f"Unhandled error: {e}")
        return _response(500, {"error": "Internal server error"})
