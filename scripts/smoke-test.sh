#!/usr/bin/env bash
# homelab-stack — Smoke-Test (ohne äußeren Proxy).
#
# Prüft Container-Status und die direkt erreichbaren HTTP-Endpunkte.
# Die öffentlichen Subdomains werden erst mit DNS + äußerem Traefik testbar.
set -euo pipefail
cd "$(dirname "$0")/.."

set -a; . env/.env; set +a
[ -f secrets/generated.env ] && { set -a; . secrets/generated.env; set +a; }
: "${DOMAIN:?DOMAIN fehlt}"

fail=0
ok()   { printf '  ✅ %s\n' "$1"; }
bad()  { printf '  ❌ %s\n' "$1"; fail=1; }

check_http() { # name url [erwarteter-code]
  local name="$1" url="$2" want="${3:-200}" code
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$url" || true)
  if [ "$code" = "$want" ]; then ok "$name (HTTP $code)"; else bad "$name (HTTP ${code:-000}, erwartet $want)"; fi
}

echo "▶ Container …"
for c in traefik lldap authelia vault postgres gitea seaweedfs-master seaweedfs-volume seaweedfs-filer; do
  # Status wird direkt im naechsten Aufruf geprueft.
  health=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "homelab-stack-${c}-1" 2>/dev/null || echo missing)
  if [ "$health" = "healthy" ] || [ "$health" = "running" ]; then ok "$c: $health"; else bad "$c: $health"; fi
done

echo "▶ Dienste (intern) …"
check_http gitea "http://127.0.0.1:3000/api/v1/version"
check_http lldap "http://127.0.0.1:17170/health"
check_http seaweedfs-master "http://127.0.0.1:9333/cluster/healthz"
check_http seaweedfs-filer "http://127.0.0.1:8888/"

echo "▶ Routing über inneren Traefik (Host-Header) …"
for host in traefik authelia lldap vault gitea seaweedfs; do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 \
    -H "Host: ${host}.${DOMAIN}" "http://127.0.0.1${HOMELAB_SMOKE_PORT:-:80}/" || true)
  case "$code" in
    200|302|401|403) ok "Route ${host}.${DOMAIN} (HTTP $code)" ;;
    *) bad "Route ${host}.${DOMAIN} (HTTP ${code:-000})" ;;
  esac
done

echo "▶ Vault …"
vjson=$(docker compose -p homelab-stack exec -T vault sh -c \
  'VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json' 2>/dev/null || true)
if printf '%s' "$vjson" | grep -q '"sealed": *false'; then
  ok "Vault unsealed"
else
  bad "Vault sealed/nicht erreichbar"
fi

echo "▶ SeaweedFS S3 …"
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 \
  -H "Host: s3.seaweedfs.${DOMAIN}" \
  "http://127.0.0.1${HOMELAB_SMOKE_PORT:-:80}/" || true)
case "$code" in
  200|403) ok "S3-Route (HTTP $code)" ;;
  *) bad "S3-Route (HTTP ${code:-000})" ;;
esac

if [ "$fail" -eq 0 ]; then
  echo "smoke-test: ok"
else
  echo "smoke-test: FEHLER" >&2
  exit 1
fi
