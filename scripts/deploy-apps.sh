#!/usr/bin/env bash
# Deployt das optionale App-Profil (homelab-frontend, app-deployer,
# app-gateway, homelab-postgres) auf einem bereits laufenden Core-Stack.
#
#   scripts/bootstrap.sh          # Core zuerst
#   scripts/deploy-apps.sh        # danach die Homelab-App-Services
#   scripts/deploy-apps.sh --pull # Images vorher explizit ziehen
#
# Idempotent: kann erneut laufen.
set -euo pipefail
cd "$(dirname "$0")/.."

PULL=0
for arg in "$@"; do
  case "$arg" in
    --pull) PULL=1 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "❌ Unbekannte Option: $arg" >&2; exit 1 ;;
  esac
done

if [ ! -f env/.env ]; then
  echo "❌ env/.env fehlt — zuerst 'cp env/.env.example env/.env' und ausfüllen." >&2
  exit 1
fi
if [ ! -f secrets/generated.env ]; then
  echo "❌ secrets/generated.env fehlt — zuerst scripts/bootstrap.sh ausführen." >&2
  exit 1
fi

set -a; . env/.env; set +a
set -a; . secrets/generated.env; set +a

if [ -z "${DOMAIN:-}" ]; then
  echo "❌ DOMAIN fehlt in env/.env" >&2
  exit 1
fi
TLS_MODE="${TLS_MODE:-behind-proxy}"
case "$TLS_MODE" in
  behind-proxy) OVERLAY="compose/tls/behind-proxy.yml" ;;
  acme-http)    OVERLAY="compose/tls/acme-http.yml" ;;
  acme-dns)     OVERLAY="compose/tls/acme-dns.yml" ;;
  *) echo "❌ Unbekannter TLS_MODE='$TLS_MODE'" >&2; exit 1 ;;
esac

COMPOSE=(docker compose --env-file env/.env --env-file secrets/generated.env
  -f compose/docker-compose.yml -f "$OVERLAY")

echo "▶ Core-Status prüfen …"
for svc in traefik vault lldap gitea postgres; do
  name="homelab-stack-${svc}-1"
  state=$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null || true)
  if [ "$state" != "true" ]; then
    echo "❌ ${name} läuft nicht — zuerst scripts/bootstrap.sh ausführen." >&2
    exit 1
  fi
done
echo "  ✅ Core läuft"

echo "▶ Images prüfen …"
FRONTEND="${HOMELAB_FRONTEND_IMAGE:-}"
DEPLOYER="${HOMELAB_APP_DEPLOYER_IMAGE:-}"
MISSING=0
case "$FRONTEND" in
  ""|*ghcr.io/macmattes-homelab*)
    echo "❌ HOMELAB_FRONTEND_IMAGE ist nicht gesetzt (oder noch ghcr.io/macmattes-homelab)." >&2
    MISSING=1 ;;
esac
case "$DEPLOYER" in
  ""|*ghcr.io/macmattes-homelab*)
    echo "❌ HOMELAB_APP_DEPLOYER_IMAGE ist nicht gesetzt (oder noch ghcr.io/macmattes-homelab)." >&2
    MISSING=1 ;;
esac
if [ "$MISSING" -eq 1 ]; then
  echo "   Bitte in env/.env echte, erreichbare Image-Referenzen eintragen." >&2
  echo "   Bei privater Registry vorher: docker login <registry>" >&2
  exit 1
fi
echo "  ✅ App-Images konfiguriert"

if [ -z "${VAULT_TOKEN:-}" ]; then
  echo "⚠️  VAULT_TOKEN ist leer — das Frontend kann Vault nicht lesen." >&2
fi

if [ "$PULL" -eq 1 ]; then
  echo "▶ App-Images ziehen …"
  "${COMPOSE[@]}" --profile apps pull
fi

echo "▶ App-Profil starten …"
"${COMPOSE[@]}" --profile apps up -d

wait_running() { # <container> <versuche>
  local name="$1" tries="${2:-60}" state
  for _ in $(seq 1 "$tries"); do
    state=$(docker inspect -f '{{.State.Status}}' "$name" 2>/dev/null || true)
    [ "$state" = "running" ] && return 0
    sleep 2
  done
  echo "❌ ${name} läuft nicht (Status: ${state:-missing})" >&2
  return 1
}

wait_healthy() { # <container> <versuche>
  local name="$1" tries="${2:-60}" health
  for _ in $(seq 1 "$tries"); do
    health=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$name" 2>/dev/null || true)
    case "$health" in healthy|running) return 0 ;; esac
    sleep 2
  done
  echo "❌ ${name} ist nicht healthy (Status: ${health:-missing})" >&2
  return 1
}

echo "▶ Auf App-Container warten …"
wait_healthy homelab-stack-homelab-postgres-1 60
wait_running homelab-stack-homelab-frontend-1 90
wait_running homelab-stack-app-deployer-1 60
wait_running homelab-stack-app-gateway-1 60

echo "▶ Outer-Traefik-Guide um App-Routen erweitern …"
bash scripts/render-outer-traefik.sh --with-apps

echo "▶ Smoke-Test (App-Routen) …"
PORT="${HOMELAB_SMOKE_PORT:-80}"
for host in "homelab.${DOMAIN}" "app.${DOMAIN}"; do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 \
    -H "Host: $host" "http://127.0.0.1:${PORT}/" || true)
  case "$code" in
    200|302|401|403|404) echo "  ✅ ${host} (HTTP $code)" ;;
    *) echo "  ⚠️  ${host} (HTTP ${code:-000})" ;;
  esac
done

cat <<EOF

✅ App-Profil läuft:
   homelab.${DOMAIN}  → homelab-frontend:8000
   app.${DOMAIN}      → app-gateway:80

Outer Traefik: out/OUTER_TRAEFIK.md / out/outer-traefik.toml (jetzt inkl. App-Routen)
Zugangsdaten: out/CREDENTIALS.md
EOF
