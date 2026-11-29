# Runbook

## Start (ein Kommando)

```bash
cp env/.env.example env/.env      # DOMAIN, ACME_EMAIL, TLS_MODE, TRUSTED_PROXY_IPS …
scripts/bootstrap.sh
```

`bootstrap.sh` erzeugt Secrets, rendert Traefik- und Authelia-Config, startet den
Stack, führt `lldap-init` → `vault-init` → `gitea-seed` → `vault-seed` →
`seaweedfs-init` aus und startet danach den Gitea-Runner. Der Lauf ist idempotent.

Optionen:
* `--skip-init` — nur Secrets rendern + Container starten
* `--with-apps` — zusätzlich `homelab-frontend`/`app-deployer` (Profil `apps`)

Smoke-Test: `scripts/smoke-test.sh`

Ohne `bash` auf dem Host (Alpine): `./scripts/bootstrap-docker.sh` (nutzt einen
wegwerfbaren `docker:cli`-Container, keine Host-Pakete).

## App-Profil nachziehen

Auf einem laufenden Core-Stack:

```bash
scripts/deploy-apps.sh
scripts/deploy-apps.sh --pull   # Images vorher ziehen (private Registry: docker login)
```

Das Skript prüft, ob der Core läuft und ob `HOMELAB_FRONTEND_IMAGE` /
`HOMELAB_APP_DEPLOYER_IMAGE` gesetzt sind (keine `ghcr.io/macmattes-homelab`-
Platzhalter), startet das Profil `apps` und wartet auf Postgres/Frontend/
Deployer/Gateway. Danach wird `out/OUTER_TRAEFIK.md` inklusive der Routen
`homelab.<DOMAIN>` und `app.<DOMAIN>` neu gerendert.

Der Lauf erzeugt zusätzlich (gitignored):

* `out/OUTER_TRAEFIK.md` — DNS-, TLS- und Routing-Anleitung für den äußeren Proxy
* `out/outer-traefik.toml` — fertige Router/Services für einen Traefik-v2-File-Provider
* `out/CREDENTIALS.md` — lesbare Übersicht der generierten Benutzer/Passwörter/Tokens
  (gitignored, `chmod 600`)

Backend-Ziel und Middlewares kommen aus `env/.env`
(`OUTER_TRAEFIK_BACKEND`, `OUTER_TRAEFIK_BACKEND_PORT`,
`OUTER_TRAEFIK_MIDDLEWARES`, `OUTER_TRAEFIK_CERT_RESOLVER`).

## Stoppen / Neustart
```bash
docker compose -p homelab-stack down          # stoppen (Volumes bleiben)
docker compose -p homelab-stack up -d
```

## Logs / Status
```bash
docker compose -p homelab-stack ps
docker compose -p homelab-stack logs -f traefik authelia gitea vault
```

## Modi wechseln
`TLS_MODE` in `env/.env` ändern → `scripts/bootstrap.sh` erneut (rendert
`dynamic.yml` neu und wählt das Overlay).

## Backup (empfohlen)
Sichern: `./secrets/` (inkl. `vault-unseal.json`), Vault-Snapshot,
`gitea-data` + `gitea-db`, `lldap-data`, `authelia-data`, `seaweedfs-data`,
`traefik-acme`.
```bash
tar czf homelab-stack-backup-$(date +%F).tgz secrets/
docker compose -p homelab-stack exec vault vault operator raft snapshot save /tmp/vault.snap
# … Volumes via docker run --rm -v <vol>:/data -v $PWD:/b busybox tar czf /b/<vol>.tgz -C /data .
```

## Restore
Umgekehrt: Volumes zurückspielen, `./secrets/` zurücklegen, Stack starten,
Vault-Snapshot restore + `vault operator unseal` aus `vault-unseal.json`.

## Troubleshooting
- **Kein Cert / 404 bei ACME (Fall B):** Port 80 erreicht den inneren Traefik?
  Äußerer Proxy terminiert/redirectet nicht davor?
- **Falsche Redirect-URLs / Login-Loop (Fall A):** `TRUSTED_PROXY_IPS` +
  `X-Forwarded-Proto` prüfen.
- **Authelia findet Nutzer nicht:** lldap-Gruppen/Bind-DN + `configuration.yml`.
- **Vault sealed nach Neustart:** unseal-Schritt/Auto-Unseal prüfen.
