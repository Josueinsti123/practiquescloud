###############################################################################
# outputs.tf — Outputs de la pràctica Pt1.5
#
# Retorna IDs, IPs públiques i IPs privades de totes les instàncies, i el nom
# del bucket S3 (protegit si create_s3_bucket = false).
###############################################################################

# IDs de les instàncies públiques.
output "public_instance_ids" {
  description = "IDs de les instàncies públiques"
  value       = aws_instance.public[*].id
}

# IPs públiques de les instàncies públiques.
output "public_instance_public_ips" {
  description = "IPs públiques de les instàncies públiques"
  value       = aws_instance.public[*].public_ip
}

# IPs privades de les instàncies públiques.
output "public_instance_private_ips" {
  description = "IPs privades de les instàncies públiques"
  value       = aws_instance.public[*].private_ip
}

# IDs de les instàncies privades.
output "private_instance_ids" {
  description = "IDs de les instàncies privades"
  value       = aws_instance.private[*].id
}

# IPs privades de les instàncies privades (no tenen IP pública).
output "private_instance_private_ips" {
  description = "IPs privades de les instàncies privades"
  value       = aws_instance.private[*].private_ip
}

# IDs de totes les instàncies (públiques + privades).
output "all_instance_ids" {
  description = "IDs de totes les instàncies"
  value       = concat(aws_instance.public[*].id, aws_instance.private[*].id)
}

# Nom del bucket S3. Si no s'ha creat, retorna un missatge en lloc d'error.
output "s3_bucket_name" {
  description = "Nom del bucket S3 creat (o missatge si no s'ha creat)"
  value       = try(aws_s3_bucket.this[0].bucket, "No s'ha creat cap bucket S3")
}
