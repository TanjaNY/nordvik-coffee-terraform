# RDS Automated Start/Stop Scheduler

## 💰 Cost Savings

### Without Scheduler (24/7 operation):
- **db.t4g.micro**: $12.78/month (730 hours)
- **Storage (20 GB)**: $2.30/month
- **Total**: **$15.08/month**

### With Scheduler (12 hours/day, weekdays only):
- **Active hours**: 60 hours/week × 4.33 weeks = **260 hours/month**
- **db.t4g.micro**: $0.0175/hour × 260 hours = **$4.55/month**
- **Storage (always billed)**: $2.30/month
- **Lambda + EventBridge**: $0.10/month
- **Total**: **$6.95/month**

### **💵 Savings: $8.13/month (54% reduction!)**

---

## 📅 Default Schedule

**Current timezone: UTC (adjust for your local time)**

| Event | Time (UTC) | Time (CET/CEST) | Days |
|-------|-----------|-----------------|------|
| **START** | 08:00 | 09:00 (CET) / 10:00 (CEST) | Mon-Fri |
| **STOP** | 20:00 | 21:00 (CET) / 22:00 (CEST) | Mon-Fri |

**Uptime**: 12 hours/day × 5 days = **60 hours/week**

**Database is STOPPED**:
- Nights (8 PM - 8 AM)
- Weekends (Friday 8 PM - Monday 8 AM)

---

## ⚙️ Configuration

### Change Schedule Times

Edit `variables.tf` or create `terraform.tfvars`:

```hcl
# Example: Run 6 AM - 10 PM UTC, 7 days/week
rds_start_schedule = "cron(0 6 ? * * *)"
rds_stop_schedule  = "cron(0 22 ? * * *)"
```

### Common Schedules

#### Business Hours (9 AM - 6 PM CET, Weekdays)
```hcl
rds_start_schedule = "cron(0 8 ? * MON-FRI *)"  # 9 AM CET
rds_stop_schedule  = "cron(0 17 ? * MON-FRI *)" # 6 PM CET
```

#### Extended Hours (7 AM - 11 PM, 7 days)
```hcl
rds_start_schedule = "cron(0 6 ? * * *)"  # Every day 7 AM CET
rds_stop_schedule  = "cron(0 22 ? * * *)" # Every day 11 PM CET
```

#### Development Hours (10 AM - 4 PM, Weekdays)
```hcl
rds_start_schedule = "cron(0 9 ? * MON-FRI *)"  # 10 AM CET
rds_stop_schedule  = "cron(0 15 ? * MON-FRI *)" # 4 PM CET
```

### Disable Scheduler (24/7 operation)

```hcl
rds_scheduler_enabled = false
```

---

## 🕐 Cron Expression Format

```
cron(Minutes Hours Day-of-month Month Day-of-week Year)
```

### Examples:

| Expression | Meaning |
|------------|---------|
| `cron(0 8 ? * MON-FRI *)` | 8 AM UTC, Monday to Friday |
| `cron(0 20 ? * * *)` | 8 PM UTC, every day |
| `cron(0 12 ? * SAT,SUN *)` | 12 PM UTC, weekends only |
| `cron(0 */6 ? * * *)` | Every 6 hours |

**Note**: Use `?` for day-of-month when using day-of-week

---

## 🚀 Manual Start/Stop

### Via AWS Console:
1. Go to [RDS Console](https://console.aws.amazon.com/rds)
2. Select `nordvik-coffee-db`
3. Click **Actions** → **Stop** or **Start**

### Via AWS CLI:

```bash
# Start database
aws rds start-db-instance \
  --db-instance-identifier nordvik-coffee-db \
  --region eu-central-1

# Stop database
aws rds stop-db-instance \
  --db-instance-identifier nordvik-coffee-db \
  --region eu-central-1

# Check status
aws rds describe-db-instances \
  --db-instance-identifier nordvik-coffee-db \
  --region eu-central-1 \
  --query 'DBInstances[0].DBInstanceStatus'
```

### Via Lambda (Test scheduler):

```bash
# Test START function
aws lambda invoke \
  --function-name nordvik-coffee-rds-scheduler \
  --region eu-central-1 \
  --payload '{"action":"start"}' \
  response.json

# Test STOP function
aws lambda invoke \
  --function-name nordvik-coffee-rds-scheduler \
  --region eu-central-1 \
  --payload '{"action":"stop"}' \
  response.json
```

---

## ⚠️ Important Notes

### 1. **RDS Stop Limitation**
RDS automatically **restarts after 7 days** if stopped manually. The scheduler will keep stopping it daily to prevent this.

### 2. **Application Behavior**
When RDS is stopped:
- ❌ Customer registration API will **fail**
- ❌ Lambda functions accessing database will **timeout**
- ✅ Rest of website (reviews, static pages) still works

**Recommendation**: Display maintenance message during off-hours

### 3. **Deployment**
If deploying outside scheduled hours, temporarily start RDS:
```bash
aws rds start-db-instance --db-instance-identifier nordvik-coffee-db --region eu-central-1
```

### 4. **Cold Start Time**
RDS takes **~5 minutes** to start after being stopped.

### 5. **Snapshots & Backups**
Automated backups still occur even when database is stopped (no extra cost).

---

## 📊 Monitoring

### Check Scheduler Logs:

```bash
# View Lambda logs
aws logs tail /aws/lambda/nordvik-coffee-rds-scheduler \
  --region eu-central-1 \
  --follow

# Check last 10 executions
aws logs tail /aws/lambda/nordvik-coffee-rds-scheduler \
  --region eu-central-1 \
  --since 24h
```

### Check RDS Status:

```bash
aws rds describe-db-instances \
  --db-instance-identifier nordvik-coffee-db \
  --region eu-central-1 \
  --query 'DBInstances[0].[DBInstanceStatus,InstanceCreateTime]'
```

### View EventBridge Rules:

```bash
# List scheduler rules
aws events list-rules \
  --region eu-central-1 \
  --name-prefix nordvik-coffee-rds
```

---

## 🔧 Troubleshooting

### Database Won't Start/Stop

**Check Lambda logs:**
```bash
aws logs tail /aws/lambda/nordvik-coffee-rds-scheduler --region eu-central-1 --since 1h
```

**Common errors:**
- `InvalidDBInstanceStateFault`: Database already in desired state (not an error)
- `AccessDenied`: Lambda IAM role missing permissions
- `DBInstanceNotFound`: Database identifier incorrect

### Scheduler Not Triggering

**Check EventBridge rule:**
```bash
aws events describe-rule --name nordvik-coffee-rds-start --region eu-central-1
```

**Verify rule is enabled:**
```bash
aws events list-targets-by-rule --rule nordvik-coffee-rds-start --region eu-central-1
```

---

## 💡 Best Practices

### For Development:
- ✅ Use scheduled start/stop (saves 50%+)
- ✅ Adjust schedule to your work hours
- ✅ Manually start when needed outside hours

### For Production:
- ⚠️ **Disable scheduler** (`rds_scheduler_enabled = false`)
- ⚠️ Enable Multi-AZ for high availability
- ⚠️ Set `deletion_protection = true`

---

## 📞 Support

If you need RDS running 24/7, simply set:

```hcl
rds_scheduler_enabled = false
```

Then run:
```bash
terraform apply
```

This will remove the EventBridge rules and keep RDS running continuously.

---

## 📈 Cost Calculator

Calculate your monthly cost based on hours:

```
Monthly cost = (hours_per_week × 4.33 × $0.0175) + $2.30

Examples:
- 40 hours/week = $5.33/month
- 60 hours/week = $6.95/month (default)
- 80 hours/week = $8.38/month
- 168 hours/week (24/7) = $15.08/month
```

**Storage is always $2.30/month** (billed even when stopped)

---

## ✅ Summary

| Scenario | Hours/Week | Monthly Cost | Savings |
|----------|-----------|--------------|---------|
| **24/7 Production** | 168 | $15.08 | — |
| **Dev (12h × 5d)** | 60 | $6.95 | 54% |
| **Extended (12h × 7d)** | 84 | $8.42 | 44% |
| **Limited (8h × 5d)** | 40 | $5.33 | 65% |

**Current config: 60 hours/week = $6.95/month** 💰

---

**Last Updated**: November 2026
