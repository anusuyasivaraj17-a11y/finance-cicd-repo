terraform {
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.0" }
  }
}
provider "aws" { region = "ap-south-1" }
variable "image" { type = string }
variable "alert_email" { type = string }
locals {
  name = "budget-${terraform.workspace}" # workspaces: staging, prod
  prod = terraform.workspace == "prod"
}
data "aws_availability_zones" "az" {}

resource "aws_vpc" "v" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = local.name }
}
resource "aws_internet_gateway" "g" { vpc_id = aws_vpc.v.id }
resource "aws_subnet" "s" {
  count                   = 4 # 0-1 public, 2-3 private
  vpc_id                  = aws_vpc.v.id
  cidr_block              = "10.0.${count.index}.0/24"
  availability_zone       = data.aws_availability_zones.az.names[count.index % 2]
  map_public_ip_on_launch = count.index < 2
}
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.v.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.g.id
  }
}
resource "aws_route_table_association" "a" {
  count          = 2
  subnet_id      = aws_subnet.s[count.index].id
  route_table_id = aws_route_table.public.id
}
resource "aws_security_group" "sg" {
  for_each = toset(["alb", "app", "db"])
  name     = "${local.name}-${each.key}"
  vpc_id   = aws_vpc.v.id
}
resource "aws_vpc_security_group_ingress_rule" "alb" {
  security_group_id = aws_security_group.sg["alb"].id
  cidr_ipv4         = "0.0.0.0/0" # demo is HTTP only; add ACM + HTTPS for real data
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}
resource "aws_vpc_security_group_ingress_rule" "chain" {
  for_each                     = { app = ["alb", 8000], db = ["app", 5432] }
  security_group_id            = aws_security_group.sg[each.key].id
  referenced_security_group_id = aws_security_group.sg[each.value[0]].id
  ip_protocol                  = "tcp"
  from_port                    = each.value[1]
  to_port                      = each.value[1]
}
resource "aws_vpc_security_group_egress_rule" "out" {
  for_each          = toset(["alb", "app"])
  security_group_id = aws_security_group.sg[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
resource "random_password" "db" {
  length  = 24
  special = false
}
resource "aws_secretsmanager_secret" "db" { name_prefix = "${local.name}-db-" }
resource "aws_secretsmanager_secret_version" "db" {
  secret_id     = aws_secretsmanager_secret.db.id
  secret_string = random_password.db.result
}
resource "aws_db_subnet_group" "db" {
  name       = local.name
  subnet_ids = slice(aws_subnet.s[*].id, 2, 4)
}
resource "aws_db_instance" "db" {
  identifier                = local.name
  engine                    = "postgres"
  engine_version            = "16"
  instance_class            = "db.t4g.micro"
  allocated_storage         = 20
  db_name                   = "budget"
  username                  = "budget"
  password                  = random_password.db.result
  db_subnet_group_name      = aws_db_subnet_group.db.name
  vpc_security_group_ids    = [aws_security_group.sg["db"].id]
  storage_encrypted         = true
  backup_retention_period   = 1
  skip_final_snapshot       = !local.prod
  final_snapshot_identifier = "${local.name}-final"
}
resource "aws_lb" "lb" {
  name            = local.name
  subnets         = slice(aws_subnet.s[*].id, 0, 2)
  security_groups = [aws_security_group.sg["alb"].id]
}
resource "aws_lb_target_group" "tg" {
  name                 = local.name
  port                 = 8000
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = aws_vpc.v.id
  deregistration_delay = 30
  health_check {
    path              = "/health"
    interval          = 10
    healthy_threshold = 2
  }
}
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.lb.arn
  port              = 80
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tg.arn
  }
}
resource "aws_iam_role" "exec" {
  name               = "${local.name}-exec"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ecs-tasks.amazonaws.com" } }] })
}
resource "aws_iam_role_policy_attachment" "exec" {
  role       = aws_iam_role.exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
resource "aws_iam_role_policy" "secret" {
  role   = aws_iam_role.exec.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = aws_secretsmanager_secret.db.arn }] })
}
resource "aws_cloudwatch_log_group" "l" {
  name              = "/ecs/${local.name}"
  retention_in_days = 14
}
resource "aws_ecs_cluster" "c" {
  name = local.name
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}
resource "aws_ecs_task_definition" "td" {
  family                   = local.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.exec.arn
  container_definitions = jsonencode([{
    name             = "web", image = var.image, essential = true
    portMappings     = [{ containerPort = 8000 }]
    environment      = [{ name = "DB_HOST", value = aws_db_instance.db.address }]
    secrets          = [{ name = "DB_PASSWORD", valueFrom = aws_secretsmanager_secret.db.arn }]
    logConfiguration = { logDriver = "awslogs", options = { "awslogs-group" = aws_cloudwatch_log_group.l.name, "awslogs-region" = "ap-south-1", "awslogs-stream-prefix" = "web" } }
  }])
}
resource "aws_sns_topic" "alerts" { name = local.name }
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
locals {
  lb_dim  = { LoadBalancer = aws_lb.lb.arn_suffix }
  ecs_dim = { ClusterName = local.name, ServiceName = "web" }
  alarms = {
    errors  = { ns = "AWS/ApplicationELB", m = "HTTPCode_Target_5XX_Count", stat = "Sum", limit = 5, dim = local.lb_dim }
    latency = { ns = "AWS/ApplicationELB", m = "TargetResponseTime", stat = "p95", limit = 1, dim = local.lb_dim }
    cpu     = { ns = "AWS/ECS", m = "CPUUtilization", stat = "Average", limit = 80, dim = local.ecs_dim }
    memory  = { ns = "AWS/ECS", m = "MemoryUtilization", stat = "Average", limit = 80, dim = local.ecs_dim }
  }
}
resource "aws_cloudwatch_metric_alarm" "a" {
  for_each            = local.alarms
  alarm_name          = "${local.name}-${each.key}"
  namespace           = each.value.ns
  metric_name         = each.value.m
  dimensions          = each.value.dim
  statistic           = each.value.stat == "p95" ? null : each.value.stat
  extended_statistic  = each.value.stat == "p95" ? "p95" : null
  threshold           = each.value.limit
  comparison_operator = "GreaterThanThreshold"
  period              = 60
  evaluation_periods  = 2
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
resource "aws_ecs_service" "web" {
  name                               = "web"
  cluster                            = aws_ecs_cluster.c.id
  task_definition                    = aws_ecs_task_definition.td.arn
  desired_count                      = local.prod ? 2 : 1
  launch_type                        = "FARGATE"
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 30
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  alarms {
    enable      = true
    rollback    = true
    alarm_names = [aws_cloudwatch_metric_alarm.a["errors"].alarm_name]
  }
  network_configuration {
    subnets          = slice(aws_subnet.s[*].id, 0, 2)
    security_groups  = [aws_security_group.sg["app"].id]
    assign_public_ip = true
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.tg.arn
    container_name   = "web"
    container_port   = 8000
  }
  lifecycle { ignore_changes = [task_definition] }
  depends_on = [aws_lb_listener.http, aws_secretsmanager_secret_version.db, aws_iam_role_policy.secret]
}
output "url" { value = "http://${aws_lb.lb.dns_name}" }
resource "aws_cloudwatch_dashboard" "d" {
  dashboard_name = local.name
  dashboard_body = jsonencode({ widgets = [for i, k in ["errors", "latency", "cpu", "memory"] : {
    type = "metric", x = (i % 2) * 12, y = floor(i / 2) * 6, width = 12, height = 6
    properties = {
      title   = k, region = "ap-south-1", view = "timeSeries", period = 60, stat = local.alarms[k].stat
      metrics = [concat([local.alarms[k].ns, local.alarms[k].m], flatten([for n, v in local.alarms[k].dim : [n, v]]))]
    }
  }] })
}
