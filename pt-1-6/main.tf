###############################################################################
# main.tf — Recursos principals de la pràctica Pt1.6
#
# Arquitectura:
#   - 1 VPC 10.0.0.0/16 (DNS actiu)
#   - 1 subxarxa pública 10.0.1.0/24 + Internet Gateway + taula de rutes pública
#   - N subxarxes privades (10.0.2.0/24, 10.0.3.0/24, ...) repartides entre AZs
#   - 1 NAT Gateway (amb EIP) a la subxarxa pública + taula de rutes privada
#   - 1 Bastion Host amb IP Elàstica fixa
#   - N instàncies privades, una per subxarxa, sense IP pública
#   - Security Groups: Bastion SG i Private SG
#   - 1 + N claus SSH generades amb tls_private_key (.pem en local, 0400)
#   - Bucket S3 privat amb còpia de les 1 + N claus públiques (.pub)
#   - Fitxer ssh_config_per_connectar.txt generat amb templatefile()
###############################################################################

# ---------------------------------------------------------------------------
# Fonts de dades
# ---------------------------------------------------------------------------

# Zones de disponibilitat de la regió: s'usen per rotar les subxarxes privades.
data "aws_availability_zones" "available" {
  state = "available"
}

# Última AMI d'Amazon Linux 2023 (x86_64).
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Compte d'AWS actual: fa únic el nom del bucket S3.
data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Valors calculats
# ---------------------------------------------------------------------------
locals {
  name     = "${var.project_name}-pt16"
  az_names = data.aws_availability_zones.available.names
  az_count = length(local.az_names)

  # Subxarxa pública: 10.0.1.0/24 (índex 1 de /24 dins la /16).
  public_subnet_cidr = cidrsubnet(var.vpc_cidr, 8, 1)

  # Subxarxes privades: 10.0.2.0/24, 10.0.3.0/24, ... (índex 2 + i).
  private_subnet_cidrs = [
    for i in range(var.private_instance_count) : cidrsubnet(var.vpc_cidr, 8, i + 2)
  ]
}

# ===========================================================================
# BLOC 1 — XARXA
# ===========================================================================

# VPC principal amb resolució DNS i noms DNS actius.
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name    = "${local.name}-vpc"
    Project = var.project_name
  }
}

# Subxarxa pública (10.0.1.0/24): hi viuen el Bastió i el NAT Gateway.
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.public_subnet_cidr
  availability_zone       = local.az_names[0]
  map_public_ip_on_launch = true

  tags = {
    Name    = "${local.name}-public"
    Project = var.project_name
    Type    = "public"
  }
}

# N subxarxes privades. CIDR amb cidrsubnet() i AZ rotada amb l'operador %.
resource "aws_subnet" "private" {
  count = var.private_instance_count

  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.private_subnet_cidrs[count.index]
  availability_zone       = local.az_names[count.index % local.az_count]
  map_public_ip_on_launch = false

  tags = {
    Name    = "${local.name}-private-${count.index + 1}"
    Project = var.project_name
    Type    = "private"
  }
}

# Internet Gateway: sortida/entrada a Internet de la subxarxa pública.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name    = "${local.name}-igw"
    Project = var.project_name
  }
}

# Taula de rutes pública: 0.0.0.0/0 -> Internet Gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name    = "${local.name}-rt-public"
    Project = var.project_name
  }
}

# Associació explícita de la taula pública a la subxarxa pública.
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# IP Elàstica pròpia del NAT Gateway.
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name    = "${local.name}-eip-nat"
    Project = var.project_name
  }

  depends_on = [aws_internet_gateway.main]
}

# Un únic NAT Gateway (a la subxarxa PÚBLICA) compartit per totes les privades.
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id

  tags = {
    Name    = "${local.name}-nat"
    Project = var.project_name
  }

  # El NAT necessita que l'IGW existeixi per poder sortir a Internet.
  depends_on = [aws_internet_gateway.main]
}

# Taula de rutes privada: 0.0.0.0/0 -> NAT Gateway.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = {
    Name    = "${local.name}-rt-private"
    Project = var.project_name
  }
}

# Associació de TOTES les N subxarxes privades a la taula privada.
resource "aws_route_table_association" "private" {
  count = var.private_instance_count

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# ===========================================================================
# BLOC 2 — SECURITY GROUPS
# ===========================================================================

# Bastion SG: SSH d'entrada només des de var.allowed_ip i
# SSH de sortida només cap a les subxarxes privades.
resource "aws_security_group" "bastion" {
  name        = "${local.name}-bastion-sg"
  description = "SSH des de allowed_ip i SSH de sortida cap a les privades"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH des de allowed_ip"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ip]
  }

  egress {
    description = "SSH cap a les subxarxes privades"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = aws_subnet.private[*].cidr_block
  }

  tags = {
    Name    = "${local.name}-bastion-sg"
    Project = var.project_name
  }
}

# Private SG: SSH només des del Bastion SG i des de si mateix (self = true).
# Sortida total (via NAT) per a actualitzacions de paquets.
resource "aws_security_group" "private" {
  name        = "${local.name}-private-sg"
  description = "SSH nomes des del Bastion SG i entre privades"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "SSH des del Bastion SG"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  ingress {
    description = "SSH entre servidors privats"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    self        = true
  }

  egress {
    description = "Sortida a Internet via NAT Gateway"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${local.name}-private-sg"
    Project = var.project_name
  }
}

# ===========================================================================
# BLOC 3 — CLAUS SSH (1 + N)
# ===========================================================================

# Clau privada del Bastió.
resource "tls_private_key" "bastion" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# N claus privades, una per cada instància privada.
resource "tls_private_key" "private" {
  count = var.private_instance_count

  algorithm = "RSA"
  rsa_bits  = 4096
}

# Key pair d'AWS del Bastió (només la part pública).
resource "aws_key_pair" "bastion" {
  key_name   = "${local.name}-bastion"
  public_key = tls_private_key.bastion.public_key_openssh

  tags = {
    Name    = "${local.name}-bastion"
    Project = var.project_name
  }
}

# N key pairs d'AWS per a les privades.
resource "aws_key_pair" "private" {
  count = var.private_instance_count

  key_name   = "${local.name}-private-${count.index + 1}"
  public_key = tls_private_key.private[count.index].public_key_openssh

  tags = {
    Name    = "${local.name}-private-${count.index + 1}"
    Project = var.project_name
  }
}

# bastion.pem al directori local amb permisos 0400.
resource "local_file" "bastion_pem" {
  filename        = "${path.module}/bastion.pem"
  content         = tls_private_key.bastion.private_key_openssh
  file_permission = "0400"
}

# private-1.pem ... private-N.pem al directori local amb permisos 0400.
resource "local_file" "private_pem" {
  count = var.private_instance_count

  filename        = "${path.module}/private-${count.index + 1}.pem"
  content         = tls_private_key.private[count.index].private_key_openssh
  file_permission = "0400"
}

# ===========================================================================
# BLOC 2 — INSTÀNCIES EC2
# ===========================================================================

# Bastion Host a la subxarxa pública.
resource "aws_instance" "bastion" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.bastion.id]
  key_name               = aws_key_pair.bastion.key_name

  tags = {
    Name    = "${local.name}-bastion"
    Project = var.project_name
    Role    = "bastion"
  }

  depends_on = [aws_route_table_association.public]
}

# IP Elàstica fixa del Bastió.
resource "aws_eip" "bastion" {
  domain = "vpc"

  tags = {
    Name    = "${local.name}-eip-bastion"
    Project = var.project_name
  }

  depends_on = [aws_internet_gateway.main]
}

# Associació de l'EIP a la instància Bastió.
resource "aws_eip_association" "bastion" {
  instance_id   = aws_instance.bastion.id
  allocation_id = aws_eip.bastion.id
}

# N instàncies privades, cadascuna a la seva subxarxa i amb la seva clau.
resource "aws_instance" "private" {
  count = var.private_instance_count

  ami                         = data.aws_ami.amazon_linux_2023.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.private[count.index].id
  vpc_security_group_ids      = [aws_security_group.private.id]
  key_name                    = aws_key_pair.private[count.index].key_name
  associate_public_ip_address = false

  tags = {
    Name    = "${local.name}-private-${count.index + 1}"
    Project = var.project_name
    Role    = "private"
  }

  # Les privades surten a Internet pel NAT: cal que la ruta existeixi.
  depends_on = [aws_route_table_association.private]
}

# ===========================================================================
# BLOC 3 — BUCKET S3 PRIVAT AMB LES CLAUS PÚBLIQUES
# ===========================================================================

# Bucket S3 (nom únic amb el número de compte).
resource "aws_s3_bucket" "keys" {
  bucket        = lower("${local.name}-keys-${data.aws_caller_identity.current.account_id}")
  force_destroy = true

  tags = {
    Name    = lower("${local.name}-keys-${data.aws_caller_identity.current.account_id}")
    Project = var.project_name
  }
}

# Propietat dels objectes: el propietari del bucket (ACLs desactivades).
resource "aws_s3_bucket_ownership_controls" "keys" {
  bucket = aws_s3_bucket.keys.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Bloqueig total de l'accés públic.
resource "aws_s3_bucket_public_access_block" "keys" {
  bucket = aws_s3_bucket.keys.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Còpia de la clau pública del Bastió.
resource "aws_s3_object" "bastion_pub" {
  bucket       = aws_s3_bucket.keys.id
  key          = "public-keys/bastion.pub"
  content      = tls_private_key.bastion.public_key_openssh
  content_type = "text/plain"

  depends_on = [
    aws_s3_bucket_ownership_controls.keys,
    aws_s3_bucket_public_access_block.keys,
  ]
}

# Còpia de les N claus públiques de les privades (mai les .pem!).
resource "aws_s3_object" "private_pub" {
  count = var.private_instance_count

  bucket       = aws_s3_bucket.keys.id
  key          = "public-keys/private-${count.index + 1}.pub"
  content      = tls_private_key.private[count.index].public_key_openssh
  content_type = "text/plain"

  depends_on = [
    aws_s3_bucket_ownership_controls.keys,
    aws_s3_bucket_public_access_block.keys,
  ]
}

# ===========================================================================
# BLOC 4 — CONFIGURACIÓ SSH DINÀMICA (ProxyJump)
# ===========================================================================

# Genera ssh_config_per_connectar.txt a partir de la plantilla ssh_config.tpl.
resource "local_file" "ssh_config" {
  filename        = "${path.module}/ssh_config_per_connectar.txt"
  file_permission = "0644"
  content = templatefile("${path.module}/ssh_config.tpl", {
    bastion_ip  = aws_eip.bastion.public_ip
    private_ips = aws_instance.private[*].private_ip
    ssh_user    = var.ssh_user
  })
}
