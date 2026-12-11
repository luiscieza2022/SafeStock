terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = "us-east-2"

  default_tags {
    tags = {
      Proyecto  = "SafeStock"
      Ambiente  = "dev"
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

provider "aws" {
  alias  = "virginia"
  region = "us-east-1"
}