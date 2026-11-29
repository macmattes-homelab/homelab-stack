#!/usr/bin/env bash
# SeaweedFS: S3-Buckets + S3-Zugangsdaten (idempotent).
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . env/.env; set +a
[ -f secrets/generated.env ] && { set -a; . secrets/generated.env; set +a; }
: "${SEAWEEDFS_ACCESS_KEY:?fehlt (secrets-init)}"
: "${SEAWEEDFS_SECRET_KEY:?fehlt (secrets-init)}"

echo "▶ Warte auf SeaweedFS …"
for _ in $(seq 1 60); do
  curl -fsS "http://127.0.0.1:9333/cluster/healthz" >/dev/null 2>&1 \
    && curl -fsS "http://127.0.0.1:8888/" >/dev/null 2>&1 && break
  sleep 2
done

weed_shell() {
  docker compose -p homelab-stack exec -T seaweedfs-filer \
    weed shell -master=seaweedfs-master:9333
}

echo "▶ Buckets …"
printf 's3.bucket.create -name homelab-dev\ns3.bucket.create -name homelab-prod\n' | weed_shell || true

echo "▶ S3-Zugangsdaten …"
printf 's3.configure -access_key=%s -secret_key=%s -user=homelab -actions=Admin -apply\n' \
  "$SEAWEEDFS_ACCESS_KEY" "$SEAWEEDFS_SECRET_KEY" | weed_shell || true

echo "seaweedfs-init: ok (Buckets: homelab-dev, homelab-prod)"
