# Nordvik Coffee ☕ - AWS Cloud Infrastructure

**Educational Project**: Complete serverless website with GDPR-compliant customer management, optimized for learning AWS cloud architecture at minimal cost.

## 🎓 Learning Objectives

This project is designed as a **hands-on educational example** demonstrating:
- Modern cloud architecture patterns
- Infrastructure as Code with Terraform
- GDPR-compliant data handling
- DevOps CI/CD pipelines
- AWS cost optimization strategies
- Security best practices

**Perfect for**: Students, AWS learners, certification preparation, portfolio projects

---

## 🌐 Live Demo

- **Website**: https://nordvik-coffee.click (custom domain with HTTPS)
- **API Endpoint**: https://ldcninwmmj.execute-api.eu-central-1.amazonaws.com/reviews
- **Documentation Hub**: https://nordvik-coffee-project-docs.s3.eu-central-1.amazonaws.com/docs/index.html

---

## 📋 Project Overview

This project demonstrates a complete cloud infrastructure setup for a coffee shop website with customer review functionality and **GDPR-compliant customer management**. It showcases modern DevOps practices including:

- **Infrastructure as Code (IaC)** using Terraform
- **Serverless Architecture** on AWS
- **GDPR-Compliant Customer Database** with PostgreSQL
- **Automated Cost Optimization** (RDS scheduler saves 54%)
- **CI/CD Pipeline** with GitHub Actions
- **Security Best Practices** (OIDC authentication, encryption, VPC isolation)
- **Cost Management** with AWS Budgets (~$9/month for dev/test)

**💡 Educational Focus**: Learn production-ready infrastructure at student-friendly pricing!

## 🏗️ Architecture

### Core Components - Complete Architecture

```
                    ┌─────────────────────────────────────────────────────────┐
                    │                 🌐 INTERNET USERS                       │
                    │  👥 Website Visitors   |   🎓 Students (Admin Access)  │
                    └─────────────┬─────────────────────┬─────────────────────┘
                                  │                     │
                    ┌─────────────▼─────────┐  ┌────────▼──────────────────┐
                    │  Route53 DNS          │  │  Route53 DNS              │
                    │  nordvik-coffee.click │  │  admin.nordvik-coffee.click│
                    │  www.nordvik-coffee   │  │                           │
                    └─────────────┬─────────┘  └────────┬──────────────────┘
                                  │                     │
                    ┌─────────────▼─────────┐  ┌────────▼──────────────────┐
                    │ ☁️ CloudFront CDN      │  │ ☁️ CloudFront CDN          │
                    │ (Main Website)        │  │ (Admin Dashboard)         │
                    │ - HTTPS/TLS 1.2       │  │ - HTTPS/TLS 1.2           │
                    │ - Global CDN          │  │ - Student Access Only     │
                    │ - ACM Certificate     │  │ - Username/Password       │
                    │ - DDoS Protection     │  │ - Full CRUD Operations    │
                    └─────────────┬─────────┘  └────────┬──────────────────┘
                                  │                     │
                    ┌─────────────▼─────────┐  ┌────────▼──────────────────┐
                    │ 📦 S3 Bucket (OAC)    │  │ 📦 S3 Bucket (OAC)        │
                    │ nordvik-coffee-site   │  │ student-admin-dashboard   │
                    │ - index.html          │  │ - admin_dashboard.html    │
                    │ - CSS/JavaScript      │  │ - Login Protected         │
                    └─────────────┬─────────┘  └────────┬──────────────────┘
                                  │                     │
                                  └─────────┬───────────┘
                                            │
                              ┌─────────────▼─────────────────────┐
                              │  🔌 API Gateway (HTTP API)        │
                              │  ldcninwmmj.execute-api           │
                              │  ┌──────────────────────────────┐ │
                              │  │ /reviews (POST/GET)          │ │
                              │  │ /customers (CRUD)            │ │
                              │  │ /admin/customers (List)      │ │
                              │  │ /admin/stats (Analytics)     │ │
                              │  │ /admin/search (Query)        │ │
                              │  └──────────────────────────────┘ │
                              │  - CORS Enabled                   │
                              │  - Request Validation             │
                              └─────────────┬─────────────────────┘
                                            │
            ┌───────────────┬───────────────┼───────────────┬───────────────┐
            │               │               │               │               │
    ┌───────▼──────┐ ┌──────▼──────┐ ┌─────▼─────┐ ┌──────▼──────┐ ┌──────▼──────┐
    │ ⚡ Lambda    │ │ ⚡ Lambda    │ │ ⚡ Lambda  │ │ ⚡ Lambda    │ │ ⚡ Lambda    │
    │   Reviews   │ │  Customers  │ │   Admin   │ │   Init DB   │ │   RDS       │
    │   Handler   │ │   Handler   │ │  Handler  │ │   (Setup)   │ │  Scheduler  │
    │             │ │             │ │           │ │             │ │             │
    │ DynamoDB    │ │ RDS CRUD    │ │ RDS Query │ │ Initialize  │ │ Start/Stop  │
    │ Operations  │ │ Full Access │ │ Analytics │ │ Tables      │ │ Mon-Fri 9-9 │
    └───────┬─────┘ └──────┬──────┘ └─────┬─────┘ └──────┬──────┘ └──────┬──────┘
            │               │               │               │               │
            │      ┌────────┴───────────────┴───────────────┘               │
            │      │        🔒 VPC PRIVATE NETWORK                          │
            │      │        (Subnets in 2 AZs)                              │
            │      │        ┌──────────────────────┐                        │
            │      │        │ 🔐 VPC Endpoint      │                        │
            │      │        │ Secrets Manager      │                        │
            │      │        │ (No Internet Access) │                        │
            │      │        └──────────┬───────────┘                        │
            │      │                   │                                    │
            │      │        ┌──────────▼───────────┐                        │
            │      │        │ 🗝️ Secrets Manager   │                        │
            │      └────────┤ DB Password (AES-256)│                        │
            │               └──────────┬───────────┘                        │
            │                          │                                    │
            │                          │  ┌──────────────────────┐         │
            │                          └──► 🔑 KMS Encryption    │         │
            │                             │ Customer Master Key  │◄────────┘
            │                             └──────────┬───────────┘
            │                                        │
    ┌───────▼─────────┐              ┌──────────────▼────────────┐
    │ 💾 DynamoDB     │              │ 🗄️ RDS PostgreSQL 16.16   │
    │ reviews table   │              │ nordvik_coffee             │
    │                 │              │                            │
    │ - Product       │              │ Tables:                    │
    │   Reviews       │              │ - customers (GDPR)         │
    │ - Ratings       │              │ - audit_logs (Compliance)  │
    │ - Point-in-Time │              │                            │
    │   Recovery      │              │ Security:                  │
    │                 │              │ - VPC Isolated             │
    │ NoSQL           │              │ - KMS Encrypted            │
    │ (Simple Data)   │              │ - Multi-AZ Backups         │
    │                 │              │ - Automated Snapshots      │
    └─────────────────┘              │                            │
                                     │ 📅 Scheduler:              │
                                     │ Mon-Fri 9AM-9PM CET        │
                                     │ (54% cost savings!)        │
                                     └────────────────────────────┘

    ┌──────────────────────────────────────────────────────────────────────┐
    │                        📊 MONITORING & COST                          │
    │  ┌────────────────┐  ┌────────────────┐  ┌──────────────────────┐  │
    │  │ CloudWatch     │  │ AWS Budgets    │  │ EventBridge Rules    │  │
    │  │ Lambda Logs    │  │ $10/month      │  │ RDS Start/Stop       │  │
    │  │ All Functions  │  │ 80% Alert      │  │ Automated Schedule   │  │
    │  └────────────────┘  └────────────────┘  └──────────────────────┘  │
    └──────────────────────────────────────────────────────────────────────┘
```

**Key Features:**
- **Dual Frontend**: Public website + Student admin dashboard
- **5 Lambda Functions**: Reviews, Customers API, Admin API, DB Init, RDS Scheduler
- **2 Databases**: DynamoDB (simple reviews) + RDS PostgreSQL (complex customer data)
- **GDPR Compliant**: Audit logs, data anonymization, consent management
- **Cost Optimized**: RDS runs Mon-Fri 9AM-9PM (saves 54%)
- **Secure**: VPC isolation, encryption at rest/transit, secrets management
- **Student Access**: Web-based admin panel (no AWS credentials needed) — ⚠️ educational only, [not production-ready](docs/ADMIN-DASHBOARD-SECURITY.md)

### CI/CD Pipeline

```
┌─────────────┐
│  Developer  │
│  (git push) │
└──────┬──────┘
       │
       ▼
┌─────────────────────────────────────────┐
│  GitHub Repository                      │
│  - Terraform configuration              │
│  - Lambda source code                   │
└──────┬──────────────────────────────────┘
       │
       ▼
┌─────────────────────────────────────────┐
│  GitHub Actions Workflow                │
│  - Terraform format check & validation  │
│  - Terraform plan (read-only)           │
│  - Plan posted as PR comment            │
└──────┬──────────────────────────────────┘
       │
       ▼ (OIDC Authentication)
┌─────────────────────────────────────────┐
│  AWS Account                            │
│  - IAM Role assumption                  │
│  - Reads current state for the plan     │
└─────────────────────────────────────────┘
```

The pipeline never changes infrastructure on its own. Changes are reviewed
in the plan output and applied manually by the project maintainer.

## 🛠️ Technology Stack

- **Cloud Provider**: AWS (Amazon Web Services)
- **Infrastructure as Code**: Terraform (v1.7.0+)
- **Programming Language**: Python 3.12 (Lambda)
- **Frontend**: HTML, CSS, JavaScript
- **CI/CD**: GitHub Actions
- **Authentication**: AWS OIDC (OpenID Connect)
- **Region**: eu-central-1 (Frankfurt)

## 📁 Project Structure

```
nordvik-coffee-terraform/
├── .github/
│   └── workflows/
│       └── terraform.yml          # GitHub Actions CI/CD workflow
├── docs/                          # Project documentation
│   ├── index.html                 # Documentation hub
│   ├── README.md                  # Main documentation
│   ├── architecture.md            # Architecture details
│   └── production-readiness-plan.md
├── lambda_src/
│   └── lambda_function.py         # Lambda function code
├── website/
│   └── index.html.tpl             # Website template
├── acm.tf                         # ACM SSL certificate
├── apigateway.tf                  # API Gateway configuration
├── budgets.tf                     # Budget handed over to the AWS console (removed block)
├── cloudfront.tf                  # CloudFront CDN distribution
├── documentation.tf               # Documentation S3 bucket
├── dynamodb.tf                    # DynamoDB table
├── github-oidc.tf                 # GitHub OIDC integration
├── iam.tf                         # IAM roles and policies
├── lambda.tf                      # Lambda function
├── locals.tf                      # Local variables
├── outputs.tf                     # Terraform outputs
├── route53.tf                     # DNS configuration
├── s3.tf                          # S3 website bucket
├── variables.tf                   # Input variables
├── versions.tf                    # Provider versions
└── README.md                      # This file
```

## 🚀 Quick Start

### CI/CD (plan only)

Every push to `main` and every pull request against `main` runs a GitHub Actions workflow that:
1. ✅ Checks formatting and validates the Terraform configuration
2. ✅ Runs `terraform plan` and posts the result as a PR comment
3. ⛔ Does **not** apply anything: the apply job is deliberately disabled

Deployment to AWS is a separate, manual step done by the project maintainer
after the plan has been reviewed. This keeps the infrastructure safe from
accidental or unreviewed changes.

## 🔐 Security Features

> ⚠️ **Admin dashboard: educational setup, not for production.**
> The dashboard at `admin.nordvik-coffee.click` is protected by a single shared
> access token. That blocks anonymous access, but there are no personal accounts,
> no MFA, no per-role permissions and no per-person audit trail. Use it only with
> test data. Before handling real customer data, switch to OIDC login with MFA
> (Amazon Cognito or a company IdP), a JWT authorizer with role-based scopes, WAF
> with an admin IP allowlist and per-user audit logging.
> **Full analysis and production checklist:** [docs/ADMIN-DASHBOARD-SECURITY.md](docs/ADMIN-DASHBOARD-SECURITY.md)

### HTTPS/TLS
- SSL certificate from AWS Certificate Manager (ACM)
- TLS 1.2 minimum (modern security standards)
- Automatic HTTP to HTTPS redirect
- Custom domain with secure DNS (DNSSEC-ready)

### CloudFront Security
- Origin Access Control (OAC) - S3 bucket is private
- AWS Shield Standard (DDoS protection) included
- WAF-ready (Web Application Firewall can be added)
- Geo-restriction capabilities

### OIDC Authentication
- GitHub Actions uses OIDC (OpenID Connect) to authenticate with AWS
- No long-lived AWS credentials stored in GitHub
- Temporary credentials generated per workflow run
- Credentials automatically expire after use

### IAM Least Privilege
- Separate IAM roles for different services
- Lambda has minimal permissions (DynamoDB access only)
- GitHub Actions role limited to infrastructure management

### Data Protection
- DynamoDB Point-in-Time Recovery (35 days)
- S3 versioning enabled for documentation
- Encryption at rest for all data

## 💰 Cost Management (Educational Optimization)

### **Monthly Cost: ~$9** (Optimized for Learning)

This setup is specifically optimized for **students and learners** to run a production-grade infrastructure at minimal cost.

**What you get for $9/month:**
- ✅ Full GDPR-compliant customer database
- ✅ Serverless review system
- ✅ HTTPS website with custom domain
- ✅ Global CDN (CloudFront)
- ✅ Automated CI/CD pipeline
- ✅ Professional infrastructure patterns

### Cost Breakdown (Dev/Test Mode)

| Component | Cost/Month | Purpose |
|-----------|-----------|---------|
| **RDS PostgreSQL** (60h/week) | $4.55 | Customer database (scheduled) |
| **RDS Storage** (20 GB) | $2.30 | Data storage |
| **CloudFront CDN** | $1.00 | Global content delivery |
| **Lambda Functions** (3) | $0.30 | API logic |
| **API Gateway** | $0.35 | REST API |
| **Route53 DNS** | $0.50 | Domain management |
| **S3 Storage** | $0.50 | Website & state files |
| **Secrets Manager** | $0.40 | Secure credentials |
| **KMS Encryption** | $1.00 | Data encryption |
| **VPC (no NAT)** | $0.00 | Network isolation ✅ |
| **ACM Certificate** | $0.00 | Free SSL/TLS |
| **EventBridge** | $0.00 | Free tier |
| **TOTAL** | **~$10.90** | **82% cheaper than standard!** |

### 🎓 Educational Cost Optimizations

**1. RDS Automated Scheduler** (Saves $8/month)
- Database runs Monday-Friday, 9 AM - 9 PM CET
- Perfect for school/work hours
- Learn database management without 24/7 costs

**2. No NAT Gateway** (Saves $32/month)
- Lambda accesses AWS services only
- Learn VPC networking concepts
- Understand service endpoints

**3. Smallest RDS Instance** (db.t4g.micro)
- 1 GB RAM, ARM-based
- Sufficient for learning and demos
- Upgrade when moving to production

### 📊 Cost Comparison

| Setup | Monthly Cost | Use Case |
|-------|-------------|----------|
| **This Project (Study)** | $9 | ✅ Learning, demos, portfolio |
| Standard AWS Setup | $50 | Production 24/7 |
| Heroku Postgres | $9+ | Limited features |
| PlanetScale Hobby | $0 | No GDPR features |

### 🎯 Budget Alerts Configured

```
Budget: $75/month
Current: ~$9/month (88% under budget!)

Alerts:
- 80% ($60) - Warning
- 100% ($75) - Exceeded
- 120% ($90) - Critical
```

### 💡 Student-Friendly Features

- ✅ **Free tier maximized**: Lambda, API Gateway within free limits
- ✅ **Scheduled database**: Only runs when you're working
- ✅ **Manual control**: Start/stop RDS anytime
- ✅ **Learn by doing**: Real production patterns
- ✅ **Resume-ready**: Professional infrastructure skills

### 🚀 Scaling to Production (When Ready)

When you graduate or deploy for real customers:

```hcl
# Disable scheduler for 24/7 operation
rds_scheduler_enabled = false

# Enable high availability
multi_az = true

# Add monitoring
performance_insights_enabled = true
```

**Production cost: ~$25/month** (still affordable!)

---

**📚 See also**: [COST_OPTIMIZATION.md](COST_OPTIMIZATION.md) for detailed cost breakdown and optimization strategies.

## 📊 Monitoring & Operations

### AWS Resources Created

| Resource | Name/ID | Purpose |
|----------|---------|---------|
| Route53 Hosted Zone | `nordvik-coffee.click` | DNS management |
| CloudFront Distribution | (Auto-generated) | CDN and HTTPS |
| ACM Certificate | `*.nordvik-coffee.click` | SSL/TLS certificate |
| **VPC & Networking** | | |
| VPC | `nordvik-coffee-vpc` | Private network for RDS & Lambda |
| Private Subnets (2) | Multi-AZ | Database and compute isolation |
| VPC Endpoint | Secrets Manager | Secure access without NAT |
| Security Groups | Lambda, RDS | Network access control |
| **Database & Storage** | | |
| RDS PostgreSQL | `nordvik-coffee-db` | Customer data (GDPR compliant) |
| DynamoDB Table | `nordvik-coffee-reviews` | Review data storage |
| S3 Bucket (Website) | `nordvik-coffee-6d9ceed2` | Static website hosting |
| S3 Bucket (Docs) | `nordvik-coffee-project-docs` | Documentation storage |
| S3 Bucket (State) | `nordvik-coffee-terraform-state` | Terraform state |
| **Compute** | | |
| Lambda (Reviews) | `nordvik-coffee-reviews-handler` | Reviews API logic |
| Lambda (Customers) | `nordvik-coffee-customers-handler` | Customer API logic |
| Lambda (Scheduler) | `nordvik-coffee-rds-scheduler` | RDS auto start/stop |
| **API & Security** | | |
| API Gateway | `ldcninwmmj` | REST API endpoint |
| Secrets Manager | DB credentials | Encrypted password storage |
| KMS Keys | RDS encryption | Data encryption at rest |
| **Automation** | | |
| EventBridge Rules (2) | RDS start/stop | Automated scheduling |
| IAM Roles (3) | Lambda, GitHub Actions | Least privilege access |
| Budget | `nordvik-coffee-monthly-budget` | Cost monitoring |
| S3 Bucket (Website) | `nordvik-coffee-6d9ceed2` | Static website hosting |
| S3 Bucket (Docs) | `nordvik-coffee-project-docs` | Documentation storage |
| DynamoDB Table | `nordvik-coffee-reviews` | Review data storage |
| Lambda Function | `nordvik-coffee-reviews-handler` | API logic |
| API Gateway | `ldcninwmmj` | REST API endpoint |
| IAM Role (Lambda) | `nordvik-coffee-reviews-lambda-role` | Lambda execution |
| IAM Role (GitHub) | `nordvik-coffee-github-actions-role` | CI/CD authentication |
| Budget | `nordvik-coffee-monthly-budget` | Cost monitoring |

### Health Checks

```bash
# Check website is accessible (HTTPS)
curl -I https://nordvik-coffee.click

# Check CloudFront distribution
aws cloudfront list-distributions --query "DistributionList.Items[?contains(Aliases.Items, 'nordvik-coffee.click')].{Id:Id,Status:Status,DomainName:DomainName}"

# Check API is working
curl https://ldcninwmmj.execute-api.eu-central-1.amazonaws.com/reviews

# Check Lambda logs
aws logs tail /aws/lambda/nordvik-coffee-reviews-handler --follow

# Check DynamoDB table status
aws dynamodb describe-table --table-name nordvik-coffee-reviews

# Check SSL certificate status
aws acm list-certificates --region us-east-1 --query "CertificateSummaryList[?DomainName=='nordvik-coffee.click']"
```

## 🔄 Making Changes

### Modify Infrastructure

1. Edit the relevant `.tf` file
2. Commit and push to GitHub:
   ```bash
   git add .
   git commit -m "Description of changes"
   git push
   ```
3. GitHub Actions runs `terraform plan`; review the output in the workflow run or PR comment
4. The maintainer applies the reviewed change to AWS

### Update Lambda Function

1. Edit `lambda_src/lambda_function.py`
2. Commit and push - CI/CD validates and plans the change; the maintainer deploys it

### Update Website

1. Edit `website/index.html.tpl`
2. Commit and push - CI/CD validates and plans the change; the maintainer deploys it

## 🐛 Troubleshooting

### Common Issues

**Problem**: GitHub Actions fails with "Not authorized to perform sts:AssumeRoleWithWebIdentity"
- **Solution**: Check that the IAM role trust policy includes your GitHub repository

**Problem**: CloudFront distribution shows old content
- **Solution**: Invalidate CloudFront cache: `aws cloudfront create-invalidation --distribution-id <ID> --paths "/*"`

**Problem**: SSL certificate not validating
- **Solution**: Check Route53 CNAME records for certificate validation

**Problem**: Website returns 403 Forbidden
- **Solution**: Verify S3 bucket policy allows CloudFront OAC access

**Problem**: Lambda function fails
- **Solution**: Check CloudWatch Logs: `/aws/lambda/nordvik-coffee-reviews-handler`

**Problem**: DynamoDB access denied
- **Solution**: Verify Lambda IAM role has `dynamodb:PutItem` and `dynamodb:Scan` permissions

### Getting Help

1. Check CloudWatch Logs for Lambda errors
2. Review GitHub Actions workflow logs
3. Use AWS CloudFormation drift detection
4. Check Terraform state: `terraform show`

## 📚 Learning Resources

- [AWS Well-Architected Framework](https://aws.amazon.com/architecture/well-architected/)
- [Terraform AWS Provider Documentation](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [GitHub Actions Documentation](https://docs.github.com/en/actions)
- [AWS Lambda Best Practices](https://docs.aws.amazon.com/lambda/latest/dg/best-practices.html)

## 🎓 For Students & Learners

This project is **specifically designed for education** - learn production-ready AWS infrastructure at student-friendly pricing!

### 💡 Perfect For:
- ✅ AWS Certification preparation (Solutions Architect, Developer)
- ✅ Computer Science students learning cloud computing
- ✅ DevOps/SRE career starters building portfolio
- ✅ Self-taught developers exploring serverless
- ✅ Boot camp graduates seeking real-world projects

### Learning Objectives

1. **Serverless Architecture** - Hands-on with Lambda, API Gateway, DynamoDB, RDS
2. **Infrastructure as Code** - Master Terraform with real production patterns
3. **DevOps CI/CD** - GitHub Actions, OIDC, plan-on-PR review workflows
4. **Security** - IAM, OIDC, VPC, encryption, secrets management
5. **Cost Optimization** - Real strategies saving 82% (perfect for students!)
6. **GDPR Compliance** - Data protection, privacy, audit trails

### 🎯 Skills You'll Gain

**AWS Services (15+):**
VPC, RDS, Lambda, API Gateway, S3, CloudFront, Route53, ACM, Secrets Manager, KMS, EventBridge, CloudWatch, DynamoDB, IAM, Budgets

**DevOps Tools:**
Terraform, GitHub Actions, Git, AWS CLI, PostgreSQL

**Concepts:**
Serverless, IaC, CI/CD, GDPR, Cost optimization, Security best practices

### 💰 Student-Friendly Pricing

**This project: ~$9/month** (vs $50+ standard setup)
- Database runs only during study hours (Mon-Fri 9-9)
- Free tier maximized
- Manual start/stop anytime
- Budget alerts prevent surprises

### 📚 Extend This Project

**Ideas for learning:**
1. Add user authentication (Cognito)
2. Implement email notifications (SES)
3. Create admin dashboard (React)
4. Add image uploads (S3 pre-signed URLs)
5. Build mobile API
6. Multi-region deployment
7. Add caching layer (ElastiCache)
8. Integrate analytics (OpenSearch)

### 💼 Resume-Ready

> "Designed GDPR-compliant serverless application using Terraform, managing 15+ AWS services with automated CI/CD, reducing infrastructure costs by 82%"

## 📝 License

Educational project for demonstration purposes.

## 👥 Contributors

- Tanja Nyberg (@TanjaNY) - Project Owner
- Kiro AI - Development Assistant

## 🔗 Additional Resources

- **Full Documentation**: https://nordvik-coffee-project-docs.s3.eu-central-1.amazonaws.com/docs/index.html
- **Architecture Details**: See `docs/architecture.md`
- **Production Readiness Plan**: See `docs/production-readiness-plan.md`
- **Setup Guide**: See `SETUP.md`

---

**Last Updated**: November 2026  
**Region**: eu-central-1 (Frankfurt)
