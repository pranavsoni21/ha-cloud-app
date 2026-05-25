resource "random_password" "db" {
  length  = 20
  special = false  # Avoid characters that break connection strings
}

# ── Secrets Manager — store DB credentials ────────────────────────────────────
resource "aws_secretsmanager_secret" "db" {
  name                    = "${var.project}-${var.environment}-db-${var.suffix}"
  description             = "RDS credentials for ${var.project} ${var.environment}"
  recovery_window_in_days = 0  # Immediate deletion for dev; set 7-30 for prod
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id
  secret_string = jsonencode({
    username = var.db_username
    password = random_password.db.result
    host     = aws_db_instance.main.address
    port     = "3306"
    dbname   = var.db_name
  })
}

# ── RDS Subnet Group ──────────────────────────────────────────────────────────
resource "aws_db_subnet_group" "main" {
  name       = "${var.project}-${var.environment}-db-subnet-group"
  subnet_ids = var.private_subnet_ids

  tags = { Name = "${var.project}-${var.environment}-db-subnet-group" }
}

# ── RDS Parameter Group ───────────────────────────────────────────────────────
resource "aws_db_parameter_group" "main" {
  name   = "${var.project}-${var.environment}-mysql8"
  family = "mysql8.0"

  parameter {
    name  = "max_connections"
    value = "150"
  }

  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  tags = { Name = "${var.project}-${var.environment}-param-group" }
}

# ── RDS Multi-AZ Instance ─────────────────────────────────────────────────────
resource "aws_db_instance" "main" {
  identifier = "${var.project}-${var.environment}-mysql"

  engine         = "mysql"
  engine_version = "8.0"
  instance_class = var.db_instance_class

  allocated_storage     = 20
  max_allocated_storage = 100   # Auto-scaling storage
  storage_type          = "gp3"
  storage_encrypted     = true

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db.result

  multi_az               = true   # Synchronous standby in second AZ
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [var.db_sg_id]
  parameter_group_name   = aws_db_parameter_group.main.name

  backup_retention_period = 7      # 7-day automated backups
  backup_window           = "03:00-04:00"
  maintenance_window      = "Mon:04:00-Mon:05:00"

  auto_minor_version_upgrade  = true
  deletion_protection         = false  # Set true in production
  skip_final_snapshot         = true   # Set false in production
  copy_tags_to_snapshot       = true

  performance_insights_enabled = true

  tags = { Name = "${var.project}-${var.environment}-mysql" }
}
