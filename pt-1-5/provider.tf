###############################################################################
# provider.tf — Configuració del proveïdor AWS
#
# Pràctica Pt1.5: infraestructura bàsica amb Terraform.
# El proveïdor fa servir la variable `region` (no s'hardcodeja la regió).
###############################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region

  # Tags comuns aplicats automàticament a tots els recursos que ho suporten.
  default_tags {
    tags = {
      Project   = var.project_name
      Practice  = "Pt1.5"
      ManagedBy = "Terraform"
    }
  }
}
