import json, os, sys, types, importlib, unittest

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'lambda_src')
sys.path.insert(0, SRC)
os.environ.update(DB_SECRET_ARN='db', ADMIN_TOKEN_SECRET_ARN='tok')

class FakeSecrets:
    def get_secret_value(self, SecretId):
        if SecretId == 'tok':
            return {'SecretString': 'S3cretToken\n'}
        return {'SecretString': json.dumps(dict(host='h', port=5432, dbname='d', username='u', password='p'))}
sys.modules['boto3'] = types.SimpleNamespace(client=lambda *_a, **_k: FakeSecrets())

class FakeCursor:
    def __init__(self, db): self.db = db; self.rowcount = 1; self._one = None; self._all = []
    def execute(self, sql, params=None):
        self.db.queries.append((' '.join(sql.split()), params))
        s = sql.upper()
        if 'SELECT CUSTOMER_ID FROM CUSTOMERS WHERE EMAIL' in s:
            self._one = {'customer_id': 'x'} if params[0] in self.db.existing else None
        elif 'SELECT CUSTOMER_ID FROM CUSTOMERS WHERE CUSTOMER_ID' in s:
            self._one = {'customer_id': params[0]}
        elif 'COUNT(*)' in s:
            self._one = {'total': 0}
        else:
            self._one = None; self._all = []
    def fetchone(self): return self._one
    def fetchall(self): return self._all
    def close(self): pass

class FakeConn:
    closed = False
    def __init__(self): self.queries = []; self.existing = set()
    def cursor(self, cursor_factory=None): return FakeCursor(self)
    def commit(self): pass

DB = FakeConn()
psycopg2 = types.ModuleType('psycopg2'); psycopg2.connect = lambda **k: DB
extras = types.ModuleType('psycopg2.extras'); extras.RealDictCursor = object
psycopg2.extras = extras
sys.modules['psycopg2'] = psycopg2; sys.modules['psycopg2.extras'] = extras

customers = importlib.import_module('customers_function')
admin = importlib.import_module('admin_function')
authz = importlib.import_module('admin_authorizer')

UID = '3f2b8c1e-7a4d-4e2b-9c1a-0123456789ab'
def ev(method, path, body=None, pid=None, raw=None, qs=None):
    return {'requestContext': {'http': {'method': method, 'path': path}},
            'pathParameters': {'id': pid} if pid else None,
            'queryStringParameters': qs,
            'body': raw if raw is not None else (json.dumps(body) if body is not None else None)}
def call(mod, e):
    r = mod.lambda_handler(e, None); return r['statusCode'], json.loads(r['body'])

GOOD = {'email': 'anna@example.com', 'firstName': 'Anna', 'lastName': 'Berg', 'consentMarketing': True, 'consentAnalytics': False}

class Authorizer(unittest.TestCase):
    def t(self, headers): return authz.lambda_handler({'headers': headers}, None)['isAuthorized']
    def test_valid(self): self.assertTrue(self.t({'authorization': 'Bearer S3cretToken'}))
    def test_case_insensitive_header(self): self.assertTrue(self.t({'Authorization': 'bearer S3cretToken'}))
    def test_missing(self): self.assertFalse(self.t({}))
    def test_wrong(self): self.assertFalse(self.t({'authorization': 'Bearer nope'}))
    def test_no_bearer(self): self.assertFalse(self.t({'authorization': 'S3cretToken'}))
    def test_empty(self): self.assertFalse(self.t({'authorization': 'Bearer '}))
    def test_null_headers(self): self.assertFalse(authz.lambda_handler({'headers': None}, None)['isAuthorized'])

class Customers(unittest.TestCase):
    def setUp(self): DB.queries.clear(); DB.existing.clear()
    def test_create_ok(self):
        s, b = call(customers, ev('POST', '/customers', GOOD)); self.assertEqual(s, 201); self.assertIn('customerId', b)
    def test_xss_payload_stored_as_text_not_crash(self):
        s, _ = call(customers, ev('POST', '/customers', {**GOOD, 'firstName': '<img src=x onerror=alert(1)>'}))
        self.assertEqual(s, 201)  # stored verbatim, escaped on output by the dashboard
    def test_too_long(self):
        s, b = call(customers, ev('POST', '/customers', {**GOOD, 'firstName': 'A' * 101})); self.assertEqual(s, 400)
    def test_non_string(self):
        s, _ = call(customers, ev('POST', '/customers', {**GOOD, 'city': {'$ne': 1}})); self.assertEqual(s, 400)
    def test_non_bool_consent(self):
        s, _ = call(customers, ev('POST', '/customers', {**GOOD, 'consentMarketing': 'yes'})); self.assertEqual(s, 400)
    def test_bad_country(self):
        s, _ = call(customers, ev('POST', '/customers', {**GOOD, 'country': 'Germany'})); self.assertEqual(s, 400)
    def test_bad_email(self):
        s, _ = call(customers, ev('POST', '/customers', {**GOOD, 'email': 'nope'})); self.assertEqual(s, 400)
    def test_missing_name(self):
        s, _ = call(customers, ev('POST', '/customers', {**GOOD, 'lastName': '  '})); self.assertEqual(s, 400)
    def test_invalid_json(self):
        s, _ = call(customers, ev('POST', '/customers', raw='{not json')); self.assertEqual(s, 400)
    def test_json_array_body(self):
        s, _ = call(customers, ev('POST', '/customers', raw='[1,2]')); self.assertEqual(s, 400)
    def test_malformed_id_never_hits_db(self):
        s, _ = call(customers, ev('GET', "/customers/1' OR '1'='1", pid="1' OR '1'='1"))
        self.assertEqual(s, 404); self.assertEqual(DB.queries, [])
    def test_update_only_whitelisted_columns(self):
        s, _ = call(customers, ev('PUT', f'/customers/{UID}', {'city': 'Berlin', 'is_admin': True, 'email = 1; --': 'x'}, pid=UID))
        self.assertEqual(s, 200)
        upd = [q for q, _ in DB.queries if q.startswith('UPDATE customers SET')][0]
        self.assertEqual(upd, 'UPDATE customers SET city = %s WHERE customer_id = %s')
    def test_update_too_long(self):
        s, _ = call(customers, ev('PUT', f'/customers/{UID}', {'phone': '1' * 31}, pid=UID)); self.assertEqual(s, 400)
    def test_consent_non_bool(self):
        s, _ = call(customers, ev('PUT', f'/customers/{UID}/consent', {'consentAnalytics': 1}, pid=UID)); self.assertEqual(s, 400)
    def test_consent_audit_logs_only_consent_fields(self):
        call(customers, ev('PUT', f'/customers/{UID}/consent', {'consentAnalytics': True, 'junk': '<script>'}, pid=UID))
        audit = [p for q, p in DB.queries if q.startswith('INSERT INTO audit_logs')][0]
        self.assertNotIn('junk', audit[3])

class Admin(unittest.TestCase):
    def setUp(self): DB.queries.clear()
    def test_limit_capped(self):
        s, _ = call(admin, ev('GET', '/admin/customers', qs={'limit': '999999', 'offset': '-5'})); self.assertEqual(s, 200)
        sel = [p for q, p in DB.queries if 'LIMIT %s OFFSET %s' in q][0]; self.assertEqual(sel[-2:], [1000, 0])
    def test_bad_limit(self):
        s, _ = call(admin, ev('GET', '/admin/customers', qs={'limit': 'abc'})); self.assertEqual(s, 400)

if __name__ == '__main__':
    unittest.main(verbosity=1)
