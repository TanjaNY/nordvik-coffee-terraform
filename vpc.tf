# VPC for RDS and Lambda (private subnets only, no internet access)

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

# Private subnets for RDS and Lambda
resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.${count.index + 10}.0/24"
  availability_zone = data.aws_availability_zones.available.names[count.index]

  tags = {
    Name = "${var.project_name}-private-subnet-${count.index + 1}"
  }
}

# Route table for private subnets (no NAT Gateway - AWS services only)
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-private-rt"
  }
}

# Associate private subnets with private route table
resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# Data source for availability zones
data "aws_availability_zones" "available" {
  state = "available"
}

# Security group for Lambda functions
resource "aws_security_group" "lambda" {
  name        = "${var.project_name}-lambda-sg"
  description = "Security group for Lambda functions"
  vpc_id      = aws_vpc.main.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-lambda-sg"
  }
}


# VPC Endpoints for AWS services (avoid NAT Gateway, reduce costs)

# Security group for VPC endpoints
resource "aws_security_group" "vpc_endpoints" {
  count = var.secretsmanager_endpoint_enabled ? 1 : 0

  name        = "${var.project_name}-vpc-endpoints-sg"
  description = "Security group for VPC endpoints"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.main.cidr_block]
    description = "Allow HTTPS from VPC"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-vpc-endpoints-sg"
  }
}

# Secrets Manager VPC Endpoint (only for the one-time init_db Lambda).
# NOT free: billed per hour per AZ (~$16/month for 2 AZs). The customers Lambda
# uses IAM database authentication and does not need Secrets Manager.
resource "aws_vpc_endpoint" "secretsmanager" {
  count = var.secretsmanager_endpoint_enabled ? 1 : 0

  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.aws_region}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints[0].id]
  private_dns_enabled = true

  tags = {
    Name = "${var.project_name}-secretsmanager-endpoint"
  }
}

# Note: DynamoDB, S3, CloudWatch Logs work via AWS internal network without VPC endpoints
# RDS is in VPC and doesn't need endpoint

# Keep existing endpoint/SG when switching to count (no destroy/recreate)
moved {
  from = aws_security_group.vpc_endpoints
  to   = aws_security_group.vpc_endpoints[0]
}

moved {
  from = aws_vpc_endpoint.secretsmanager
  to   = aws_vpc_endpoint.secretsmanager[0]
}
