#!/usr/bin/env bash
# Gitea seeden: Admin, Orgas, API-Token, Runner-Registration-Token (idempotent).
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . env/.env; set +a
[ -f secrets/generated.env ] && { set -a; . secrets/generated.env; set +a; }

BASE="http://127.0.0.1:3000"
ADMIN="${GITEA_ADMIN_USER:-homelab}"
PASS="${GITEA_ADMIN_PASSWORD:?GITEA_ADMIN_PASSWORD fehlt (secrets-init)}"
EMAIL="${GITEA_ADMIN_EMAIL:-admin@example.com}"

echo "▶ Warte auf Gitea …"
for _ in $(seq 1 90); do curl -fsS "$BASE/api/v1/version" >/dev/null 2>&1 && break; sleep 2; done
curl -fsS "$BASE/api/v1/version" >/dev/null || { echo "❌ Gitea nicht erreichbar" >&2; exit 1; }

echo "▶ Admin (idempotent) …"
if curl -fsS -u "$ADMIN:$PASS" "$BASE/api/v1/user" >/dev/null 2>&1; then
  echo "  = Admin-Login ok"
else
  docker compose -p homelab-stack exec -u git -T gitea \
    gitea admin user create --username "$ADMIN" --password "$PASS" --email "$EMAIL" \
    --admin --must-change-password=false >/dev/null 2>&1 || true
  if ! curl -fsS -u "$ADMIN:$PASS" "$BASE/api/v1/user" >/dev/null 2>&1; then
    echo "  ~ Admin existiert, setze Passwort zurück"
    docker compose -p homelab-stack exec -u git -T gitea \
      gitea admin user change-password --username "$ADMIN" --password "$PASS" >/dev/null 2>&1 || true
  fi
  curl -fsS -u "$ADMIN:$PASS" "$BASE/api/v1/user" >/dev/null 2>&1 \
    || { echo "❌ Admin-Login fehlgeschlagen" >&2; exit 1; }
  echo "  + Admin angelegt/aktualisiert"
fi

echo "▶ Orgas …"
for org in HomeLab HomeLab-analysis HomeLab-apps; do
  code=$(curl -s -o /dev/null -w '%{http_code}' -u "$ADMIN:$PASS" -X POST \
    "$BASE/api/v1/orgs" -H 'Content-Type: application/json' \
    -d "{\"username\":\"${org}\",\"visibility\":\"private\"}")
  echo "  ${org} → HTTP ${code}"
done

# Token wiederverwenden, wenn gültig; sonst neu erzeugen.
if [ -s secrets/gitea.token ] && \
   curl -fsS -H "Authorization: token $(cat secrets/gitea.token)" "$BASE/api/v1/user" >/dev/null 2>&1; then
  echo "▶ API-Token: vorhandenes Token gültig"
else
  echo "▶ API-Token erzeugen …"
  curl -fsS -u "$ADMIN:$PASS" -X POST "$BASE/api/v1/users/${ADMIN}/tokens" \
    -H 'Content-Type: application/json' \
    -d '{"name":"homelab-bootstrap","scopes":["all"]}' \
    | python3 -c "import sys,json;print(json.load(sys.stdin)['sha1'])" > secrets/gitea.token
  chmod 600 secrets/gitea.token
fi
GT=$(cat secrets/gitea.token)
curl -fsS -H "Authorization: token $GT" "$BASE/api/v1/user" >/dev/null \
  || { echo "❌ Gitea-API-Token ungültig" >&2; exit 1; }

echo "▶ Runner-Registration-Token …"
RUNNER=$(curl -s -H "Authorization: token $GT" -X GET \
  "$BASE/api/v1/admin/runners/registration-token" \
  | python3 -c "import sys,json;print(json.load(sys.stdin).get('token',''))" 2>/dev/null || true)
if [ -n "$RUNNER" ]; then
  sed -i '/^GITEA_RUNNER_TOKEN=/d' secrets/generated.env 2>/dev/null || true
  echo "GITEA_RUNNER_TOKEN=${RUNNER}" >> secrets/generated.env
  echo "   → GITEA_RUNNER_TOKEN in secrets/generated.env"
else
  echo "⚠️  Kein Runner-Registration-Token erhalten" >&2
fi

echo "gitea-seed: ok (API-Token: secrets/gitea.token)"

# ── Actions-Secrets je Repo setzen (nur vorhandene Werte) ─────────────────
echo "▶ Actions-Secrets je Repo …"
CI_TOKEN="$(cat secrets/ci-token.txt 2>/dev/null || true)"
CI_VAULT_ENDPOINT="${CI_VAULT_ENDPOINT:-http://vault:8200}"

put_secret() { # owner repo name value
  [ -n "${4:-}" ] || return 0
  local body code
  body=$(python3 -c 'import json,sys;print(json.dumps({"data":sys.argv[1]}))' "$4")
  code=$(curl -s -o /dev/null -w '%{http_code}' -X PUT \
    -H "Authorization: token $GT" -H 'Content-Type: application/json' \
    -d "$body" "$BASE/api/v1/repos/$1/$2/actions/secrets/$3")
  printf '    %s/%s %s → HTTP %s\n' "$1" "$2" "$3" "$code"
}

for org in HomeLab HomeLab-analysis HomeLab-apps; do
  repos=$(curl -s -H "Authorization: token $GT" \
    "$BASE/api/v1/orgs/${org}/repos?limit=50" \
    | python3 -c "import sys,json;print(' '.join(r['name'] for r in json.load(sys.stdin)))" 2>/dev/null || true)
  for repo in $repos; do
    put_secret "$org" "$repo" VAULT_ENDPOINT "$CI_VAULT_ENDPOINT"
    put_secret "$org" "$repo" VAULT_SECRET_PATH "${HOMELAB_VAULT_SECRET_PATH:-secret/data/homelab/dev}"
    put_secret "$org" "$repo" VAULT_TOKEN "${CI_TOKEN}"
    put_secret "$org" "$repo" HOMELAB_APP_DEPLOYER_TOKEN "${HOMELAB_APP_DEPLOYER_TOKEN:-}"
    put_secret "$org" "$repo" REGISTRY_API_USER "${REGISTRY_API_USER:-}"
    put_secret "$org" "$repo" REGISTRY_API_TOKEN "${REGISTRY_API_TOKEN:-}"
    put_secret "$org" "$repo" DEPLOY_SSH_URL "${DEPLOY_SSH_URL:-}"
    put_secret "$org" "$repo" DEPLOY_SSH_KEY "${DEPLOY_SSH_KEY:-}"
  done
done
echo "   (CI erreicht Vault über CI_VAULT_ENDPOINT=${CI_VAULT_ENDPOINT})"
