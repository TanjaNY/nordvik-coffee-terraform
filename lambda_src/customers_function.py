import json
import os
import boto3
import psycopg2
from psycopg2.extras import RealDictCursor
from datetime import datetime, timedelta
import uuid
import re

# AWS clients
secrets_client = boto3.client('secretsmanager')

# Cache database connection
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

def validate_email(email):
    """Validate email format"""
    pattern = r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$'
    return re.match(pattern, email) is not None

# --- Input validation -------------------------------------------------------
# Every field is user-supplied and later shown in the admin dashboard, so we
# enforce types and maximum lengths before anything reaches the database.
FIELD_LIMITS = {
    'firstName': 100,
    'lastName': 100,
    'phone': 30,
    'address': 200,
    'city': 100,
    'postalCode': 20,
}
UUID_RE = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
COUNTRY_RE = re.compile(r'^[A-Z]{2}$')
CONTROL_CHARS_RE = re.compile(r'[\x00-\x1f\x7f]')


def clean_text(body, key):
    """Return (value, error). Missing/None -> (None, None)."""
    value = body.get(key)
    if value is None:
        return None, None
    if not isinstance(value, str):
        return None, f"{key} must be a string"
    value = CONTROL_CHARS_RE.sub('', value).strip()
    if len(value) > FIELD_LIMITS[key]:
        return None, f"{key} must be at most {FIELD_LIMITS[key]} characters"
    return value, None


def is_valid_uuid(value):
    return isinstance(value, str) and UUID_RE.match(value.lower()) is not None


def log_audit(cursor, customer_id, action, details=None):
    """Log action for GDPR audit trail"""
    cursor.execute("""
        INSERT INTO audit_logs (customer_id, action, performed_by, details)
        VALUES (%s, %s, %s, %s)
    """, [customer_id, action, 'customer', json.dumps(details) if details else None])

def handle_create_customer(body):
    """POST /customers - Create new customer"""
    try:
        # Validate required fields
        email = body.get('email', '')
        if not isinstance(email, str):
            return _response(400, {"error": "Valid email is required"})
        email = email.strip().lower()
        if not email or len(email) > 254 or not validate_email(email):
            return _response(400, {"error": "Valid email is required"})

        fields = {}
        for key in FIELD_LIMITS:
            value, error = clean_text(body, key)
            if error:
                return _response(400, {"error": error})
            fields[key] = value

        first_name = fields['firstName']
        last_name = fields['lastName']
        if not first_name or not last_name:
            return _response(400, {"error": "First name and last name are required"})

        country = body.get('country', 'DE')
        if not isinstance(country, str) or not COUNTRY_RE.match(country.upper()):
            return _response(400, {"error": "country must be a 2-letter ISO code"})
        country = country.upper()

        # GDPR: Consent fields (must be real booleans)
        consent_marketing = body.get('consentMarketing', False)
        consent_analytics = body.get('consentAnalytics', False)
        if not isinstance(consent_marketing, bool) or not isinstance(consent_analytics, bool):
            return _response(400, {"error": "Consent values must be true or false"})
        
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        # Check if email already exists
        cursor.execute("SELECT customer_id FROM customers WHERE email = %s AND deleted_at IS NULL", [email])
        if cursor.fetchone():
            return _response(409, {"error": "Email already registered"})
        
        # Create customer
        customer_id = str(uuid.uuid4())
        data_retention_expires_at = datetime.utcnow() + timedelta(days=730)  # 2 years GDPR retention
        
        cursor.execute("""
            INSERT INTO customers (
                customer_id, email, first_name, last_name,
                phone, address_line1, city, postal_code, country,
                consent_marketing, consent_analytics, consent_date,
                data_retention_expires_at
            ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, NOW(), %s)
        """, [
            customer_id, email, first_name, last_name,
            fields['phone'], fields['address'], fields['city'],
            fields['postalCode'], country,
            consent_marketing, consent_analytics,
            data_retention_expires_at
        ])
        
        log_audit(cursor, customer_id, 'CREATE', {'email': email})
        conn.commit()
        
        return _response(201, {
            "customerId": customer_id,
            "email": email,
            "message": "Customer registered successfully"
        })
        
    except Exception as e:
        print(f"Error creating customer: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_get_customer(customer_id):
    """GET /customers/{id} - Get customer data"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        cursor.execute("""
            SELECT customer_id, email, first_name, last_name, phone,
                   address_line1, city, postal_code, country,
                   consent_marketing, consent_analytics, consent_date,
                   created_at, updated_at
            FROM customers
            WHERE customer_id = %s AND deleted_at IS NULL
        """, [customer_id])
        
        customer = cursor.fetchone()
        if not customer:
            return _response(404, {"error": "Customer not found"})
        
        log_audit(cursor, customer_id, 'READ', None)
        conn.commit()
        
        return _response(200, dict(customer))
        
    except Exception as e:
        print(f"Error getting customer: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_update_customer(customer_id, body):
    """PUT /customers/{id} - Update customer data"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        # Check customer exists
        cursor.execute("SELECT customer_id FROM customers WHERE customer_id = %s AND deleted_at IS NULL", [customer_id])
        if not cursor.fetchone():
            return _response(404, {"error": "Customer not found"})
        
        # Build update query dynamically
        updates = []
        params = []
        
        columns = {
            'firstName': 'first_name',
            'lastName': 'last_name',
            'phone': 'phone',
            'address': 'address_line1',
            'city': 'city',
            'postalCode': 'postal_code',
        }
        for key, column in columns.items():
            if key not in body:
                continue
            value, error = clean_text(body, key)
            if error:
                return _response(400, {"error": error})
            if key in ('firstName', 'lastName') and not value:
                return _response(400, {"error": f"{key} cannot be empty"})
            # Column names come from the fixed dict above, never from input
            updates.append(f"{column} = %s")
            params.append(value)

        if not updates:
            return _response(400, {"error": "No fields to update"})
        
        params.append(customer_id)
        query = f"UPDATE customers SET {', '.join(updates)} WHERE customer_id = %s"
        cursor.execute(query, params)
        
        log_audit(cursor, customer_id, 'UPDATE', {'fields': [k for k in columns if k in body]})
        conn.commit()
        
        return _response(200, {"message": "Customer updated successfully"})
        
    except Exception as e:
        print(f"Error updating customer: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_delete_customer(customer_id):
    """DELETE /customers/{id} - GDPR Right to Erasure (soft delete + anonymize)"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        # Anonymize personal data
        cursor.execute("""
            UPDATE customers
            SET email = CONCAT('deleted_', customer_id, '@anonymized.local'),
                first_name = 'DELETED',
                last_name = 'DELETED',
                phone = NULL,
                address_line1 = NULL,
                city = NULL,
                postal_code = NULL,
                anonymized = TRUE,
                deleted_at = NOW()
            WHERE customer_id = %s AND deleted_at IS NULL
        """, [customer_id])
        
        if cursor.rowcount == 0:
            return _response(404, {"error": "Customer not found or already deleted"})
        
        log_audit(cursor, customer_id, 'DELETE', {'reason': 'GDPR erasure request'})
        conn.commit()
        
        return _response(200, {"message": "Customer data deleted successfully"})
        
    except Exception as e:
        print(f"Error deleting customer: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_export_customer(customer_id):
    """POST /customers/{id}/export - GDPR Right to Access (data export)"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        # Get customer data
        cursor.execute("""
            SELECT * FROM customers
            WHERE customer_id = %s AND deleted_at IS NULL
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
        """, [customer_id])
        audit_logs = cursor.fetchall()
        
        export_data = {
            "exportDate": datetime.utcnow().isoformat(),
            "personalData": dict(customer),
            "auditHistory": [dict(log) for log in audit_logs],
            "gdprNotice": "This export contains all personal data we hold about you."
        }
        
        log_audit(cursor, customer_id, 'EXPORT', None)
        conn.commit()
        
        return _response(200, export_data)
        
    except Exception as e:
        print(f"Error exporting customer data: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def handle_update_consent(customer_id, body):
    """PUT /customers/{id}/consent - Update consent preferences"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor(cursor_factory=RealDictCursor)
        
        consent_marketing = body.get('consentMarketing')
        consent_analytics = body.get('consentAnalytics')
        for v in (consent_marketing, consent_analytics):
            if v is not None and not isinstance(v, bool):
                return _response(400, {"error": "Consent values must be true or false"})
        
        updates = []
        params = []
        
        if consent_marketing is not None:
            updates.append("consent_marketing = %s")
            params.append(consent_marketing)
        if consent_analytics is not None:
            updates.append("consent_analytics = %s")
            params.append(consent_analytics)
        
        if not updates:
            return _response(400, {"error": "No consent fields provided"})
        
        updates.append("consent_date = NOW()")
        params.append(customer_id)
        
        query = f"UPDATE customers SET {', '.join(updates)} WHERE customer_id = %s AND deleted_at IS NULL"
        cursor.execute(query, params)
        
        if cursor.rowcount == 0:
            return _response(404, {"error": "Customer not found"})
        
        log_audit(cursor, customer_id, 'CONSENT_CHANGE', {k: body[k] for k in ('consentMarketing', 'consentAnalytics') if k in body})
        conn.commit()
        
        return _response(200, {"message": "Consent preferences updated"})
        
    except Exception as e:
        print(f"Error updating consent: {e}")
        return _response(500, {"error": "Internal server error"})
    finally:
        if 'cursor' in locals():
            cursor.close()

def lambda_handler(event, context):
    """Main Lambda handler"""
    try:
        http_method = event.get('requestContext', {}).get('http', {}).get('method', 'GET')
        path = event.get('requestContext', {}).get('http', {}).get('path', '')
        path_params = event.get('pathParameters', {})
        path_params = path_params or {}
        try:
            body = json.loads(event.get('body') or '{}')
        except (json.JSONDecodeError, TypeError):
            return _response(400, {"error": "Invalid JSON body"})
        if not isinstance(body, dict):
            return _response(400, {"error": "JSON body must be an object"})

        customer_id = path_params.get('id')
        if customer_id is not None and not is_valid_uuid(customer_id):
            # Malformed ids never reach the database
            return _response(404, {"error": "Customer not found"})
        
        # Route to appropriate handler
        if http_method == 'POST' and path == '/customers':
            return handle_create_customer(body)
        elif http_method == 'GET' and customer_id:
            return handle_get_customer(customer_id)
        elif http_method == 'PUT' and customer_id and 'consent' in path:
            return handle_update_consent(customer_id, body)
        elif http_method == 'PUT' and customer_id:
            return handle_update_customer(customer_id, body)
        elif http_method == 'DELETE' and customer_id:
            return handle_delete_customer(customer_id)
        elif http_method == 'POST' and 'export' in path:
            return handle_export_customer(customer_id)
        else:
            return _response(404, {"error": "Not found"})
            
    except Exception as e:
        print(f"Unhandled error: {e}")
        return _response(500, {"error": "Internal server error"})
