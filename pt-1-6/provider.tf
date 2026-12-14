###############################################################################
# provider.tf — Configuració dels proveïdors
#
# Pràctica Pt1.6: VPC segura amb Bastion Host, NAT Gateway i ProxyJump.
#   - aws   : recursos d'infraestructura (region = var.region)
#   - tls   : generació de les 1 + N claus SSH
#   - local : escriptura dels fitxers .pem i de la configuració SSH
###############################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

provider "aws" {
  region = var.region

  # Tags comuns aplicats automàticament a tots els recursos que ho suporten.
  default_tags {
    tags = {
      Project   = var.project_name
      Practice  = "Pt1.6"
      ManagedBy = "Terraform"
    }
  }
}
