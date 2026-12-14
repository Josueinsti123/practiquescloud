###############################################################################
# outputs.tf — Outputs de la pràctica Pt1.6
###############################################################################

# ID de la VPC.
output "vpc_id" {
  description = "ID de la VPC"
  value       = aws_vpc.main.id
}

# CIDR de la subxarxa pública.
output "public_subnet_cidr" {
  description = "CIDR de la subxarxa pública"
  value       = aws_subnet.public.cidr_block
}

# CIDR i AZ de cada subxarxa privada.
output "private_subnets" {
  description = "Subxarxes privades (CIDR i AZ)"
  value = {
    for i, s in aws_subnet.private : "private-${i + 1}" => "${s.cidr_block} (${s.availability_zone})"
  }
}

# IP Elàstica fixa del Bastió.
output "bastion_eip" {
  description = "IP Elàstica (pública i fixa) del Bastion Host"
  value       = aws_eip.bastion.public_ip
}

# ID de la instància Bastió.
output "bastion_instance_id" {
  description = "ID de la instància Bastion Host"
  value       = aws_instance.bastion.id
}

# IP pública del NAT Gateway.
output "nat_gateway_public_ip" {
  description = "IP Elàstica del NAT Gateway"
  value       = aws_eip.nat.public_ip
}

# IDs de les instàncies privades.
output "private_instance_ids" {
  description = "IDs de les instàncies privades"
  value       = aws_instance.private[*].id
}

# IPs privades de les instàncies privades.
output "private_instance_ips" {
  description = "IPs privades de les instàncies privades"
  value       = aws_instance.private[*].private_ip
}

# Nom del bucket S3 amb les claus públiques.
output "s3_bucket_name" {
  description = "Bucket S3 privat amb les claus públiques"
  value       = aws_s3_bucket.keys.bucket
}

# Objectes .pub pujats al bucket.
output "s3_public_keys" {
  description = "Claus públiques emmagatzemades a S3"
  value       = concat([aws_s3_object.bastion_pub.key], aws_s3_object.private_pub[*].key)
}

# Fitxers .pem generats en local.
output "local_pem_files" {
  description = "Claus privades generades en local (es mouen a ~/.ssh amb setup_ssh.sh)"
  value       = concat([basename(local_file.bastion_pem.filename)], [for f in local_file.private_pem : basename(f.filename)])
}

# Ordres SSH per connectar un cop executat setup_ssh.sh.
output "ssh_commands" {
  description = "Ordres per connectar-se després d'executar ./setup_ssh.sh"
  value       = concat(["ssh bastion"], [for i in range(var.private_instance_count) : "ssh private-${i + 1}"])
}
