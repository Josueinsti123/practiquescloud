# Pt1.5 — Infraestructura bàsica a AWS amb Terraform

Pràctica d'**Infraestructura com a Codi (IaC)** amb Terraform sobre AWS. Es crea una VPC
amb subxarxes públiques i privades generades dinàmicament, un Internet Gateway, un
Security Group amb regles concretes, instàncies EC2 públiques i privades i un bucket S3
que només es crea si la variable `create_s3_bucket` està activada.

| Camp | Valor |
|---|---|
| Assignatura | Mòdul OPT: Cloud Computing (ASIX2) |
| Pràctica | Pt1.5 (A1 RA1) |
| Autor | Josué Córdova |
| Proveïdor | Amazon Web Services (AWS) |
| Regió per defecte | `us-east-1` |
| Eina IaC | Terraform >= 1.5 |
| Codi | [`pt-1-5/`](.) |

---

## 1. Objectiu

- Configurar el proveïdor d'AWS amb la variable `region`.
- Crear una VPC amb el CIDR de `vpc_cidr` (`10.0.0.0/16`).
- Crear **2 subxarxes públiques i 2 privades** amb `count`/`for_each` i la variable
  `subnet_count`, amb CIDRs sense solapar.
- Crear un **Internet Gateway** i una **taula de rutes pública** (`0.0.0.0/0 → IGW`)
  associada a les subxarxes públiques.
- Crear un **Security Group** amb:
  - HTTP (80) des de qualsevol IP.
  - SSH (22) només des de `my_ip`.
  - ICMP només des de dins de la VPC (`vpc_cidr`).
  - Egress total cap a qualsevol IP.
- Crear instàncies **públiques i privades** amb `count`, repartides entre subxarxes,
  amb IP pública només a les públiques.
- Crear un **bucket S3 condicional** (`create_s3_bucket = true`).
- Exportar IDs, IPs públiques, IPs privades i el nom del bucket amb `outputs.tf`.

---

## 2. Arquitectura desplegada

| Recurs | Nom | Detall |
|---|---|---|
| VPC | `practiquescloud-vpc` | CIDR `10.0.0.0/16`, DNS support i hostnames |
| Subxarxes públiques | `practiquescloud-public-1..N` | `10.0.0.0/24`, `10.0.1.0/24`, … amb IP pública automàtica |
| Subxarxes privades | `practiquescloud-private-1..N` | `10.0.2.0/24`, `10.0.3.0/24`, … sense IP pública |
| Internet Gateway | `practiquescloud-igw` | Connectat a la VPC |
| Taula de rutes | `practiquescloud-rt-public` | `0.0.0.0/0 → IGW`, associada a les subxarxes públiques |
| Security Group | `practiquescloud-sg` | HTTP 80, SSH 22 (`my_ip`), ICMP (`vpc_cidr`), egress total |
| Instàncies públiques | `practiquescloud-public-1..N` | `t3.micro`, clau `vockey`, IP pública |
| Instàncies privades | `practiquescloud-private-1..N` | `t3.micro`, clau `vockey`, sense IP pública |
| Bucket S3 | `practiquescloud-pt15-<compte>` | Només si `create_s3_bucket = true` |

### Topologia de xarxa

![Topologia de la infraestructura](assets/topologia.png)

> Diagrama fet amb **draw.io** (font editable: `assets/topologia.drawio`).

---

## 3. Estructura del repositori

```text
practiquescloud/
└── pt-1-5/
    ├── assets/
    │   ├── topologia.drawio     # Font editable del diagrama (draw.io)
    │   └── topologia.png        # Diagrama exportat
    ├── provider.tf              # Configuració del proveïdor AWS (region = var.region)
    ├── variables.tf             # Les 9 variables de l'exercici
    ├── main.tf                  # VPC, subxarxes, IGW, rutes, SG, EC2 i S3
    ├── outputs.tf               # IDs, IPs i nom del bucket
    └── README.md                # Aquesta documentació
```

---

## 4. Variables (`variables.tf`)

| Variable | Tipus | Per defecte | Descripció |
|---|---|---|---|
| `region` | `string` | `us-east-1` | Regió d'AWS |
| `project_name` | `string` | `practiquescloud` | Nom del projecte (tags i bucket) |
| `instance_count` | `number` | `1` | Instàncies per subxarxa |
| `subnet_count` | `number` | `2` | Subxarxes per cada tipus (públiques i privades) |
| `instance_type` | `string` | `t3.micro` | Tipus d'instància EC2 |
| `instance_ami` | `string` | `""` | AMI ID (buit = última Amazon Linux 2023) |
| `create_s3_bucket` | `bool` | `true` | Crear el bucket S3 o no |
| `vpc_cidr` | `string` | `10.0.0.0/16` | Bloc CIDR de la VPC |
| `my_ip` | `string` | `0.0.0.0/0` | CIDR permès per SSH |

---

## 5. Disseny de xarxa

Amb `subnet_count = 2` i `vpc_cidr = 10.0.0.0/16`, els CIDRs es calculen amb
`cidrsubnet()` (màscara `/24`) i no se solapen:

| Subxarxa | CIDR | Tipus | AZ |
|---|---|---|---|
| Public Subnet 1 | `10.0.0.0/24` | Pública | `us-east-1a` |
| Public Subnet 2 | `10.0.1.0/24` | Pública | `us-east-1b` |
| Private Subnet 1 | `10.0.2.0/24` | Privada | `us-east-1a` |
| Private Subnet 2 | `10.0.3.0/24` | Privada | `us-east-1b` |

Les subxarxes públiques tenen `map_public_ip_on_launch = true`; les privades no.
Les zones de disponibilitat s'obtenen dinàmicament amb `data.aws_availability_zones`.

---

## 6. Security Group

| Regla | Protocol | Port | Origen |
|---|---|---|---|
| HTTP | TCP | 80 | `0.0.0.0/0` |
| SSH | TCP | 22 | `var.my_ip` |
| ICMP | ICMP | -1 | `var.vpc_cidr` |
| Egress | Tots | -1 | `0.0.0.0/0` |

> Per limitar SSH a la teva IP, canvia `my_ip` (per exemple
> `terraform apply -var="my_ip=203.0.113.10/32"`).

---

## 7. Instàncies EC2

- **Públiques:** `count = var.instance_count * var.subnet_count`. Cada instància
  s'assigna a una subxarxa pública amb `count.index % var.subnet_count` i té
  `associate_public_ip_address = true`.
- **Privades:** mateix `count`, assignades a les subxarxes privades amb
  `associate_public_ip_address = false`.
- Totes fan servir `var.instance_type` (`t3.micro`), l'AMI de `local.ami_id` i la clau
  `vockey`.
- Les instàncies públiques fan `depends_on` de les associacions de la taula de rutes.

---

## 8. Bucket S3 condicional

```hcl
resource "aws_s3_bucket" "this" {
  count  = var.create_s3_bucket ? 1 : 0
  bucket = lower("${var.project_name}-pt15-${data.aws_caller_identity.current.account_id}")
  # ...
}
```

- Si `create_s3_bucket = true` → es crea **1** bucket.
- Si `create_s3_bucket = false` → `count = 0` i no es crea res.
- El nom inclou `var.project_name` en minúscules i el número de compte per garantir
  unicitat global.

---

## 9. Outputs (`outputs.tf`)

| Output | Contingut |
|---|---|
| `public_instance_ids` | IDs de les instàncies públiques |
| `public_instance_public_ips` | IPs públiques de les públiques |
| `public_instance_private_ips` | IPs privades de les públiques |
| `private_instance_ids` | IDs de les instàncies privades |
| `private_instance_private_ips` | IPs privades de les privades |
| `all_instance_ids` | IDs de totes les instàncies |
| `s3_bucket_name` | Nom del bucket o `"No s'ha creat cap bucket S3"` |

El output del bucket està protegit amb `try(...)`, de manera que **no falla** quan
`create_s3_bucket = false`.

---

## 10. Requisits previs

1. Terraform >= 1.5 instal·lat.
2. Credencials d'AWS actives (`~/.aws/credentials` o variables d'entorn).
3. El parell de claus `vockey` creat a la regió (a AWS Academy Learner Lab ja existeix).

---

## 11. Procediment pas a pas

```bash
cd practiquescloud/pt-1-5

# 1. Inicialitzar el proveïdor
terraform init

# 2. Formatejar i validar
terraform fmt
terraform validate

# 3. Revisar el pla
terraform plan

# 4. Desplegar
terraform apply -auto-approve

# 5. Veure els outputs
terraform output
```

### Verificació amb AWS CLI

```bash
export AWS_DEFAULT_REGION=us-east-1

# VPC i subxarxes
aws ec2 describe-vpcs --filters "Name=tag:Project,Values=practiquescloud" --output table
aws ec2 describe-subnets --filters "Name=tag:Project,Values=practiquescloud" \
  --query "Subnets[].{Name:Tags[?Key=='Name']|[0].Value,CIDR:CidrBlock,AZ:AvailabilityZone,Public:MapPublicIpOnLaunch}" \
  --output table

# Instàncies
aws ec2 describe-instances --filters "Name=tag:Project,Values=practiquescloud" \
  --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,ID:InstanceId,Type:InstanceType,State:State.Name,PublicIP:PublicIpAddress,PrivateIP:PrivateIpAddress}" \
  --output table

# Bucket S3
aws s3 ls | grep practiquescloud
```

### Provar el bucket condicional

```bash
# Sense bucket
terraform apply -auto-approve -var="create_s3_bucket=false"
terraform output s3_bucket_name   # -> "No s'ha creat cap bucket S3"

# Amb bucket
terraform apply -auto-approve -var="create_s3_bucket=true"
```

---

## 12. Resultat del desplegament i evidències

Desplegament real a `us-east-1` amb `terraform apply -auto-approve` (compte
`332431158925`). La infraestructura resultant és:

| Recurs | ID / valor |
|---|---|
| VPC | `vpc-0c933b2fec5d06170` (`10.0.0.0/16`) |
| Public Subnet 1 | `subnet-020d98495643085b8` · `10.0.0.0/24` · `us-east-1a` |
| Public Subnet 2 | `subnet-08bff86309239726c` · `10.0.1.0/24` · `us-east-1b` |
| Private Subnet 1 | `subnet-03811bcb378f9b287` · `10.0.2.0/24` · `us-east-1a` |
| Private Subnet 2 | `subnet-0aa2ccb57ebf76240` · `10.0.3.0/24` · `us-east-1b` |
| Internet Gateway | `igw-093e4560e2f665442` |
| Taula de rutes pública | `rtb-07db10405dd739516` (`0.0.0.0/0 → IGW`) |
| Security Group | `sg-0f0a2faebade33e22` (`practiquescloud-sg`) |
| Bucket S3 | `practiquescloud-pt15-332431158925` |

### Instàncies EC2

| Nom | ID | Tipus | AZ | IP privada | IP pública |
|---|---|---|---|---|---|
| `practiquescloud-public-1` | `i-0ec92e23d541650c0` | `t3.micro` | `us-east-1a` | `10.0.0.213` | `13.220.252.78` |
| `practiquescloud-public-2` | `i-028506ee68122b7ed` | `t3.micro` | `us-east-1b` | `10.0.1.113` | `54.87.62.243` |
| `practiquescloud-private-1` | `i-07b9615e23fb66ea8` | `t3.micro` | `us-east-1a` | `10.0.2.16` | — |
| `practiquescloud-private-2` | `i-0da7da11adcd357e8` | `t3.micro` | `us-east-1b` | `10.0.3.154` | — |

### Captures de verificació

> Captures **reals** de pantalla d'una finestra de PowerShell amb la meva WSL (Ubuntu),
> on s'han executat les ordres en viu (AWS CLI i Terraform).

**VPC, subxarxes, Internet Gateway i taula de rutes:**

![VPC, subxarxes, IGW i taula de rutes](assets/vpc_subnets.png)

**Security Group amb les 4 regles:**

![Security Group](assets/security_group.png)

**Instàncies EC2 públiques i privades:**

![Instàncies EC2](assets/instances.png)

**Bucket S3 condicional:**

![Bucket S3](assets/s3_bucket.png)

**`terraform output`:**

![terraform output](assets/terraform_output.png)

> Nota: a AWS Academy, una política SCP bloqueja `s3:GetBucketObjectLockConfiguration`.
> Per això `terraform plan` pot fallar en refrescar el bucket; es pot revisar amb
> `terraform plan -refresh=false` o verificar el bucket amb `aws s3api list-buckets`.

---

## 13. Bones pràctiques aplicades

- **Tags:** tots els recursos porten `Project = var.project_name` (a més de `Name`),
  i el proveïdor defineix `default_tags`.
- **Comentaris:** cada bloc de `main.tf` té un comentari explicatiu.
- **`depends_on`:** les associacions de rutes depenen de l'IGW i les instàncies
  públiques depenen de les associacions de la taula de rutes.
- **Variables:** els valors de xarxa i còmput estan parametritzats (regió, CIDR, tipus, AMI, IP d'SSH).
- **Bucles:** `count` a les subxarxes i a les instàncies, amb CIDRs calculats i sense
  solapament.

---

## 14. Neteja

```bash
terraform destroy -auto-approve
```

---

## 15. Autor

**Josué Córdova** — ASIX2, INS Provençana
Mòdul OPT: Cloud Computing — Curs 2026-2027
