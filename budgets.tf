# The monthly budget is now managed directly in AWS (Billing console),
# not by Terraform.
#
# This `removed` block makes Terraform forget the budget WITHOUT deleting it
# in AWS. After the next successful `terraform apply`, this file can be
# deleted. (Requires Terraform >= 1.7.)
removed {
  from = aws_budgets_budget.monthly_cost

  lifecycle {
    destroy = false
  }
}
