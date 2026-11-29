#!/usr/bin/env bash
# lldap: Admin/Gruppen sicherstellen (idempotent) — via lldap HTTP/GraphQL.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . env/.env; set +a
[ -f secrets/generated.env ] && { set -a; . secrets/generated.env; set +a; }
if [ -z "${LLDAP_ADMIN_PASSWORD:-}" ]; then echo "LLDAP_ADMIN_PASSWORD fehlt (secrets-init)" >&2; exit 1; fi

BASE="http://127.0.0.1:17170"

echo "▶ Warte auf lldap …"
READY=0
for _ in $(seq 1 60); do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$BASE/health" || true)
  [ "$code" = "200" ] && { READY=1; break; }
  sleep 2
done
[ "$READY" -eq 1 ] || { echo "❌ lldap /health nicht 200" >&2; exit 1; }

echo "▶ Login …"
TOKEN=""
for _ in $(seq 1 30); do
  resp=$(curl -s -w '\n%{http_code}' --max-time 5 -X POST "$BASE/auth/simple/login" \
    -H 'Content-Type: application/json' \
    -d "{\"username\":\"admin\",\"password\":\"${LLDAP_ADMIN_PASSWORD}\"}") || true
  code=${resp##*$'\n'}
  body=${resp%$'\n'*}
  if [ "$code" = "200" ]; then
    TOKEN=$(printf '%s' "$body" | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
    break
  fi
  sleep 2
done
[ -n "$TOKEN" ] || { echo "❌ lldap-Login fehlgeschlagen" >&2; exit 1; }

gql() {
  local q
  q=$(python3 -c 'import json,sys;print(json.dumps(sys.argv[1]))' "$1")
  curl -fsS -X POST "$BASE/api/graphql" \
    -H "Authorization: Bearer ${TOKEN}" -H 'Content-Type: application/json' \
    -d "{\"query\":${q}}"
}

EXIST=$(gql '{ groups { displayName } }' | python3 -c "import sys,json;print(' '.join(g['displayName'] for g in json.load(sys.stdin)['data']['groups']))")
for g in homelab_admins homelab_write; do
  if ! printf ' %s ' "$EXIST" | grep -q " ${g} "; then
    echo "  + Gruppe ${g}"
    gql "mutation { createGroup(name: \"${g}\") { id } }" >/dev/null
  else
    echo "  = Gruppe ${g} vorhanden"
  fi
done
echo "lldap-init: ok"
