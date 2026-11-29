#!/usr/bin/env bash
# Seedet App-Secrets im Vault (nach init/gitea-seed.sh ausführen).
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . env/.env; set +a
[ -f secrets/generated.env ] && { set -a; . secrets/generated.env; set +a; }

PROJ="homelab-stack"
ROOT=$(python3 -c "import json;print(json.load(open('secrets/vault-unseal.json'))['root_token'])")
v() { docker compose -p "$PROJ" exec -T -e VAULT_ADDR=http://127.0.0.1:8200 vault vault "$@"; }
v login "$ROOT" >/dev/null

GT="$(cat secrets/gitea.token 2>/dev/null || true)"
DEPLOYER="${HOMELAB_APP_DEPLOYER_TOKEN:-}"
FRONTEND_URL="https://homelab.${DOMAIN}"
SECRET_PATH="${HOMELAB_VAULT_SECRET_PATH:-secret/data/homelab/dev}"
KV_PATH="${SECRET_PATH#secret/data/}"

v kv put "secret/${KV_PATH}" \
  GITEA_TOKEN="${GT}" \
  HOMELAB_APP_DEPLOYER_TOKEN="${DEPLOYER}" \
  HOMELAB_FRONTEND_URL="${FRONTEND_URL}" \
  HOMELAB_SEAWEEDFS_ACCESS_KEY="${SEAWEEDFS_ACCESS_KEY:-}" \
  HOMELAB_SEAWEEDFS_SECRET_KEY="${SEAWEEDFS_SECRET_KEY:-}"

echo "vault-seed: ok → secret/${KV_PATH}"
