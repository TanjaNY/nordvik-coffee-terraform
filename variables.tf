variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Prefix used for naming all resources"
  type        = string
  default     = "nordvik-coffee"
}

variable "domain_name" {
  description = "Custom domain name for the website"
  type        = string
  default     = "nordvik-coffee.click"
}

variable "rds_start_schedule" {
  description = "Cron expression for RDS start time (UTC). Default: 8 AM UTC (9 AM CET) Mon-Fri"
  type        = string
  default     = "cron(0 8 ? * MON-FRI *)"
}

variable "rds_stop_schedule" {
  description = "Cron expression for RDS stop time (UTC). Default: 8 PM UTC (9 PM CET) Mon-Fri"
  type        = string
  default     = "cron(0 20 ? * MON-FRI *)"
}

variable "rds_scheduler_enabled" {
  description = "Enable automatic RDS start/stop scheduling"
  type        = bool
  default     = true
}

variable "secretsmanager_endpoint_enabled" {
  description = "Keep the Secrets Manager interface VPC endpoint (~$16/month for 2 AZs). Only needed by the one-time init_db Lambda. Set to false after app_user has been created."
  type        = bool
  default     = true
}

variable "db_app_user" {
  description = "PostgreSQL user the customers Lambda connects as via IAM authentication (created by init_db)"
  type        = string
  default     = "app_user"
}

variable "student_access_enabled" {
  description = "Make RDS reachable from the internet (password + SSL) so students without AWS access can connect"
  type        = bool
  default     = true
}

variable "student_allowed_cidrs" {
  description = "IPv4 ranges allowed to connect to PostgreSQL. Students work from home with changing IPs -> 0.0.0.0/0"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
