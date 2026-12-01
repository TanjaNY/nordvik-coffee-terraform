import json
import os
import boto3
import psycopg2
from psycopg2.extras import RealDictCursor
from datetime import datetime, timedelta
import uuid
import re

# AWS clients
# generate_db_auth_token signs locally (no network call), so no VPC endpoint is needed
rds_client = boto3.client('rds')

DB_HOST = os.environ['DB_HOST']
DB_PORT = int(os.environ.get('DB_PORT', '5432'))
DB_NAME = os.environ['DB_NAME']
DB_USER = os.environ['DB_USER']

# Cache database connection
db_connection = None

def get_db_connection():
    """Get or create database connection using IAM database authentication"""
    global db_connection
    if db_connection is None or db_connection.closed:
        token = rds_client.generate_db_auth_token(
            DBHostname=DB_HOST,
            Port=DB_PORT,
            DBUsername=DB_USER
        )
        db_connection = psycopg2.connect(
            host=DB_HOST,
            port=DB_PORT,
            database=DB_NAME,
            user=DB_USER,
            password=token,  # short-lived (15 min) IAM token, only used to open the connection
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

def log_audit(cursor, customer_id, action, details=None):
    """Log action for GDPR audit trail"""
    cursor.execute("""
        INSERT INTO audit_logs (customer_id, action, performed_by, details)
        VALUES (%s, %s, %s, %s)
    """, [customer_id, action, 'customer', json.dumps(details) if details else None])

def reset_db_connection():
    """Drop the cached connection so the next call reconnects (e.g. after RDS restart)"""
    global db_connection
    try:
        if db_connection is not None:
            db_connection.close()
    except Exception:
        pass
    db_connection = None

def insert_registration(reg):
    """
    Insert a queued registration into RDS.
    Returns 'created' or 'duplicate'. Raises on database errors (message is retried).
    Idempotent: a redelivered message with the same customerId is treated as duplicate.
    """
    email = reg['email']
    customer_id = reg['customerId']
    conn = get_db_connection()
    cursor = conn.cursor(cursor_factory=RealDictCursor)
    try:
        cursor.execute(
            "SELECT customer_id FROM customers WHERE (email = %s AND deleted_at IS NULL) OR customer_id = %s",
            [email, customer_id]
        )
        if cursor.fetchone():
            conn.rollback()
            return 'duplicate'

        data_retention_expires_at = datetime.utcnow() + timedelta(days=730)  # 2 years GDPR retention
        cursor.execute("""
            INSERT INTO customers (
                customer_id, email, first_name, last_name,
                phone, address_line1, city, postal_code, country,
                consent_marketing, consent_analytics, consent_date,
                data_retention_expires_at
            ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        """, [
            customer_id, email, reg['firstName'], reg['lastName'],
            reg.get('phone'), reg.get('address'), reg.get('city'),
            reg.get('postalCode'), reg.get('country', 'DE'),
            reg.get('consentMarketing', False), reg.get('consentAnalytics', False),
            reg.get('submittedAt'),  # consent was given at submission time
            data_retention_expires_at
        ])
        log_audit(cursor, customer_id, 'CREATE', {'email': email, 'via': 'queue',
                                                  'submittedAt': reg.get('submittedAt')})
        conn.commit()
        return 'created'
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    finally:
        cursor.close()

def handle_sqs_batch(event):
    """Process queued registrations. Failed messages are retried (RDS may be stopped)."""
    failures = []
    for record in event['Records']:
        try:
            reg = json.loads(record['body'])
            result = insert_registration(reg)
            print(f"Registration {reg.get('customerId')}: {result}")
        except psycopg2.OperationalError as e:
            # Database not reachable (stopped / starting): retry this and all remaining messages later
            print(f"Database unavailable, will retry: {e}")
            reset_db_connection()
            idx = event['Records'].index(record)
            failures.extend({"itemIdentifier": r['messageId']} for r in event['Records'][idx:])
            break
        except Exception as e:
            print(f"Error processing message {record['messageId']}: {e}")
            reset_db_connection()
            failures.append({"itemIdentifier": record['messageId']})
    return {"batchItemFailures": failures}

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
        
        if 'firstName' in body:
            updates.append("first_name = %s")
            params.append(body['firstName'])
        if 'lastName' in body:
            updates.append("last_name = %s")
            params.append(body['lastName'])
        if 'phone' in body:
            updates.append("phone = %s")
            params.append(body['phone'])
        if 'address' in body:
            updates.append("address_line1 = %s")
            params.append(body['address'])
        if 'city' in body:
            updates.append("city = %s")
            params.append(body['city'])
        if 'postalCode' in body:
            updates.append("postal_code = %s")
            params.append(body['postalCode'])
        
        if not updates:
            return _response(400, {"error": "No fields to update"})
        
        params.append(customer_id)
        query = f"UPDATE customers SET {', '.join(updates)} WHERE customer_id = %s"
        cursor.execute(query, params)
        
        log_audit(cursor, customer_id, 'UPDATE', {'fields': list(body.keys())})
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
        
        log_audit(cursor, customer_id, 'CONSENT_CHANGE', body)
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
    # SQS event source mapping: queued registrations
    if event.get('Records') and event['Records'][0].get('eventSource') == 'aws:sqs':
        return handle_sqs_batch(event)

    try:
        http_method = event.get('requestContext', {}).get('http', {}).get('method', 'GET')
        path = event.get('requestContext', {}).get('http', {}).get('path', '')
        path_params = event.get('pathParameters', {})
        body = json.loads(event.get('body', '{}')) if event.get('body') else {}
        
        customer_id = path_params.get('id')
        
        # Route to appropriate handler
        # POST /customers is handled by the intake Lambda (queue), not here
        if http_method == 'GET' and customer_id:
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
