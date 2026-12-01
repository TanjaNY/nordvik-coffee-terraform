"""
One-time database initialization script
Run this as a Lambda function to create the database schema
"""
import json
import os
import boto3
import psycopg2
from psycopg2 import sql

secrets_client = boto3.client('secretsmanager')

def get_db_secret():
    """Get database credentials from Secrets Manager"""
    secret_arn = os.environ['DB_SECRET_ARN']
    response = secrets_client.get_secret_value(SecretId=secret_arn)
    return json.loads(response['SecretString'])

def lambda_handler(event, context):
    """Initialize database schema"""
    try:
        secret = get_db_secret()
        
        # Connect to database
        conn = psycopg2.connect(
            host=secret['host'],
            port=secret['port'],
            database=secret['dbname'],
            user=secret['username'],
            password=secret['password'],
            sslmode='require',
            connect_timeout=10
        )
        cursor = conn.cursor()
        
        # Create customers table
        cursor.execute("""
            CREATE TABLE IF NOT EXISTS customers (
                customer_id UUID PRIMARY KEY,
                email VARCHAR(255) UNIQUE NOT NULL,
                first_name VARCHAR(100) NOT NULL,
                last_name VARCHAR(100) NOT NULL,
                phone VARCHAR(20),
                address_line1 VARCHAR(255),
                city VARCHAR(100),
                postal_code VARCHAR(20),
                country VARCHAR(2) DEFAULT 'DE',
                
                -- GDPR consent tracking
                consent_marketing BOOLEAN DEFAULT FALSE,
                consent_analytics BOOLEAN DEFAULT FALSE,
                consent_date TIMESTAMP,
                
                -- GDPR data retention
                data_retention_expires_at TIMESTAMP,
                anonymized BOOLEAN DEFAULT FALSE,
                
                -- Timestamps
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                deleted_at TIMESTAMP,
                
                -- Indexes for GDPR compliance
                CONSTRAINT email_not_empty CHECK (email <> '')
            );
        """)
        
        # Create audit logs table
        cursor.execute("""
            CREATE TABLE IF NOT EXISTS audit_logs (
                log_id SERIAL PRIMARY KEY,
                customer_id UUID NOT NULL,
                action VARCHAR(50) NOT NULL,  -- CREATE, READ, UPDATE, DELETE, EXPORT, CONSENT_CHANGE
                performed_by VARCHAR(100),    -- system, customer, admin
                details JSONB,
                timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                
                FOREIGN KEY (customer_id) REFERENCES customers(customer_id) ON DELETE CASCADE
            );
        """)
        
        # Create indexes
        cursor.execute("CREATE INDEX IF NOT EXISTS idx_customers_email ON customers(email);")
        cursor.execute("CREATE INDEX IF NOT EXISTS idx_customers_deleted_at ON customers(deleted_at);")
        cursor.execute("CREATE INDEX IF NOT EXISTS idx_audit_logs_customer_id ON audit_logs(customer_id);")
        cursor.execute("CREATE INDEX IF NOT EXISTS idx_audit_logs_timestamp ON audit_logs(timestamp);")
        
        # Create updated_at trigger
        cursor.execute("""
            CREATE OR REPLACE FUNCTION update_updated_at_column()
            RETURNS TRIGGER AS $$
            BEGIN
                NEW.updated_at = CURRENT_TIMESTAMP;
                RETURN NEW;
            END;
            $$ language 'plpgsql';
        """)
        
        cursor.execute("""
            DROP TRIGGER IF EXISTS update_customers_updated_at ON customers;
            CREATE TRIGGER update_customers_updated_at
            BEFORE UPDATE ON customers
            FOR EACH ROW
            EXECUTE FUNCTION update_updated_at_column();
        """)
        
        # IAM-authenticated application user for the customers Lambda (idempotent)
        app_user = os.environ.get('DB_APP_USER', 'app_user')
        cursor.execute("""
            DO $$
            BEGIN
                IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = %s) THEN
                    EXECUTE format('CREATE ROLE %%I LOGIN', %s);
                END IF;
            END
            $$;
        """, [app_user, app_user])
        cursor.execute(sql.SQL("GRANT rds_iam TO {}").format(sql.Identifier(app_user)))
        cursor.execute(sql.SQL(
            "GRANT SELECT, INSERT, UPDATE, DELETE ON customers, audit_logs TO {}"
        ).format(sql.Identifier(app_user)))
        cursor.execute(sql.SQL(
            "GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO {}"
        ).format(sql.Identifier(app_user)))

        conn.commit()
        cursor.close()
        conn.close()
        
        return {
            "statusCode": 200,
            "body": json.dumps({
                "message": "Database initialized successfully",
                "tables": ["customers", "audit_logs"],
                "indexes": 4,
                "triggers": 1,
                "app_user": app_user
            })
        }
        
    except Exception as e:
        print(f"Error initializing database: {e}")
        return {
            "statusCode": 500,
            "body": json.dumps({"error": str(e)})
        }
