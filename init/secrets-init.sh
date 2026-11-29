#!/usr/bin/env bash
# Erzeugt fehlende Secrets idempotent in ./secrets (Host-Verzeichnis, gitignored).
# Ergänzt außerdem neue Schlüssel in einer bereits vorhandenen generated.env.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p secrets

gen_file() { # <pfad> <bytes>
  if [ ! -s "$1" ]; then
    openssl rand -hex "$2" > "$1"
    echo "  + $1"
  fi
}

# Authelia (Datei-Secrets; >= 64 Zeichen)
gen_file secrets/authelia-jwt 64
gen_file secrets/authelia-session 64
gen_file secrets/authelia-storage 32

GEN=secrets/generated.env
touch "$GEN"

ensure_kv() { # <key> <value>
  if ! grep -q "^$1=" "$GEN" 2>/dev/null; then
    printf '%s=%s\n' "$1" "$2" >> "$GEN"
    echo "  + $1 (generated.env)"
  fi
}

ensure_kv GITEA_DB_PASSWORD "$(openssl rand -hex 16)"
ensure_kv GITEA_ADMIN_PASSWORD "$(openssl rand -hex 16)"
ensure_kv HOMELAB_DB_PASSWORD "$(openssl rand -hex 16)"
ensure_kv HOMELAB_APP_DEPLOYER_TOKEN "$(openssl rand -hex 24)"
ensure_kv LLDAP_ADMIN_PASSWORD "$(openssl rand -hex 16)"
ensure_kv LLDAP_JWT_SECRET "$(openssl rand -hex 32)"
ensure_kv SEAWEEDFS_ACCESS_KEY "$(openssl rand -hex 12)"
ensure_kv SEAWEEDFS_SECRET_KEY "$(openssl rand -hex 24)"

chmod 700 secrets
chmod 600 secrets/* 2>/dev/null || true
echo "secrets-init: ok"
