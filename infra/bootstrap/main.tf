provider "aws" { region = "ap-south-1" }
variable "github_repo" { type = string } # owner/name

resource "aws_ecr_repository" "app" {
  name                 = "budget"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}
resource "aws_iam_openid_connect_provider" "gh" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}
resource "aws_iam_role" "deploy" {
  name = "budget-github"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect    = "Allow", Action = "sts:AssumeRoleWithWebIdentity"
    Principal = { Federated = aws_iam_openid_connect_provider.gh.arn }
    Condition = { StringEquals = {
      "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
      "token.actions.githubusercontent.com:sub" = [for s in ["ref:refs/heads/main", "environment:staging", "environment:production"] : "repo:${var.github_repo}:${s}"]
    } }
  }] })
}
resource "aws_iam_role_policy" "deploy" {
  role = aws_iam_role.deploy.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Resource = "*", Action = ["ecr:GetAuthorizationToken", "ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition", "ecs:DescribeServices", "ecs:UpdateService"] },
    { Effect = "Allow", Resource = aws_ecr_repository.app.arn, Action = ["ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage"] },
    { Effect = "Allow", Resource = "arn:aws:iam::*:role/budget-*-exec", Action = "iam:PassRole" }
  ] })
}
output "ecr_repo" { value = aws_ecr_repository.app.repository_url }
output "role_arn" { value = aws_iam_role.deploy.arn }
