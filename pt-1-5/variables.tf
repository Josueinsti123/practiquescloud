###############################################################################
# variables.tf — Variables de la pràctica Pt1.5
#
# Les 9 variables demanades a l'enunciat, amb el seu tipus i valor per defecte.
###############################################################################

# Regió d'AWS on es desplega tota la infraestructura.
variable "region" {
  description = "Regió d'AWS"
  type        = string
  default     = "us-east-1"
}

# Nom del projecte: s'utilitza als tags i al nom del bucket S3.
variable "project_name" {
  description = "Nom del projecte"
  type        = string
  default     = "practiquescloud"
}

# Nombre d'instàncies EC2 per cada subxarxa (pública i privada).
variable "instance_count" {
  description = "Nombre d'instàncies per subxarxa"
  type        = number
  default     = 1
}

# Nombre de subxarxes de cada tipus (públiques i privades).
variable "subnet_count" {
  description = "Nombre de subxarxes per cada tipus (públiques i privades)"
  type        = number
  default     = 2
}

# Tipus d'instància EC2.
variable "instance_type" {
  description = "Tipus d'instància EC2"
  type        = string
  default     = "t3.micro"
}

# AMI a utilitzar. Si es deixa buida, s'agafa l'última Amazon Linux 2023.
variable "instance_ami" {
  description = "AMI ID de la instància (buit = última Amazon Linux 2023)"
  type        = string
  default     = ""
}

# Si és true, es crea el bucket S3; si és false, no es crea.
variable "create_s3_bucket" {
  description = "Crear el bucket S3 (true/false)"
  type        = bool
  default     = true
}

# Bloc CIDR de la VPC (10.0.0.0/16 = 10.0.0.0 màscara 255.255.0.0).
variable "vpc_cidr" {
  description = "Bloc CIDR de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

# Xarxa permesa per SSH. Per defecte, qualsevol IP (0.0.0.0/0).
variable "my_ip" {
  description = "CIDR permès per SSH (per defecte 0.0.0.0/0)"
  type        = string
  default     = "0.0.0.0/0"
}
