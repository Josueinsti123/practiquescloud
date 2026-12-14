# Pt1.6 — VPC segura amb Bastion Host, NAT Gateway i ProxyJump (Terraform)

Pràctica d'**Infraestructura com a Codi** amb Terraform sobre AWS. Es desplega una
arquitectura de xarxa segura (VPC amb subxarxa pública i **N** subxarxes privades) on
les instàncies privades només són accessibles a través d'un **Bastion Host** amb IP
Elàstica, fent servir **ProxyJump** des de la màquina local. Cada instància té la seva
pròpia clau SSH generada per Terraform, i totes les claus públiques es guarden com a
còpia de seguretat en un **bucket S3 privat**.

| Camp | Valor |
|---|---|
| Assignatura | Mòdul OPT: Cloud Computing (ASIX2) |
| Pràctica | Pt1.6 (A1 RA1) |
| Autor | Josué Córdova |
| Data | 14/12/2026 |
| Proveïdor | Amazon Web Services (AWS) |
| Regió | `us-east-1` |
| Eina IaC | Terraform >= 1.5 (provadors `aws ~> 5.0`, `tls ~> 4.0`, `local ~> 2.5`) |
| Codi | [`pt-1-6/`](.) |

---

## 1. Objectiu

- Crear una **VPC `10.0.0.0/16`** amb DNS actiu, **1 subxarxa pública** (`10.0.1.0/24`)
  amb Internet Gateway i **N subxarxes privades** calculades amb `cidrsubnet()` i
  repartides (rotades) entre zones de disponibilitat.
- Donar sortida a Internet a les privades amb **un únic NAT Gateway** (amb EIP pròpia).
- Desplegar **1 Bastion Host** amb **IP Elàstica fixa** i **N servidors privats**, un per
  subxarxa, sense IP pública.
- Aïllar el trànsit amb dos **Security Groups** (Bastion SG i Private SG).
- Generar **1 + N claus SSH** (`tls_private_key` + `aws_key_pair`), desar els `.pem` en
  local amb permisos `0400` i pujar els `.pub` a un **bucket S3 privat**.
- Generar la configuració SSH amb **`templatefile()`** i automatitzar la configuració
  local amb **`setup_ssh.sh`** per connectar amb `ssh private-N` via **ProxyJump**.

---

## 2. Arquitectura

![Topologia de la infraestructura](assets/topologia.png)

> Diagrama fet amb **draw.io** i icones oficials d'AWS (font editable:
> [`assets/topologia.drawio`](assets/topologia.drawio)). Mostra el desplegament real amb
> `private_instance_count = 3`.

| Recurs | Nom Terraform | Detall |
|---|---|---|
| VPC | `aws_vpc.main` | `10.0.0.0/16`, `enable_dns_support` i `enable_dns_hostnames` = `true` |
| Subxarxa pública | `aws_subnet.public` | `10.0.1.0/24`, `us-east-1a`, IP pública automàtica |
| Subxarxes privades | `aws_subnet.private[count]` | `count = var.private_instance_count`, `10.0.2.0/24`, `10.0.3.0/24`, … |
| Internet Gateway | `aws_internet_gateway.main` | Connectat a la VPC |
| Taula de rutes pública | `aws_route_table.public` | `0.0.0.0/0 → IGW` + associació **explícita** |
| EIP del NAT | `aws_eip.nat` | IP Elàstica pròpia del NAT |
| NAT Gateway | `aws_nat_gateway.main` | **Un sol NAT** a la subxarxa **pública** |
| Taula de rutes privada | `aws_route_table.private` | `0.0.0.0/0 → NAT`, associada a **les N** privades |
| Bastion SG | `aws_security_group.bastion` | In 22 ← `var.allowed_ip` · Out 22 → CIDRs privats |
| Private SG | `aws_security_group.private` | In 22 ← Bastion SG i `self = true` · Out tot (via NAT) |
| Claus SSH | `tls_private_key` + `aws_key_pair` | 1 (bastió) + N (privades), RSA 4096 |
| Fitxers `.pem` | `local_file` | `bastion.pem`, `private-N.pem` amb `file_permission = "0400"` |
| Bastion Host | `aws_instance.bastion` | `t3.micro`, Amazon Linux 2023, clau `bastion` |
| EIP del bastió | `aws_eip.bastion` + `aws_eip_association.bastion` | IP pública fixa |
| Instàncies privades | `aws_instance.private[count]` | Una per subxarxa, sense IP pública, clau individual |
| Bucket S3 | `aws_s3_bucket.keys` | `practiquescloud-pt16-keys-<compte>` |
| Privacitat S3 | `aws_s3_bucket_public_access_block` + `aws_s3_bucket_ownership_controls` | Bloqueig públic total + `BucketOwnerEnforced` |
| Claus públiques a S3 | `aws_s3_object` | `public-keys/bastion.pub` + `public-keys/private-N.pub` |
| Config SSH | `local_file.ssh_config` | `ssh_config_per_connectar.txt` generat amb `templatefile()` |

---

## 3. Estructura del repositori

```text
practiquescloud/
└── pt-1-6/
    ├── assets/
    │   ├── topologia.drawio        # Font editable del diagrama
    │   ├── topologia.png           # Diagrama exportat
    │   ├── vpc_subnets.png         # Captura: VPC (DNS) i subxarxes
    │   ├── rutes_nat.png           # Captura: IGW, NAT Gateway i taules de rutes
    │   ├── security_group.png      # Captura: Bastion SG i Private SG
    │   ├── instances.png           # Captura: instàncies, EIPs i key pairs
    │   ├── s3_bucket.png           # Captura: bucket S3 i claus .pub
    │   ├── terraform_output.png    # Captura: terraform output
    │   ├── setup_ssh.png           # Captura: setup_ssh.sh (idempotent) i ~/.ssh/config
    │   ├── ssh_bastion_private1.png   # Captura: ssh bastion i ssh private-1
    │   └── ssh_private2_private3.png  # Captura: ssh private-2/3 i prova ProxyJump
    ├── .gitignore                  # Protegeix *.pem, *.tfstate, .terraform/...
    ├── provider.tf                 # Provadors aws, tls i local (region = var.region)
    ├── variables.tf                # Variables tipades amb descripció i default
    ├── main.tf                     # Xarxa, SGs, claus, EC2, S3 i config SSH
    ├── outputs.tf                  # EIP del bastió, IPs privades, bucket...
    ├── ssh_config.tpl              # Plantilla dinàmica de ~/.ssh/config
    ├── setup_ssh.sh                # Script de configuració local (idempotent)
    └── README.md                   # Aquesta documentació
```

> Fitxers generats en executar (**no es pugen** a GitHub gràcies al `.gitignore`):
> `bastion.pem`, `private-N.pem`, `ssh_config_per_connectar.txt`, `terraform.tfstate*`,
> `.terraform/` i `.terraform.lock.hcl`.

---

## 4. Variables (`variables.tf`)

| Variable | Tipus | Per defecte | Descripció |
|---|---|---|---|
| `region` | `string` | `us-east-1` | Regió d'AWS |
| `project_name` | `string` | `practiquescloud` | Prefix dels recursos i tag `Project` |
| `vpc_cidr` | `string` | `10.0.0.0/16` | Bloc CIDR de la VPC |
| `private_instance_count` | `number` | **`2`** | N: instàncies privades, subxarxes privades i claus (validat 1–20) |
| `allowed_ip` | `string` | `0.0.0.0/0` | CIDR des d'on s'accepta SSH al bastió (validat amb `cidrhost()`) |
| `instance_type` | `string` | `t3.micro` | Tipus d'instància |
| `ssh_user` | `string` | `ec2-user` | Usuari SSH de l'AMI (Amazon Linux 2023) |

> **Important:** cal passar sempre la teva IP pública a `allowed_ip`, per exemple:
> `terraform apply -var="allowed_ip=$(curl -s https://checkip.amazonaws.com)/32"`.
> El valor per defecte només existeix perquè la variable tingui default; en el
> desplegament real s'ha restringit a una única IP `/32`.

---

## 5. Disseny de xarxa

Els CIDRs privats es calculen amb `cidrsubnet(var.vpc_cidr, 8, i + 2)` i les AZs es
roten amb `data.aws_availability_zones.available.names[i % length(...)]`:

| Subxarxa | CIDR | AZ | Taula de rutes |
|---|---|---|---|
| Pública | `10.0.1.0/24` | `us-east-1a` | `rt-public` (`0.0.0.0/0 → IGW`) |
| Privada 1 | `10.0.2.0/24` | `us-east-1a` | `rt-private` (`0.0.0.0/0 → NAT`) |
| Privada 2 | `10.0.3.0/24` | `us-east-1b` | `rt-private` |
| Privada 3 | `10.0.4.0/24` | `us-east-1c` | `rt-private` |
| Privada N | `10.0.(N+1).0/24` | `names[(N-1) % nAZ]` | `rt-private` |

- Hi ha **un sol NAT Gateway**, a la subxarxa pública i amb la seva EIP, compartit per
  totes les privades (evita el sobrecost d'un NAT per subxarxa).
- Totes les associacions de taules de rutes són **explícites**.

---

## 6. Security Groups

**Bastion SG** (`practiquescloud-pt16-bastion-sg`)

| Direcció | Protocol | Port | Origen / destí |
|---|---|---|---|
| Ingress | TCP | 22 | `var.allowed_ip` (la meva IP `/32`) |
| Egress | TCP | 22 | CIDRs de les subxarxes privades (`aws_subnet.private[*].cidr_block`) |

**Private SG** (`practiquescloud-pt16-private-sg`)

| Direcció | Protocol | Port | Origen / destí |
|---|---|---|---|
| Ingress | TCP | 22 | Bastion SG |
| Ingress | TCP | 22 | `self = true` (entre servidors privats) |
| Egress | Tots | — | `0.0.0.0/0` (sortida via NAT per a actualitzacions) |

> El bastió **no té cap altra sortida** que SSH cap a les privades: és un punt de salt
> pur. Les privades no són accessibles des d'Internet en cap cas.

---

## 7. Claus SSH (1 + N) i bucket S3

```hcl
resource "tls_private_key" "private" {
  count     = var.private_instance_count
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "local_file" "private_pem" {
  count           = var.private_instance_count
  filename        = "${path.module}/private-${count.index + 1}.pem"
  content         = tls_private_key.private[count.index].private_key_openssh
  file_permission = "0400"
}

resource "aws_s3_object" "private_pub" {
  count   = var.private_instance_count
  bucket  = aws_s3_bucket.keys.id
  key     = "public-keys/private-${count.index + 1}.pub"
  content = tls_private_key.private[count.index].public_key_openssh
}
```

- El bastió té la seva clau (`bastion.pem`) i cada privada la seva (`private-N.pem`).
- **El bastió no emmagatzema cap clau privada**: amb ProxyJump l'autenticació contra les
  privades es fa des de la màquina local a través del túnel.
- A S3 només es pugen les **claus públiques** (`.pub`), mai els `.pem`.
- El bucket té `aws_s3_bucket_public_access_block` (els 4 flags a `true`) i
  `aws_s3_bucket_ownership_controls` (`BucketOwnerEnforced`, ACLs desactivades).

---

## 8. Plantilla `ssh_config.tpl` i script `setup_ssh.sh`

La plantilla genera `ssh_config_per_connectar.txt` amb `templatefile()`, amb un bloc
`Host bastion` (IP Elàstica) i un bucle `%{ for }` que crea `private-1` … `private-N`:

```text
Host bastion
    HostName ${bastion_ip}
    User ${ssh_user}
    IdentityFile ~/.ssh/bastion.pem
    ...
%{ for i, ip in private_ips ~}
Host private-${i + 1}
    HostName ${ip}
    User ${ssh_user}
    IdentityFile ~/.ssh/private-${i + 1}.pem
    ProxyJump bastion
    ...
%{ endfor ~}
```

`setup_ssh.sh`:

1. Mou tots els `.pem` del directori a `~/.ssh/` i hi aplica `chmod 400`.
2. Afegeix el contingut de `ssh_config_per_connectar.txt` a `~/.ssh/config` entre els
   marcadors `# >>> pt-1-6 ProxyJump ... >>>` i `# <<< pt-1-6 ProxyJump <<<`.
3. **Idempotència:** si el bloc ja existeix, l'elimina i el torna a escriure
   actualitzat (IPs noves o més/menys privades), de manera que **mai es duplica**.
4. Fa servir un `known_hosts` propi (`~/.ssh/known_hosts_pt-1-6`) i n'esborra les
   empremtes antigues de les IPs del desplegament, perquè les IPs reutilitzades en
   nous desplegaments no donin errors de *host key*.

---

## 9. Outputs (`outputs.tf`)

| Output | Contingut |
|---|---|
| `bastion_eip` | IP Elàstica fixa del bastió |
| `bastion_instance_id` | ID de la instància bastió |
| `private_instance_ips` | IPs privades de les N instàncies |
| `private_instance_ids` | IDs de les N instàncies |
| `private_subnets` | CIDR i AZ de cada subxarxa privada |
| `public_subnet_cidr` | CIDR de la subxarxa pública |
| `nat_gateway_public_ip` | EIP del NAT Gateway |
| `vpc_id` | ID de la VPC |
| `s3_bucket_name` | Nom del bucket |
| `s3_public_keys` | Claus `.pub` pujades a S3 |
| `local_pem_files` | Fitxers `.pem` generats |
| `ssh_commands` | `ssh bastion`, `ssh private-1` … `ssh private-N` |

---

## 10. Requisits previs

1. Terraform >= 1.5.
2. Credencials d'AWS actives (`~/.aws/credentials`; a AWS Academy, *AWS Details → AWS CLI*).
3. Client OpenSSH >= 7.3 (per a `ProxyJump`) i Bash (Linux, macOS o WSL).

---

## 11. Procediment pas a pas

### 11.1 Desplegament

```bash
cd practiquescloud/pt-1-6

terraform init
terraform fmt
terraform validate

# Desplegament per defecte (N = 2), amb SSH restringit a la meva IP
MYIP=$(curl -s https://checkip.amazonaws.com)
terraform apply -var="allowed_ip=${MYIP}/32"

# Escalar a 3 instàncies privades
terraform apply -var="private_instance_count=3" -var="allowed_ip=${MYIP}/32"
```

### 11.2 Configuració local (post-apply)

```bash
chmod +x setup_ssh.sh
./setup_ssh.sh
```

### 11.3 Connexió

```bash
ssh bastion       # directament al bastió (EIP)
ssh private-1     # via ProxyJump bastion
ssh private-2
ssh private-3     # ... fins a private-N
```

### 11.4 Verificació amb AWS CLI

```bash
export AWS_DEFAULT_REGION=us-east-1
aws ec2 describe-subnets --filters "Name=tag:Practice,Values=Pt1.6" \
  --query "Subnets[].{Name:Tags[?Key=='Name']|[0].Value,CIDR:CidrBlock,AZ:AvailabilityZone}" --output table
aws ec2 describe-instances --filters "Name=tag:Practice,Values=Pt1.6" \
  --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,PrivateIP:PrivateIpAddress,PublicIP:PublicIpAddress,Key:KeyName}" --output table
aws s3 ls s3://$(terraform output -raw s3_bucket_name) --recursive
```

---

## 12. Resultat real del desplegament

Desplegament real a `us-east-1` (compte d'AWS Academy) amb `private_instance_count = 3`.
Primer es va fer l'`apply` amb el valor per defecte (N = 2) i després es va escalar a
N = 3: Terraform va crear només la subxarxa, la instància, la clau, el `.pub` i
l'associació nous, i va **actualitzar** l'egress del Bastion SG amb el nou CIDR.

| Recurs | ID / valor |
|---|---|
| VPC | `vpc-00e43c2f05c2d31ea` (`10.0.0.0/16`, DNS support + hostnames) |
| Subxarxa pública | `subnet-009610f31d8d0a81d` · `10.0.1.0/24` · `us-east-1a` |
| Privada 1 | `subnet-0711b0d8e7cbb1224` · `10.0.2.0/24` · `us-east-1a` |
| Privada 2 | `subnet-05588144bc5ecef7e` · `10.0.3.0/24` · `us-east-1b` |
| Privada 3 | `subnet-0c9fd34fd2a7d804a` · `10.0.4.0/24` · `us-east-1c` |
| Internet Gateway | `igw-03fa06ac431b841ad` |
| NAT Gateway | `nat-05660a4a777582c8b` · EIP `32.192.151.171` |
| RT pública | `rtb-0ec3034cc2578d67c` (`0.0.0.0/0 → igw-03fa06ac431b841ad`) |
| RT privada | `rtb-0bf4ad6f6d596df48` (`0.0.0.0/0 → nat-05660a4a777582c8b`, 3 subxarxes) |
| Bastion SG | `sg-07e3989a4ebb21668` |
| Private SG | `sg-0c90ebd87aaf6c426` |
| Bucket S3 | `practiquescloud-pt16-keys-332431158925` |

### Instàncies EC2

| Nom | ID | AZ | IP privada | IP pública | Key pair |
|---|---|---|---|---|---|
| `practiquescloud-pt16-bastion` | `i-0816a239b291bf91f` | `us-east-1a` | `10.0.1.156` | **`100.50.139.18`** (EIP) | `practiquescloud-pt16-bastion` |
| `practiquescloud-pt16-private-1` | `i-04ee4b808be7550ec` | `us-east-1a` | `10.0.2.225` | — | `practiquescloud-pt16-private-1` |
| `practiquescloud-pt16-private-2` | `i-0b219e668c21ccf36` | `us-east-1b` | `10.0.3.44` | — | `practiquescloud-pt16-private-2` |
| `practiquescloud-pt16-private-3` | `i-081184b4976554bc2` | `us-east-1c` | `10.0.4.231` | — | `practiquescloud-pt16-private-3` |

### Proves realitzades

| Prova | Resultat |
|---|---|
| `ssh bastion` | ✅ Connecta a `ip-10-0-1-156` per l'EIP `100.50.139.18` |
| `ssh private-1/2/3` | ✅ Connecta a cada privada **via ProxyJump** (`Authenticated to 10.0.3.44 (via proxy)`) |
| Sortida a Internet des d'una privada | ✅ `curl checkip` retorna `32.192.151.171` = EIP del NAT |
| Sortida a Internet des del bastió | ⛔ Bloquejada (només egress 22 cap a les privades), com s'esperava |
| SSH entre privades (`self = true`) | ✅ `private-1 → 10.0.3.44:22` obert |
| `./setup_ssh.sh` executat diverses vegades | ✅ Un sol bloc `pt-1-6` a `~/.ssh/config` (idempotent) |
| Permisos de les claus | ✅ `-r--------` (400) a `~/.ssh/*.pem` |

### Captures de verificació

> Captures **reals** de pantalla d'una finestra de PowerShell amb la meva WSL (Ubuntu),
> on s'han executat les ordres en viu (AWS CLI, Terraform i sessions SSH reals).
> Les imatges s'han fet amb el servidor MCP
> [screen-capture-mcp](https://github.com/kmoulder/screen-capture-mcp)
> (`take_screenshot` amb `window_title`). La meva IP pública s'emmascara amb un `sed`
> que es veu a la mateixa ordre.

**VPC (amb DNS actiu) i subxarxes multi-AZ:**

![VPC i subxarxes](assets/vpc_subnets.png)

**Internet Gateway, NAT Gateway i taules de rutes (amb les associacions explícites):**

![IGW, NAT i rutes](assets/rutes_nat.png)

**Security Groups (Bastion SG i Private SG):**

![Security Groups](assets/security_group.png)

**Instàncies EC2, IPs Elàstiques i key pairs (1 + N):**

![Instàncies EC2](assets/instances.png)

**Bucket S3 privat amb les claus públiques:**

![Bucket S3](assets/s3_bucket.png)

**`terraform output`:**

![terraform output](assets/terraform_output.png)

**`setup_ssh.sh`: claus a `~/.ssh` (400), execució repetida sense duplicar i bloc generat:**

![setup_ssh.sh](assets/setup_ssh.png)

**`ssh bastion` (sense sortida a Internet) i `ssh private-1` via ProxyJump (surt per l'EIP del NAT):**

![ssh bastion i private-1](assets/ssh_bastion_private1.png)

**`ssh private-2` (regla `self` cap a private-3), `ssh private-3` i prova del salt amb `ssh -v`:**

![ssh private-2 i private-3](assets/ssh_private2_private3.png)

---

## 13. Incidències i solucions

| Incidència | Causa | Solució |
|---|---|---|
| `AccessDenied: s3:GetBucketObjectLockConfiguration` a l'`apply` | Una SCP d'AWS Academy bloqueja aquesta lectura que fa el provider després de crear el bucket; el bucket queda *tainted* | `terraform untaint aws_s3_bucket.keys` i `terraform apply -refresh=false` (el bucket es crea correctament; només falla la lectura) |
| `./setup_ssh.sh: Permission denied` | L'script havia perdut el bit d'execució en editar-lo des de Windows | `chmod +x setup_ssh.sh` (el bit queda desat a Git) |
| Línies en blanc acumulades a `~/.ssh/config` en re-executar l'script | En eliminar el bloc antic quedava la línia de separació | L'`awk` de l'script elimina les línies en blanc finals abans d'afegir el bloc nou |
| Avís *post-quantum key exchange* en connectar | OpenSSH local molt recent contra el servidor d'AL2023 | Només és informatiu; no afecta la connexió |
| `ssh bastion` → *Connection timed out* | La IP pública de la xarxa del centre va canviar i ja no coincidia amb `allowed_ip` | Tornar a aplicar amb la IP nova: `terraform apply -var="allowed_ip=$(curl -s https://checkip.amazonaws.com)/32" ...` (només canvia el Bastion SG: `0 added, 1 changed`) |
| `terraform apply` demana `init` | S'havia esborrat `.terraform.lock.hcl` abans del commit | `terraform init` de nou |
| screen-capture-mcp: *Screenshot failed* (error de sintaxi de PowerShell) | El servidor passava l'script amb `-Command` + `JSON.stringify`, i els salts de línia arribaven com a `\n` literal | Canviat a `-EncodedCommand` (UTF-16LE base64) a `src/index.ts` i recompilat |

---

## 14. Bones pràctiques aplicades

- **Mínim privilegi a la xarxa:** SSH al bastió només des d'una IP `/32`; el bastió
  només pot sortir per SSH cap a les privades; les privades no tenen IP pública.
- **Una clau per màquina** i cap clau privada al bastió (ProxyJump).
- **Secrets fora del repositori:** `.gitignore` propi amb `*.pem`, `*.tfstate`,
  `.terraform/`, `*.tfvars` i `ssh_config_per_connectar.txt`.
- **Escalabilitat:** tot depèn de `private_instance_count` (subxarxes, instàncies,
  claus, objectes S3, rutes i entrades SSH).
- **Cost:** un únic NAT Gateway compartit.
- **Tags:** `Name` i `Project` a cada recurs + `default_tags` (`Project`, `Practice`,
  `ManagedBy`).
- **Validacions** a les variables (`private_instance_count` entre 1 i 20, `allowed_ip`
  ha de ser un CIDR vàlid).

---

## 15. Neteja

Cal passar les mateixes variables que a l'`apply`:

```bash
terraform destroy -var="private_instance_count=3" -var="allowed_ip=${MYIP}/32"
```

Opcionalment, treure el bloc de `~/.ssh/config` i les claus:

```bash
sed -i '/# >>> pt-1-6 ProxyJump/,/# <<< pt-1-6 ProxyJump <<</d' ~/.ssh/config
rm -f ~/.ssh/bastion.pem ~/.ssh/private-*.pem ~/.ssh/known_hosts_pt-1-6
```

---

## 16. Autor

**Josué Córdova** — ASIX2, INS Provençana
Mòdul OPT: Cloud Computing — Curs 2026-2027
