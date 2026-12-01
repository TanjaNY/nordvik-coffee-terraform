"""
Registration intake (runs outside the VPC, always available).

POST /customers -> validate input -> enqueue in SQS -> 202 Accepted.
The customers Lambda consumes the queue and writes to RDS whenever the
database is running (RDS is stopped nights/weekends by the scheduler).
"""
import json
import os
import re
import uuid
from datetime import datetime, timezone

import boto3

sqs = boto3.client('sqs')
QUEUE_URL = os.environ['QUEUE_URL']

EMAIL_RE = re.compile(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')

# Only these fields are accepted from the frontend
ALLOWED_FIELDS = {
    'email': 255, 'firstName': 100, 'lastName': 100, 'phone': 20,
    'address': 255, 'city': 100, 'postalCode': 20, 'country': 2,
}


def _response(status_code, body_obj):
    return {
        "statusCode": status_code,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body_obj),
    }


def lambda_handler(event, context):
    try:
        body = json.loads(event.get('body') or '{}')
    except json.JSONDecodeError:
        return _response(400, {"error": "Invalid JSON"})

    if not isinstance(body, dict):
        return _response(400, {"error": "Invalid request body"})

    payload = {}
    for field, max_len in ALLOWED_FIELDS.items():
        value = body.get(field)
        if value is None:
            continue
        if not isinstance(value, str):
            return _response(400, {"error": f"{field} must be a string"})
        value = value.strip()
        if len(value) > max_len:
            return _response(400, {"error": f"{field} is too long (max {max_len})"})
        if value:
            payload[field] = value

    email = payload.get('email', '').lower()
    if not email or not EMAIL_RE.match(email):
        return _response(400, {"error": "Valid email is required"})
    payload['email'] = email

    if not payload.get('firstName') or not payload.get('lastName'):
        return _response(400, {"error": "First name and last name are required"})

    payload['consentMarketing'] = body.get('consentMarketing') is True
    payload['consentAnalytics'] = body.get('consentAnalytics') is True
    payload['customerId'] = str(uuid.uuid4())
    payload['submittedAt'] = datetime.now(timezone.utc).isoformat()

    try:
        sqs.send_message(QueueUrl=QUEUE_URL, MessageBody=json.dumps(payload))
    except Exception as e:
        print(f"Error enqueuing registration: {e}")
        return _response(500, {"error": "Registration temporarily unavailable"})

    return _response(202, {
        "customerId": payload['customerId'],
        "status": "queued",
        "message": "Registration received",
    })
