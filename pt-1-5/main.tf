###############################################################################
# main.tf — Recursos principals de la pràctica Pt1.5
#
# Arquitectura:
#   - 1 VPC (CIDR parametritzat amb var.vpc_cidr)
#   - N subxarxes públiques i N privades (var.subnet_count) amb count
#   - Internet Gateway + taula de rutes pública (0.0.0.0/0 -> IGW)
#   - Security Group: HTTP (80) obert, SSH (22) només des de var.my_ip,
#     ICMP només des de dins de la VPC i egress total
#   - Instàncies EC2 públiques i privades (var.instance_count x var.subnet_count)
#   - Bucket S3 condicional (var.create_s3_bucket)
###############################################################################

# ---------------------------------------------------------------------------
# Fonts de dades
# ---------------------------------------------------------------------------

# Zones de disponibilitat disponibles a la regió configurada.
# S'utilitzen per repartir les subxarxes entre AZ diferents.
data "aws_availability_zones" "available" {
  state = "available"
}

# Última AMI d'Amazon Linux 2023 (només s'usa si var.instance_ami és buida).
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

# Compte d'AWS actual: s'usa per fer únic el nom del bucket S3.
data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Valors calculats
# ---------------------------------------------------------------------------
locals {
  # AMI efectiva: la variable si té valor, si no l'última Amazon Linux 2023.
  ami_id = var.instance_ami != "" ? var.instance_ami : data.aws_ami.amazon_linux_2023.id

  # Nombre d'AZ disponibles (per no sortir de rang en repartir subxarxes).
  az_count = length(data.aws_availability_zones.available.names)
}

# ---------------------------------------------------------------------------
# VPC
# ---------------------------------------------------------------------------

# Xarxa principal. CIDR definit per la variable vpc_cidr (10.0.0.0/16).
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name    = "${var.project_name}-vpc"
    Project = var.project_name
  }
}

# ---------------------------------------------------------------------------
# Subxarxes públiques (count = var.subnet_count)
# ---------------------------------------------------------------------------

# Subxarxes públiques: rangs 10.0.0.0/24, 10.0.1.0/24, ... (cidrsubnet /24).
resource "aws_subnet" "public" {
  count = var.subnet_count

  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = data.aws_availability_zones.available.names[count.index % local.az_count]
  map_public_ip_on_launch = true

  tags = {
    Name    = "${var.project_name}-public-${count.index + 1}"
    Project = var.project_name
    Type    = "public"
  }
}

# ---------------------------------------------------------------------------
# Subxarxes privades (count = var.subnet_count)
# ---------------------------------------------------------------------------

# Subxarxes privades: rangs 10.0.2.0/24, 10.0.3.0/24, ... (sense solapar).
resource "aws_subnet" "private" {
  count = var.subnet_count

  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + var.subnet_count)
  availability_zone = data.aws_availability_zones.available.names[count.index % local.az_count]

  tags = {
    Name    = "${var.project_name}-private-${count.index + 1}"
    Project = var.project_name
    Type    = "private"
  }
}

# ---------------------------------------------------------------------------
# Internet Gateway
# ---------------------------------------------------------------------------

# Porta d'enllaç entre la VPC i Internet.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name    = "${var.project_name}-igw"
    Project = var.project_name
  }
}

# ---------------------------------------------------------------------------
# Taula de rutes pública
# ---------------------------------------------------------------------------

# Taula de rutes amb la ruta per defecte cap a l'Internet Gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name    = "${var.project_name}-rt-public"
    Project = var.project_name
  }
}

# Associació de la taula de rutes a cada subxarxa pública.
resource "aws_route_table_association" "public" {
  count = var.subnet_count

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id

  # Assegura que l'IGW i la ruta existeixen abans d'associar.
  depends_on = [aws_internet_gateway.main]
}

# ---------------------------------------------------------------------------
# Security Group
# ---------------------------------------------------------------------------

# Grup de seguretat amb les 4 regles demanades.
resource "aws_security_group" "web" {
  name        = "${var.project_name}-sg"
  description = "HTTP obert, SSH des de my_ip, ICMP intern i egress total"
  vpc_id      = aws_vpc.main.id

  # HTTP (80) des de qualsevol IP.
  ingress {
    description = "HTTP des de qualsevol IP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # SSH (22) només des de la xarxa indicada a var.my_ip.
  ingress {
    description = "SSH des de my_ip"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  # ICMP només des de dins de la VPC (var.vpc_cidr).
  ingress {
    description = "ICMP nomes des de dins de la VPC"
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = [var.vpc_cidr]
  }

  # Egress total cap a qualsevol IP.
  egress {
    description = "Tot el transit sortint"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.project_name}-sg"
    Project = var.project_name
  }
}

# ---------------------------------------------------------------------------
# Instàncies EC2 públiques (count = instance_count * subnet_count)
# ---------------------------------------------------------------------------

# Instàncies públiques repartides entre les subxarxes públiques.
resource "aws_instance" "public" {
  count = var.instance_count * var.subnet_count

  ami                         = local.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public[count.index % var.subnet_count].id
  vpc_security_group_ids      = [aws_security_group.web.id]
  associate_public_ip_address = true
  key_name                    = "vockey"

  tags = {
    Name    = "${var.project_name}-public-${count.index + 1}"
    Project = var.project_name
    Type    = "public"
  }

  # Espera que les rutes públiques estiguin associades abans de crear-les.
  depends_on = [aws_route_table_association.public]
}

# ---------------------------------------------------------------------------
# Instàncies EC2 privades (count = instance_count * subnet_count)
# ---------------------------------------------------------------------------

# Instàncies privades repartides entre les subxarxes privades (sense IP pública).
resource "aws_instance" "private" {
  count = var.instance_count * var.subnet_count

  ami                         = local.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.private[count.index % var.subnet_count].id
  vpc_security_group_ids      = [aws_security_group.web.id]
  associate_public_ip_address = false
  key_name                    = "vockey"

  tags = {
    Name    = "${var.project_name}-private-${count.index + 1}"
    Project = var.project_name
    Type    = "private"
  }

  depends_on = [aws_security_group.web]
}

# ---------------------------------------------------------------------------
# Bucket S3 condicional
# ---------------------------------------------------------------------------

# Bucket S3 que només es crea si create_s3_bucket = true.
# El nom inclou el projecte en minúscules i el compte per garantir unicitat.
resource "aws_s3_bucket" "this" {
  count = var.create_s3_bucket ? 1 : 0

  bucket = lower("${var.project_name}-pt15-${data.aws_caller_identity.current.account_id}")

  tags = {
    Name    = lower("${var.project_name}-pt15-${data.aws_caller_identity.current.account_id}")
    Project = var.project_name
  }
}
