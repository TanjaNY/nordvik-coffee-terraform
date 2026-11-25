-- GDPR-Compliant Customer Database Schema
-- Database: nordvik_coffee

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Customers table
CREATE TABLE IF NOT EXISTS customers (
    customer_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email VARCHAR(255) UNIQUE NOT NULL,
    
    -- Personal data (encrypted at rest via RDS encryption)
    first_name VARCHAR(100),
    last_name VARCHAR(100),
    phone VARCHAR(20),
    address_line1 VARCHAR(255),
    address_line2 VARCHAR(255),
    city VARCHAR(100),
    postal_code VARCHAR(20),
    country VARCHAR(2) DEFAULT 'DE', -- ISO country code
    
    -- GDPR consent tracking
    consent_marketing BOOLEAN DEFAULT FALSE,
    consent_analytics BOOLEAN DEFAULT FALSE,
    consent_third_party BOOLEAN DEFAULT FALSE,
    consent_date TIMESTAMP,
    
    -- GDPR compliance fields
    data_retention_expires_at TIMESTAMP NOT NULL,
    anonymized BOOLEAN DEFAULT FALSE,
    deletion_requested_at TIMESTAMP,
    deleted_at TIMESTAMP, -- Soft delete
    
    -- Audit fields
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    last_login_at TIMESTAMP,
    ip_address INET, -- For audit trail
    
    -- Preferences
    preferred_language VARCHAR(5) DEFAULT 'en',
    newsletter_frequency VARCHAR(20), -- daily, weekly, monthly
    
    -- Email validation constraint
    CONSTRAINT valid_email CHECK (email ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Z|a-z]{2,}$')
);

-- Audit log table for GDPR compliance
CREATE TABLE IF NOT EXISTS audit_logs (
    log_id BIGSERIAL PRIMARY KEY,
    customer_id UUID REFERENCES customers(customer_id),
    action VARCHAR(50) NOT NULL, -- CREATE, READ, UPDATE, DELETE, EXPORT, CONSENT_CHANGE
    performed_by VARCHAR(100), -- system, customer, admin
    ip_address INET,
    user_agent TEXT,
    details JSONB, -- Additional context
    timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Indexes for performance
CREATE INDEX IF NOT EXISTS idx_customers_email ON customers(email);
CREATE INDEX IF NOT EXISTS idx_customers_deleted_at ON customers(deleted_at);
CREATE INDEX IF NOT EXISTS idx_customers_data_retention ON customers(data_retention_expires_at);
CREATE INDEX IF NOT EXISTS idx_audit_logs_customer_id ON audit_logs(customer_id);
CREATE INDEX IF NOT EXISTS idx_audit_logs_timestamp ON audit_logs(timestamp);
CREATE INDEX IF NOT EXISTS idx_audit_logs_action ON audit_logs(action);

-- Trigger to update updated_at automatically
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER update_customers_updated_at
    BEFORE UPDATE ON customers
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- Function to automatically anonymize expired data (GDPR data retention)
CREATE OR REPLACE FUNCTION anonymize_expired_data()
RETURNS void AS $$
BEGIN
    UPDATE customers
    SET 
        email = CONCAT('expired_', customer_id, '@anonymized.local'),
        first_name = 'EXPIRED',
        last_name = 'EXPIRED',
        phone = NULL,
        address_line1 = NULL,
        address_line2 = NULL,
        city = NULL,
        postal_code = NULL,
        anonymized = TRUE,
        deleted_at = CURRENT_TIMESTAMP
    WHERE data_retention_expires_at < CURRENT_TIMESTAMP
      AND deleted_at IS NULL
      AND anonymized = FALSE;
END;
$$ LANGUAGE plpgsql;

-- View for active (non-deleted) customers
CREATE OR REPLACE VIEW active_customers AS
SELECT 
    customer_id,
    email,
    first_name,
    last_name,
    phone,
    address_line1,
    city,
    postal_code,
    country,
    consent_marketing,
    consent_analytics,
    created_at,
    updated_at,
    last_login_at
FROM customers
WHERE deleted_at IS NULL AND anonymized = FALSE;

-- View for GDPR audit report
CREATE OR REPLACE VIEW gdpr_audit_summary AS
SELECT 
    DATE(timestamp) as audit_date,
    action,
    COUNT(*) as action_count
FROM audit_logs
GROUP BY DATE(timestamp), action
ORDER BY audit_date DESC, action;

-- Grant permissions (adjust as needed)
-- GRANT SELECT, INSERT, UPDATE ON customers TO app_user;
-- GRANT SELECT, INSERT ON audit_logs TO app_user;

-- Sample data for testing (remove in production)
-- INSERT INTO customers (
--     email, first_name, last_name, phone, city, country,
--     consent_marketing, consent_analytics, consent_date,
--     data_retention_expires_at
-- ) VALUES (
--     'test@example.com', 'Test', 'User', '+49123456789', 'Berlin', 'DE',
--     TRUE, TRUE, CURRENT_TIMESTAMP,
--     CURRENT_TIMESTAMP + INTERVAL '2 years'
-- );

-- Display table information
SELECT 
    'Customers table created with GDPR compliance features:' as info
UNION ALL
SELECT '- Encryption at rest (RDS KMS)'
UNION ALL
SELECT '- Soft delete with anonymization'
UNION ALL
SELECT '- Consent management'
UNION ALL
SELECT '- Audit logging'
UNION ALL
SELECT '- Data retention expiry'
UNION ALL
SELECT '- Automatic expired data anonymization function';
