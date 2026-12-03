# GitHub OIDC Provider for GitHub Actions
resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = [
    "sts.amazonaws.com",
  ]

  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd"
  ]

  tags = {
    Name        = "github-actions-oidc"
    Environment = "production"
    ManagedBy   = "Terraform"
  }
}

# IAM Role that GitHub Actions will assume
#
# The workflow only runs `terraform plan`, so this role is READ-ONLY.
# It used to have iam:CreateRole/PutRolePolicy/PassRole on "*", which allowed
# anyone who could push to main to create an admin role (privilege escalation).
# Deployments are done manually by the maintainer with their own credentials.
resource "aws_iam_role" "github_actions" {
  name = "${var.project_name}-github-actions-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            # main = pushes to main; pull_request = PR plans from branches in
            # this repo. PRs from forks never receive an OIDC token.
            "token.actions.githubusercontent.com:sub" = [
              "repo:TanjaNY/nordvik-coffee-terraform:ref:refs/heads/main",
              "repo:TanjaNY/nordvik-coffee-terraform:pull_request"
            ]
          }
        }
      }
    ]
  })

  tags = {
    Name        = "${var.project_name}-github-actions-role"
    Environment = "production"
    ManagedBy   = "Terraform"
  }
}

# Read access to everything Terraform needs to refresh state during plan
resource "aws_iam_role_policy_attachment" "github_actions_readonly" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# ReadOnlyAccess does not include secret values or the state bucket objects
# explicitly, so grant exactly those - and nothing that can change resources.
resource "aws_iam_role_policy" "github_actions_plan" {
  name = "${var.project_name}-github-plan-policy"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadTerraformState"
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:ListBucket"]
        Resource = [
          "arn:aws:s3:::nordvik-coffee-terraform-state",
          "arn:aws:s3:::nordvik-coffee-terraform-state/*"
        ]
      },
      {
        Sid    = "ReadProjectSecretsForRefresh"
        Effect = "Allow"
        Action = ["secretsmanager:GetSecretValue"]
        Resource = [
          aws_secretsmanager_secret.db_password.arn,
          aws_secretsmanager_secret.admin_api_token.arn
        ]
      },
      {
        Sid      = "DecryptProjectKms"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [aws_kms_key.rds.arn]
      }
    ]
  })
}

# Output the role ARN for GitHub Actions configuration
output "github_actions_role_arn" {
  description = "IAM Role ARN for GitHub Actions to assume"
  value       = aws_iam_role.github_actions.arn
}
