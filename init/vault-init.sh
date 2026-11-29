#!/usr/bin/env bash
# Vault init/unseal (Shamir-Keys auf Disk) + Basis-KV + Frontend-Token.
#
# ⚠️  SICHERHEITSHINWEIS (Entscheidung #2):
#   Die Shamir-Unseal-Keys liegen in ./secrets/vault-unseal.json direkt neben
#   den Secrets. Das ist bewusst für den unbeaufsichtigten Auto-Unseal in einem
#   Test-/Homelab-Setup. In Produktion ersetzen durch KMS-/Transit-Auto-Unseal
#   und die Keys getrennt/offline verwahren.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . env/.env; set +a
[ -f secrets/generated.env ] && { set -a; . secrets/generated.env; set +a; }

PROJ="homelab-stack"
v() { docker compose -p "$PROJ" exec -T -e VAULT_ADDR=http://127.0.0.1:8200 vault vault "$@"; }
# `vault status` liefert bei sealed den Exit-Code 2, obwohl JSON kommt.
vjson() { v status -format=json 2>/dev/null || true; }

echo "▶ Warte auf Vault …"
READY=0
for _ in $(seq 1 60); do
  if vjson | grep -q '"initialized"'; then READY=1; break; fi
  sleep 2
done
[ "$READY" -eq 1 ] || { echo "❌ Vault antwortet nicht" >&2; exit 1; }

if vjson | grep -q '"initialized": *true'; then
  echo "Vault bereits initialisiert."
else
  echo "▶ Vault initialisieren …"
  v operator init -key-shares=5 -key-threshold=3 -format=json > secrets/vault-unseal.json
  chmod 600 secrets/vault-unseal.json
  echo "⚠️  Unseal-Keys in secrets/vault-unseal.json — bitte sichern/ändern!"
fi

if [ ! -s secrets/vault-unseal.json ]; then
  echo "❌ Vault ist initialisiert, aber secrets/vault-unseal.json fehlt." >&2
  echo "   Ohne Unseal-Keys kein Zugriff. Backup einspielen oder Vault-Daten löschen." >&2
  exit 1
fi

echo "▶ Unseal …"
mapfile -t KEYS < <(python3 -c "import json;print('\n'.join(json.load(open('secrets/vault-unseal.json'))['unseal_keys_b64'][:3]))")
for k in "${KEYS[@]}"; do v operator unseal "$k" >/dev/null || true; done
if ! vjson | grep -q '"sealed": *false'; then
  echo "❌ Vault bleibt sealed" >&2
  exit 1
fi

echo "▶ KV v2 + Frontend-Token …"
# Erst einloggen, dann aktivieren: auf einer frischen Vault hat der CLI-Client
# noch keinen Token, `secrets enable` scheitert dann still (|| true) und alle
# spaeteren KV-Writes laufen in einen 403-preflight.
ROOT=$(python3 -c "import json;print(json.load(open('secrets/vault-unseal.json'))['root_token'])")
v login "$ROOT" >/dev/null
v secrets enable -version=2 -path=secret kv 2>/dev/null || true

v token create -policy=root -period=768h -field=token > secrets/frontend-token.txt
chmod 600 secrets/frontend-token.txt
# Für den App-Container (Profil "apps") bereitstellen.
if grep -q '^VAULT_TOKEN=' secrets/generated.env 2>/dev/null; then
  sed -i "s#^VAULT_TOKEN=.*#VAULT_TOKEN=$(cat secrets/frontend-token.txt)#" secrets/generated.env
else
  echo "VAULT_TOKEN=$(cat secrets/frontend-token.txt)" >> secrets/generated.env
fi
echo "   → secrets/frontend-token.txt + VAULT_TOKEN in generated.env"

echo "▶ Policy + AppRole (homelab-frontend) …"
v policy write homelab-frontend - <<'HCL'
path "secret/data/homelab/*"      { capabilities = ["read", "list"] }
path "secret/metadata/homelab/*"  { capabilities = ["read", "list"] }
HCL
v auth enable approle 2>/dev/null || true
v write auth/approle/role/homelab-frontend \
  token_policies=homelab-frontend token_ttl=1h token_max_ttl=24h >/dev/null
v read -field=role_id auth/approle/role/homelab-frontend/role-id > secrets/vault-role-id.txt
v write -f -field=secret_id auth/approle/role/homelab-frontend/secret-id > secrets/vault-secret-id.txt
chmod 600 secrets/vault-role-id.txt secrets/vault-secret-id.txt

echo "▶ CI-Token (Policy homelab-ci, nur lesen) …"
v policy write homelab-ci - <<'HCL'
path "secret/data/homelab/*"     { capabilities = ["read"] }
path "secret/metadata/homelab/*" { capabilities = ["read", "list"] }
HCL
v token create -policy=homelab-ci -period=720h -field=token > secrets/ci-token.txt
chmod 600 secrets/ci-token.txt

echo "vault-init: ok — Seed der App-Secrets via init/vault-seed.sh (nach gitea-seed)."
