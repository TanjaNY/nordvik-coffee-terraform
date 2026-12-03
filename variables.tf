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

variable "api_throttle_rate_limit" {
  description = "Steady-state requests per second allowed on the API (all clients combined)"
  type        = number
  default     = 10
}

variable "api_throttle_burst_limit" {
  description = "Maximum burst of requests allowed on the API"
  type        = number
  default     = 20
}

variable "budget_alert_email" {
  description = "Email address that receives AWS budget alerts. Not stored in git: set it in terraform.tfvars (gitignored) or as TF_VAR_budget_alert_email."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.budget_alert_email))
    error_message = "budget_alert_email must be a valid email address."
  }
}
