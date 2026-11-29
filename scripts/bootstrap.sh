#!/usr/bin/env bash
# homelab-stack — Ein-Kommando-Bootstrap
#
#   cp env/.env.example env/.env   # DOMAIN, ACME_EMAIL, TLS_MODE, … eintragen
#   scripts/bootstrap.sh
#
# Erzeugt Secrets, rendert Traefik- und Authelia-Config, startet den Stack,
# führt alle Init-/Seed-Schritte in der richtigen Reihenfolge aus und startet
# anschließend den Gitea-Runner. Idempotent (kann erneut laufen).
#
# Optionen:
#   --skip-init      nur Secrets rendern + Container starten
#   --with-apps      Profil "apps" (homelab-frontend/app-deployer) mitstarten
set -euo pipefail
cd "$(dirname "$0")/.."

SKIP_INIT=0
WITH_APPS=0
for arg in "$@"; do
  case "$arg" in
    --skip-init) SKIP_INIT=1 ;;
    --with-apps) WITH_APPS=1 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "❌ Unbekannte Option: $arg" >&2; exit 1 ;;
  esac
done

if [ ! -f env/.env ]; then
  echo "❌ env/.env fehlt — bitte 'cp env/.env.example env/.env' und ausfüllen." >&2
  exit 1
fi

set -a; . env/.env; set +a
: "${DOMAIN:?DOMAIN fehlt in env/.env}"
: "${ACME_EMAIL:?ACME_EMAIL fehlt in env/.env}"
TLS_MODE="${TLS_MODE:-behind-proxy}"

case "${TLS_MODE}" in
  behind-proxy) OVERLAY="compose/tls/behind-proxy.yml" ;;
  acme-http)    OVERLAY="compose/tls/acme-http.yml" ;;
  acme-dns)     OVERLAY="compose/tls/acme-dns.yml" ;;
  *) echo "❌ Unbekannter TLS_MODE='${TLS_MODE}' (behind-proxy|acme-http|acme-dns)" >&2; exit 1 ;;
esac

echo "▶ Secrets erzeugen/prüfen …"
bash init/secrets-init.sh
set -a; . secrets/generated.env; set +a
: "${LLDAP_ADMIN_PASSWORD:?LLDAP_ADMIN_PASSWORD fehlt in secrets/generated.env}"

echo "▶ Traefik-Dynamic-Config rendern (TLS_MODE=${TLS_MODE}) …"
case "${TLS_MODE}" in
  behind-proxy) ENTRYPOINT="web";      TLS_LINE="" ;;
  acme-http|acme-dns) ENTRYPOINT="websecure"; TLS_LINE="      tls: {certResolver: le}" ;;
esac
python3 - "${DOMAIN}" "${ENTRYPOINT}" "${TLS_LINE}" <<'PY'
import sys
dom, ent, tls = sys.argv[1], sys.argv[2], sys.argv[3]
src = open("compose/traefik/dynamic.yml.tmpl").read()
src = src.replace("__DOMAIN__", dom).replace("__ENTRYPOINT__", ent).replace("__TLS_LINE__", tls)
open("compose/traefik/dynamic.yml", "w").write(src)
print("   → compose/traefik/dynamic.yml")
PY

echo "▶ Authelia-Config rendern …"
if [ -n "${SMTP_HOST:-}" ]; then
  NOTIFIER_BLOCK="$(cat <<EOF
  smtp:
    address: "smtp://${SMTP_HOST}:${SMTP_PORT:-587}"
    username: "${SMTP_USER:-}"
    password: "${SMTP_PASSWORD:-}"
    sender: "${SMTP_FROM:-homelab@${DOMAIN}}"
EOF
)"
else
  NOTIFIER_BLOCK="$(cat <<'EOF'
  filesystem:
    filename: /data/notifications.txt
EOF
)"
fi
python3 - "${DOMAIN}" "${LLDAP_ADMIN_PASSWORD}" "${NOTIFIER_BLOCK}" <<'PY'
import sys
dom, bind_pw, notifier = sys.argv[1], sys.argv[2], sys.argv[3]
src = open("authelia/configuration.yml.tmpl").read()
out = (src.replace("__DOMAIN__", dom)
          .replace("__LLDAP_BIND_PASSWORD__", bind_pw)
          .replace("__NOTIFIER_BLOCK__", notifier))
open("secrets/authelia-config.yml", "w").write(out)
PY
chmod 600 secrets/authelia-config.yml
echo "   → secrets/authelia-config.yml"

echo "▶ Outer-Traefik-Info rendern …"
bash scripts/render-outer-traefik.sh

COMPOSE=(docker compose --env-file env/.env --env-file secrets/generated.env
  -f compose/docker-compose.yml -f "${OVERLAY}")

echo "▶ Basis-Stack starten …"
"${COMPOSE[@]}" up -d

wait_http() { # <name> <url> [versuche]
  local name="$1" url="$2" tries="${3:-90}"
  echo "   warte auf ${name} …"
  for _ in $(seq 1 "$tries"); do
    curl -fsS "$url" >/dev/null 2>&1 && return 0
    sleep 2
  done
  echo "❌ ${name} nicht erreichbar (${url})" >&2
  "${COMPOSE[@]}" ps >&2 || true
  return 1
}

wait_http gitea "http://127.0.0.1:3000/api/v1/version" 90
wait_http lldap "http://127.0.0.1:17170/health" 60
wait_http "seaweedfs-master" "http://127.0.0.1:9333/cluster/healthz" 60
for _ in $(seq 1 60); do
  out=$("${COMPOSE[@]}" exec -T vault sh -c \
    'VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json' 2>/dev/null || true)
  case "$out" in *'"initialized"'*) break ;; esac
  sleep 2
done

if [ "$SKIP_INIT" -eq 1 ]; then
  echo "✅ Stack gestartet (Init-Schritte übersprungen)."
  exit 0
fi

echo "▶ lldap seeden …";        bash init/lldap-init.sh
echo "▶ Vault init/unseal …";   bash init/vault-init.sh
# vault-init schreibt den Frontend-Token nach secrets/generated.env
set -a; . secrets/generated.env; set +a
echo "▶ Gitea seeden …";        bash init/gitea-seed.sh
echo "▶ Vault-App-Secrets …";   bash init/vault-seed.sh
echo "▶ SeaweedFS seeden …";    bash init/seaweedfs-init.sh

echo "▶ Zugangsdaten-Übersicht rendern …"
bash scripts/render-credentials.sh

echo "▶ Gitea-Runner starten …"
"${COMPOSE[@]}" --profile runner up -d gitea-runner

if [ "$WITH_APPS" -eq 1 ]; then
  echo "▶ App-Profil starten (homelab-frontend/app-deployer) …"
  if [ -z "${HOMELAB_FRONTEND_IMAGE:-}" ] || [ -z "${HOMELAB_APP_DEPLOYER_IMAGE:-}" ]; then
    echo "⚠️  HOMELAB_*_IMAGE nicht gesetzt — App-Profil übersprungen." >&2
  else
    "${COMPOSE[@]}" --profile apps up -d
  fi
fi

echo "▶ Smoke-Test …"
bash scripts/smoke-test.sh || echo "⚠️  Smoke-Test hatte Fehler — siehe Ausgabe oben." >&2

cat <<EOF

✅ Stack läuft (TLS_MODE=${TLS_MODE}, DOMAIN=${DOMAIN}).

📄 Outer-Traefik / DNS:
   out/OUTER_TRAEFIK.md
   out/outer-traefik.toml
   Backend: http://${OUTER_TRAEFIK_BACKEND:-homelab.internal}:${OUTER_TRAEFIK_BACKEND_PORT:-80}/

🔑 Zugangsdaten:
   out/CREDENTIALS.md (chmod 600, gitignored)

Nächste Schritte außerhalb dieser VM:
  * DNS: *.${DOMAIN} und s3.seaweedfs.${DOMAIN} → öffentliche IP
  * Äußerer Traefik: out/outer-traefik.toml übernehmen
    (Ziel: http://${OUTER_TRAEFIK_BACKEND:-homelab.internal}:${OUTER_TRAEFIK_BACKEND_PORT:-80}/)
  * Gitea-SSH: TCP ${HOMELAB_SSH_BIND:-2222} durchreichen (optional)

Status:  ${COMPOSE[*]} ps
Logs:    ${COMPOSE[*]} logs -f traefik authelia gitea
EOF
