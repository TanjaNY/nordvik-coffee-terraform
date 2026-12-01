# Direct PostgreSQL access for students (no AWS account needed).
#
# - Internet Gateway + default route make the DB subnets reachable from the internet.
#   Lambda ENIs never get public IPs, so Lambdas still have no internet access.
# - RDS gets a public IP (publicly_accessible, see rds.tf).
# - Only port 5432 is opened, only on the RDS instance.
# - Authentication: one PostgreSQL login per student (strong password, SSL enforced
#   by rds.force_ssl = 1, the default for PostgreSQL 15+). Logins and schemas are
#   created with sql/student_access.sql.

resource "aws_internet_gateway" "main" {
  count  = var.student_access_enabled ? 1 : 0
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

resource "aws_route" "db_subnets_internet" {
  count                  = var.student_access_enabled ? 1 : 0
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main[0].id
}

resource "aws_security_group" "students_db" {
  count       = var.student_access_enabled ? 1 : 0
  name        = "${var.project_name}-students-db-sg"
  description = "PostgreSQL access for students from the internet"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = var.student_allowed_cidrs
    description = "PostgreSQL for students (password + SSL)"
  }

  tags = {
    Name = "${var.project_name}-students-db-sg"
  }
}

output "student_db_connection" {
  description = "Connection details to hand out to students (passwords are created per student)"
  value = var.student_access_enabled ? {
    host     = aws_db_instance.main.address
    port     = aws_db_instance.main.port
    database = aws_db_instance.main.db_name
    sslmode  = "require"
  } : null
}
