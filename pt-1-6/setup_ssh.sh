#!/usr/bin/env bash
###############################################################################
# setup_ssh.sh — Configuració local post-apply (Pt1.6)
#
#   1. Mou totes les claus .pem generades per Terraform a ~/.ssh/
#   2. Hi aplica chmod 400
#   3. Afegeix el contingut de ssh_config_per_connectar.txt a ~/.ssh/config
#      de forma IDEMPOTENT: el bloc va entre marcadors i, si ja existeix,
#      es substitueix (no es duplica mai).
#
# Ús:  chmod +x setup_ssh.sh && ./setup_ssh.sh
###############################################################################
set -euo pipefail

# Directori on hi ha l'script (i els fitxers generats per Terraform).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SSH_DIR="${HOME}/.ssh"
SSH_CONFIG="${SSH_DIR}/config"
KNOWN_HOSTS="${SSH_DIR}/known_hosts_pt-1-6"
GENERATED="${SCRIPT_DIR}/ssh_config_per_connectar.txt"

BEGIN_MARK="# >>> pt-1-6 ProxyJump (generat per Terraform) >>>"
END_MARK="# <<< pt-1-6 ProxyJump <<<"

# --- Comprovacions prèvies ---------------------------------------------------
if [[ ! -f "${GENERATED}" ]]; then
  echo "ERROR: no existeix ${GENERATED}. Executa primer 'terraform apply'." >&2
  exit 1
fi

# --- 1. Preparar ~/.ssh ------------------------------------------------------
mkdir -p "${SSH_DIR}"
chmod 700 "${SSH_DIR}"
touch "${SSH_CONFIG}"
chmod 600 "${SSH_CONFIG}"

# --- 2. Moure les claus .pem i aplicar chmod 400 -----------------------------
shopt -s nullglob
pems=("${SCRIPT_DIR}"/*.pem)
shopt -u nullglob

if (( ${#pems[@]} == 0 )); then
  echo "[i] No hi ha fitxers .pem nous a ${SCRIPT_DIR} (potser ja s'havien mogut)."
else
  for pem in "${pems[@]}"; do
    dest="${SSH_DIR}/$(basename "${pem}")"
    # Si ja existeix una clau antiga (0400), cal permís d'escriptura per substituir-la.
    [[ -f "${dest}" ]] && chmod 600 "${dest}"
    mv -f "${pem}" "${dest}"
    chmod 400 "${dest}"
    echo "[+] $(basename "${pem}") -> ${dest} (400)"
  done
fi

# --- 3. Actualitzar ~/.ssh/config sense duplicar -----------------------------
if grep -qF "${BEGIN_MARK}" "${SSH_CONFIG}"; then
  # El bloc ja existeix: l'eliminem per tornar-lo a escriure actualitzat
  # (IPs noves, més o menys instàncies privades...).
  tmp="$(mktemp)"
  # (també s'eliminen les línies en blanc finals perquè no s'acumulin)
  awk -v b="${BEGIN_MARK}" -v e="${END_MARK}" '
    $0 == b {skip = 1; next}
    $0 == e {skip = 0; next}
    !skip {lines[++n] = $0}
    END {
      while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
      for (i = 1; i <= n; i++) print lines[i]
    }
  ' "${SSH_CONFIG}" > "${tmp}"
  cat "${tmp}" > "${SSH_CONFIG}"
  rm -f "${tmp}"
  echo "[~] Bloc pt-1-6 ja existent a ${SSH_CONFIG}: s'actualitza (sense duplicar)."
else
  echo "[+] Afegint el bloc pt-1-6 a ${SSH_CONFIG}."
fi

# Línia en blanc de separació si el fitxer no és buit.
[[ -s "${SSH_CONFIG}" ]] && echo "" >> "${SSH_CONFIG}"
cat "${GENERATED}" >> "${SSH_CONFIG}"

# --- 4. Netejar empremtes antigues (IPs reutilitzades en nous desplegaments) --
touch "${KNOWN_HOSTS}"
chmod 600 "${KNOWN_HOSTS}"
for host in $(awk '/^[[:space:]]*HostName/ {print $2}' "${GENERATED}"); do
  ssh-keygen -R "${host}" -f "${KNOWN_HOSTS}" >/dev/null 2>&1 || true
done

# --- Resum ---------------------------------------------------------------------
echo
echo "Hosts disponibles:"
grep -E '^Host ' "${GENERATED}" | awk '{print "  ssh " $2}'
