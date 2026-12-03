# Admin Dashboard: Security Status and Production Recommendation

> ⚠️ **The admin dashboard in this repository is built for teaching. It is NOT
> secure enough for production use with real customer data.**
> Use it only with test data. Before real customers register, implement the
> production setup described below.

---

## 1. Current setup (educational)

| Area | How it works today |
|---|---|
| Login | One shared bearer token for everyone, stored in Secrets Manager, checked by a Lambda authorizer on `/admin/*` |
| Browser | Token is typed in once and kept in `sessionStorage` for the tab |
| Permissions | Anyone with the token can read, edit, delete and export **all** customers |
| Audit | Database audit log records actions as `customer`, not *which* admin did it |
| Customer self-service | `GET/PUT/DELETE /customers/{id}` work for anyone who knows the customer's UUID |
| Edge protection | API Gateway throttling (10 rps / burst 20); no WAF |
| Exposure | Dashboard and admin API are reachable from the whole internet |

This is acceptable for a class with test data, because it keeps the setup
simple (no user management) while still blocking anonymous access.

## 2. Why this is not production-ready

1. **Shared secret instead of identities.** Everyone uses the same token. You
   cannot tell who did what, cannot remove one person's access without
   rotating it for everybody, and a leaked token (chat, screenshot, notes)
   gives full access until it is rotated.
2. **No multi-factor authentication** and no account lockout.
3. **No expiry.** The token is valid until someone rotates it manually.
4. **All-or-nothing permissions.** Reading, editing, deleting and bulk export
   of personal data are all allowed with the same token. GDPR requires access
   to be limited to what each person needs (Art. 5, 25, 32).
5. **No personal audit trail.** Required to answer "who accessed this
   customer's data?" in a GDPR request or incident.
6. **Token readable by JavaScript.** If an XSS bug is ever introduced,
   `sessionStorage` can be read and the token stolen. (All output is escaped
   today, but there is no second line of defence such as a Content Security
   Policy.)
7. **Customer endpoints protected only by an unguessable ID.** Whoever
   obtains a customer's UUID (logs, browser history, shared device) can read
   or delete that customer's data.
8. **Admin surface on the public internet** with no WAF, IP restriction or
   anomaly alerting.

## 3. Recommended production solution

### 3.1 Identity: real user accounts with MFA

Use an OpenID Connect identity provider and let **API Gateway validate JWTs**
with its built-in JWT authorizer (no custom auth code to maintain):

- **Amazon Cognito User Pool** (AWS-native), *or*
- your organisation's existing IdP (**Microsoft Entra ID, Google Workspace,
  Okta**), which gives you single sign-on and central offboarding.

Settings:

- MFA **required** (TOTP or passkeys), strong password policy, lockout
- Self-sign-up **disabled**; admins are invited
- Short-lived tokens: access token 15–60 min, refresh token ≤ 8 h
- Browser login via **Authorization Code flow with PKCE** (hosted login page);
  no passwords handled by the dashboard itself

```hcl
resource "aws_apigatewayv2_authorizer" "admin_jwt" {
  api_id           = aws_apigatewayv2_api.reviews.id
  name             = "admin-jwt"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    issuer   = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.admins.id}"
    audience = [aws_cognito_user_pool_client.dashboard.id]
  }
}

resource "aws_apigatewayv2_route" "admin_customers_list" {
  # ...
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.admin_jwt.id
  authorization_scopes = ["admin/customers.read"]
}
```

### 3.2 Authorization: least privilege per role

| Group | Allowed |
|---|---|
| `support` | search and view single customers (masked phone/address) |
| `admin` | + edit customers |
| `dpo` (data protection officer) | + GDPR erasure and export |

- Enforce per route with **scopes** (`authorization_scopes`) and additionally
  check the group claim inside the Lambda.
- **No bulk "list all customers" + CSV export** for normal roles; if needed,
  make it a separate, logged, `dpo`-only action.

### 3.3 Audit trail per person

- Write the JWT `sub`/email into `audit_logs.performed_by` for every admin
  read, update, delete and export.
- Enable **API Gateway access logs** and keep **CloudTrail** on; retain logs
  according to your GDPR retention policy.

### 3.4 Customer self-service with verified identity

Replace "knowing the UUID" with proof of identity:

- Customer requests access → **one-time magic link / code by email** (Amazon
  SES), valid 15 min → short-lived session token
- or a separate Cognito user pool for customers.

### 3.5 Edge and network protection

- **AWS WAF** on the admin CloudFront distribution and the API:
  AWS managed rule groups (Common, Known bad inputs), rate-based rules, and an
  **IP allowlist** (office/VPN) for `admin.*` and `/admin/*`.
- Even better: don't expose the dashboard publicly at all. Use
  **AWS Verified Access** or a VPN in front of it.
- Split the admin API into its **own API Gateway** so public and admin traffic
  have separate throttling, logging and WAF rules.

### 3.6 Browser hardening

CloudFront **response headers policy** for the dashboard:

- `Content-Security-Policy: default-src 'self'; connect-src https://<api-domain> https://<idp-domain>; frame-ancestors 'none'`
- `Strict-Transport-Security`, `X-Content-Type-Options: nosniff`,
  `Referrer-Policy: no-referrer`
- Keep tokens in memory only (not `localStorage`/`sessionStorage`).

### 3.7 Monitoring and alerting

- CloudWatch alarms on spikes of 401/403/429 on `/admin/*`, on failed logins
  (Cognito threat protection in the Plus tier, or your IdP's risk detection), and on exports/deletes.
- Notify via SNS/email.

## 4. Production checklist

- [ ] OIDC login (Cognito or company IdP) with MFA enforced
- [ ] JWT authorizer with scopes on every `/admin/*` route
- [ ] Roles: support / admin / dpo; bulk export restricted
- [ ] `performed_by` = real user in audit log; access logs + CloudTrail
- [ ] Customer self-service via email verification, not UUID only
- [ ] WAF with managed rules, rate limits and admin IP allowlist (or Verified Access/VPN)
- [ ] Separate admin API
- [ ] CSP and security headers on the dashboard
- [ ] Alarms on auth failures, exports and deletions
- [ ] Remove the shared token authorizer (`admin_auth.tf`)

Estimated extra cost for a small admin team:

- **Cognito** (Lite/Essentials tier): free up to 10,000 monthly active users
  who sign in directly; users federated from a company IdP via SAML/OIDC are
  free only up to 50 per month. Risk-based sign-in protection needs the Plus
  tier, which has no free tier.
- **AWS WAF**: about $5/month per web ACL + $1 per rule + $0.60 per million
  requests.
- **Verified Access** is billed per hour and endpoint and costs considerably
  more; a WAF IP allowlist is the budget option.

Check the current AWS pricing pages before deciding.
