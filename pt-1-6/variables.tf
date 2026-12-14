###############################################################################
# variables.tf — Variables de la pràctica Pt1.6
#
# Totes les variables tenen tipus, descripció i valor per defecte.
# La variable clau és private_instance_count (N), que escala subxarxes privades,
# instàncies privades, claus SSH, objectes S3 i entrades de ~/.ssh/config.
###############################################################################

# Regió d'AWS on es desplega tota la infraestructura.
variable "region" {
  description = "Regió d'AWS on es desplega la infraestructura"
  type        = string
  default     = "us-east-1"
}

# Nom del projecte: s'utilitza als tags, als noms dels recursos i del bucket.
variable "project_name" {
  description = "Nom del projecte (tags i prefix dels recursos)"
  type        = string
  default     = "practiquescloud"
}

# Bloc CIDR de la VPC.
variable "vpc_cidr" {
  description = "Bloc CIDR de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

# Nombre d'instàncies privades (i de subxarxes privades i claus privades).
variable "private_instance_count" {
  description = "Nombre d'instàncies privades (N). Cada una té la seva subxarxa i la seva clau"
  type        = number
  default     = 2

  validation {
    condition     = var.private_instance_count >= 1 && var.private_instance_count <= 20
    error_message = "private_instance_count ha d'estar entre 1 i 20."
  }
}

# IP (en format CIDR) des d'on es permet SSH cap al Bastió.
# Recomanat: la teva IP pública amb /32 (p.ex. curl -s https://checkip.amazonaws.com).
variable "allowed_ip" {
  description = "CIDR des d'on es permet SSH (22) cap al Bastió, p.ex. 203.0.113.10/32"
  type        = string
  default     = "0.0.0.0/0"

  validation {
    condition     = can(cidrhost(var.allowed_ip, 0))
    error_message = "allowed_ip ha de ser un CIDR vàlid (p.ex. 203.0.113.10/32)."
  }
}

# Tipus d'instància EC2 (Bastió i privades).
variable "instance_type" {
  description = "Tipus d'instància EC2"
  type        = string
  default     = "t3.micro"
}

# Usuari SSH de l'AMI (Amazon Linux 2023 = ec2-user).
variable "ssh_user" {
  description = "Usuari SSH de l'AMI utilitzada"
  type        = string
  default     = "ec2-user"
}
