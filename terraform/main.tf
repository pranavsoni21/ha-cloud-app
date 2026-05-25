terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.50"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "s3" {
    bucket         = "ha-project-terraform-state"   # Change to your bucket name
    key            = "ha-cloud-app/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "terraform-state-lock"
    encrypt        = true
  }
}

provider "aws" {
  region = var.aws_region
  default_tags {
    tags = {
      Project     = "ha-cloud-app"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Owner       = "PranavSoni"
    }
  }
}

# ── Random suffix for unique resource names ───────────────────────────────────
resource "random_id" "suffix" {
  byte_length = 4
}

# ── Modules ───────────────────────────────────────────────────────────────────
module "vpc" {
  source      = "./modules/vpc"
  project     = var.project
  environment = var.environment
  vpc_cidr    = var.vpc_cidr
  azs         = var.availability_zones
}

module "security" {
  source      = "./modules/security"
  project     = var.project
  environment = var.environment
  vpc_id      = module.vpc.vpc_id
  vpc_cidr    = var.vpc_cidr
}

module "iam" {
  source      = "./modules/iam"
  project     = var.project
  environment = var.environment
}

module "alb" {
  source            = "./modules/alb"
  project           = var.project
  environment       = var.environment
  vpc_id            = module.vpc.vpc_id
  public_subnet_ids = module.vpc.public_subnet_ids
  alb_sg_id         = module.security.alb_sg_id
}

module "database" {
  source              = "./modules/database"
  project             = var.project
  environment         = var.environment
  private_subnet_ids  = module.vpc.private_subnet_ids
  db_sg_id            = module.security.db_sg_id
  db_instance_class   = var.db_instance_class
  db_name             = var.db_name
  db_username         = var.db_username
  suffix              = random_id.suffix.hex
}

module "compute" {
  source               = "./modules/compute"
  project              = var.project
  environment          = var.environment
  private_subnet_ids   = module.vpc.private_subnet_ids
  ec2_sg_id            = module.security.ec2_sg_id
  instance_profile_name = module.iam.instance_profile_name
  target_group_arn     = module.alb.target_group_arn
  instance_type        = var.instance_type
  min_size             = var.asg_min_size
  max_size             = var.asg_max_size
  desired_capacity     = var.asg_desired_capacity
  db_secret_name       = module.database.secret_name
  db_host              = module.database.db_endpoint
  aws_region           = var.aws_region
}

module "monitoring" {
  source              = "./modules/monitoring"
  project             = var.project
  environment         = var.environment
  asg_name            = module.compute.asg_name
  alb_arn_suffix      = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  db_identifier       = module.database.db_identifier
  alarm_email         = var.alarm_email
}
