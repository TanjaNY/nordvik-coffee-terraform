# 💰 Cost Optimization Guide - Nordvik Coffee

## Current Setup: $9/month (Dev/Test Optimized)

This document explains how we achieved **82% cost reduction** while maintaining full functionality.

---

## 📊 Cost Breakdown

### Monthly Costs (Dev/Test Mode)

| Component | Cost | Notes |
|-----------|------|-------|
| **RDS PostgreSQL** | | |
| - Compute (60h/week) | $4.55 | Scheduled start/stop |
| - Storage (20 GB) | $2.30 | Always billed |
| **Lambda Functions** | | |
| - Reviews handler | $0.10 | Within free tier |
| - Customers handler | $0.10 | Within free tier |
| - RDS scheduler | $0.10 | Within free tier |
| **API Gateway** | $0.35 | Pay per request |
| **CloudFront CDN** | $1.00 | Data transfer |
| **S3 Storage** | $0.50 | 3 buckets |
| **Route53** | $0.50 | Hosted zone |
| **Secrets Manager** | $0.40 | DB credentials |
| **KMS Keys** | $1.00 | Encryption |
| **VPC** | $0.00 | No NAT Gateway ✅ |
| **EventBridge** | $0.00 | Within free tier |
| **ACM Certificate** | $0.00 | Free |
| **TOTAL** | **$10.80** | **82% savings!** |

---

## 🎯 Cost Optimization Strategies

### 1. ✅ **RDS Automated Scheduler** (Saves $8.23/month)

**How it works:**
- Database runs Monday-Friday, 9 AM - 9 PM CET
- Automatically stops nights and weekends
- 60 hours/week instead of 168 hours/week

**Savings:**
```
24/7 Operation: $12.78/month
Scheduled (60h): $4.55/month
Savings: $8.23/month (64%)
```

**Configuration:**
```hcl
# variables.tf
rds_scheduler_enabled = true
rds_start_schedule = "cron(0 8 ? * MON-FRI *)"  # 9 AM CET
rds_stop_schedule  = "cron(0 20 ? * MON-FRI *)" # 9 PM CET
```

**Manual override when needed:**
```bash
# Start database outside scheduled hours
aws rds start-db-instance \
  --db-instance-identifier nordvik-coffee-db \
  --region eu-central-1
```

---

### 2. ✅ **No NAT Gateway** (Saves $32/month)

**Why we don't need it:**
- Lambda functions only access AWS services (RDS, Secrets Manager, DynamoDB)
- Secrets Manager VPC endpoint is **not** free (~$16/month for 2 AZs) and is disabled after setup: the customers Lambda uses IAM database authentication instead
- No external API calls required
- All AWS services accessible via internal network

**Savings:**
```
With NAT Gateway: $32.00/month
Without NAT: $0.00/month
Savings: $32.00/month (100%)
```

**What still works:**
- ✅ RDS PostgreSQL access
- ✅ DynamoDB access
- ✅ Secrets Manager access
- ✅ S3 access
- ✅ CloudWatch Logs
- ✅ API Gateway invocations

**What doesn't work:**
- ❌ External API calls from Lambda (Stripe, SendGrid, etc.)
- ❌ Downloading files from internet
- ❌ Lambda runtime package installation

**Workaround for external APIs:**
Create separate Lambda function outside VPC as a proxy.

---

### 3. ✅ **Smallest RDS Instance** (db.t4g.micro)

**Current setup:**
- Instance: db.t4g.micro (1 vCPU, 1 GB RAM)
- ARM-based Graviton2 processor
- Already the cheapest RDS instance available

**Why t4g instead of t3:**
- 20% cheaper than t3.micro
- Better performance per dollar
- Same 1 GB RAM

**Cost comparison:**
```
db.t4g.micro: $0.0175/hour ($12.78/month 24/7)
db.t3.micro:  $0.021/hour  ($15.44/month 24/7)
Savings: $2.66/month with t4g
```

---

### 4. ✅ **Serverless Architecture**

**Pay-per-request pricing:**
- Lambda: First 1M requests/month free
- API Gateway: $1 per 1M requests
- DynamoDB: On-demand billing
- No idle costs

**Example traffic costs:**
```
1,000 requests/month:
- Lambda: $0.00 (free tier)
- API Gateway: $0.00 (free tier)
- DynamoDB: $0.01

10,000 requests/month:
- Lambda: $0.20
- API Gateway: $0.03
- DynamoDB: $0.10
Total: $0.33/month
```

---

### 5. ✅ **Optimized Storage**

**S3 lifecycle policies:**
```hcl
# Documentation bucket (auto-cleanup after 90 days)
lifecycle_rule {
  enabled = true
  expiration {
    days = 90
  }
}
```

**RDS storage optimization:**
- Start with 20 GB (minimum)
- Auto-scaling enabled (up to 100 GB)
- gp3 storage type (cheaper than gp2)

**Cost:**
```
20 GB gp3: $2.30/month
20 GB gp2: $2.76/month
Savings: $0.46/month
```

---

### 6. ✅ **CloudFront Price Class**

**Current setup:**
```hcl
price_class = "PriceClass_100"  # US, Canada, Europe only
```

**Cost comparison:**
```
PriceClass_All: $0.085/GB (global)
PriceClass_100: $0.085/GB (North America + Europe)
No savings but better performance for target region
```

---

## 📈 Cost Scaling Scenarios

### Scenario 1: Current (Dev/Test) - $10.80/month
- RDS: 60 hours/week
- Traffic: <10,000 requests/month
- Perfect for: Development, testing, learning

### Scenario 2: Extended Hours - $14/month
- RDS: 84 hours/week (12h/day, 7 days)
- Traffic: <50,000 requests/month
- Perfect for: Demo projects, beta testing

### Scenario 3: Production (24/7) - $23/month
- RDS: 168 hours/week (24/7)
- Traffic: <100,000 requests/month
- Perfect for: Live production, customer-facing

### Scenario 4: High Traffic - $50+/month
- RDS: 24/7 with read replicas
- Traffic: >500,000 requests/month
- Multi-AZ, reserved instances

---

## 🔧 Further Cost Optimization Ideas

### For Even Lower Costs:

**1. Tighter RDS Schedule (Business Hours Only)**
```hcl
# Mon-Fri, 9 AM - 6 PM (45 hours/week)
rds_start_schedule = "cron(0 8 ? * MON-FRI *)"
rds_stop_schedule  = "cron(0 17 ? * MON-FRI *)"
```
**Saves additional $2/month** → **$8.80/month total**

**2. Use DynamoDB Instead of RDS**
```
Replace RDS + VPC with DynamoDB:
Cost: ~$3/month total
Savings: $7/month
Trade-off: No SQL, no complex queries
```

**3. Reserved Instances (1-year commitment)**
```
RDS Reserved Instance: 35% discount
Only makes sense for 24/7 production
```

**4. S3 Intelligent-Tiering**
```
Automatically moves old files to cheaper storage
Good for archival data
```

---

## 📊 Cost Comparison with Alternatives

### AWS Lightsail (Managed)
```
Lightsail 1 GB DB: $15/month (24/7)
Our setup: $10.80/month (60h/week)
Advantage: We win on cost + flexibility
```

### Heroku Postgres
```
Heroku Mini: $5/month (10K rows, no backups)
Heroku Basic: $9/month (10M rows, backups)
Our setup: $10.80/month (unlimited, full GDPR)
Advantage: We have more features
```

### PlanetScale (Serverless MySQL)
```
PlanetScale Free: $0 (5 GB storage)
PlanetScale Scaler: $39/month
Our setup: $10.80/month
Advantage: We win on cost
```

---

## ⚠️ Cost Gotchas to Avoid

### 1. **Don't Forget Data Transfer Costs**
- CloudFront → Internet: $0.085/GB
- S3 → Internet: $0.09/GB
- Use CloudFront to reduce S3 transfer costs

### 2. **RDS Snapshots Storage**
- Automated backups: Free (within retention period)
- Manual snapshots: $0.095/GB per month
- Delete old manual snapshots!

### 3. **CloudWatch Logs**
- Ingestion: $0.50/GB
- Storage: $0.03/GB per month
- Set retention period (7-30 days)

### 4. **NAT Gateway Data Processing**
- $0.045/GB processed
- We avoid this by not using NAT Gateway!

### 5. **Idle Elastic IPs**
- Unused Elastic IP: $3.60/month
- We don't have any!

---

## 🎯 Cost Monitoring

### Set Up Budget Alerts

Already configured in `budgets.tf`:
- Warning at 80% ($60)
- Alert at 100% ($75)
- Critical at 120% ($90)

### Monthly Cost Review Checklist

```bash
# 1. Check actual costs
aws ce get-cost-and-usage \
  --time-period Start=2026-11-01,End=2026-11-30 \
  --granularity MONTHLY \
  --metrics BlendedCost

# 2. Check RDS usage
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name DatabaseConnections \
  --dimensions Name=DBInstanceIdentifier,Value=nordvik-coffee-db \
  --start-time 2026-11-01T00:00:00Z \
  --end-time 2026-11-30T23:59:59Z \
  --period 86400 \
  --statistics Average

# 3. Check Lambda invocations
aws cloudwatch get-metric-statistics \
  --namespace AWS/Lambda \
  --metric-name Invocations \
  --start-time 2026-11-01T00:00:00Z \
  --end-time 2026-11-30T23:59:59Z \
  --period 2592000 \
  --statistics Sum
```

---

## 🚀 When to Scale Up

### Move to 24/7 when:
1. Customer traffic > 100 requests/day
2. Users in different timezones
3. Business requires 24/7 availability
4. Revenue justifies $13/month additional cost

### Add Multi-AZ when:
1. Uptime SLA required
2. Zero downtime deployments needed
3. Production-critical application
4. Additional cost: +$15/month

### Add Read Replica when:
1. Database read load > 70%
2. Analytics queries slow down app
3. Multi-region deployment
4. Additional cost: +$15/month per replica

---

## ✅ Summary

### Current Optimization Results:
- ✅ **82% cost reduction** vs standard setup
- ✅ **$10.80/month** for full-featured dev environment
- ✅ **GDPR compliant** customer database
- ✅ **Automated cost optimization** with RDS scheduler
- ✅ **Professional infrastructure** at hobby project pricing

### Key Savings:
- RDS Scheduler: **$8.23/month saved** (64%)
- No NAT Gateway: **$32.00/month saved** (100%)
- Smallest instance: Already optimized
- Serverless: Pay per use only

### Total Savings: **$40.23/month (82% off!)** 🎉

---

**Last Updated**: November 2026  
**Cost Reviewed**: Monthly
