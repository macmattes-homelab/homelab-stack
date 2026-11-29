# Handoff / Arbeitsplan

## Status 2026-10-17
M1 auf einer frischen Alpine-3.23-Test-VM (Docker 29.5) erfolgreich:
`scripts/bootstrap.sh` richtet den Stack in einem Lauf ein; drei Läufe
hintereinander sind idempotent. Verifiziert: Container healthy, Vault unsealed,
lldap/Authelia-Login (HTTP 200), Gitea + Runner registriert, SeaweedFS-Buckets
und S3-Credentials, Traefik-Routing per Host-Header. Test-Domain war
`homelab.test`; echte DNS-/Outer-Proxy-Schritte stehen noch aus.

Ziel: `homelab-stack` von „Skelett + Init-Skripte" zu einem auf einer x86-Docker-Box
**real hochfahrbaren** Stack bringen und verifizieren.

## 0. Kontext & Regeln
- Repo: `ssh://git@git.example.com/HomeLab/homelab-stack.git`
- Workflow: **Branch → CI grün → PR → Squash-Merge**; nie direkt auf `main`.
- Entscheidungen sind fixiert in [`DECISIONS.md`](DECISIONS.md) (1–10) — nicht neu
  diskutieren, außer ein Blocker zwingt dazu.
- TLS: Default **`behind-proxy`** (Fall A). `acme-http`/`acme-dns` dokumentiert
  in [`TLS.md`](TLS.md) — mitpflegen.
- Keine Logik anderer Repos brechen.

## 1. Fertig (nicht neu bauen)
- Compose-Gerüst + TLS-Overlays + gerenderte Traefik-Dynamic-Config (`scripts/bootstrap.sh`).
- `init/secrets-init.sh`, `lldap-init`, `gitea-seed` (inkl. Actions-Secrets),
  `vault-init` (Shamir+Auto-Unseal, KV, Policy, AppRole, CI-Token), `vault-seed`,
  `seaweedfs-init`.
- App-Gateway (`compose/app-gateway/traefik.yml`) + `app.<DOMAIN>`-Route.
- Docs: `PLAN.md`, `DECISIONS.md`, `TLS.md`, `RUNBOOK.md`; CI (shellcheck + `docker compose config`).

## 2. Meilensteine

### M1 — Erster E2E-Smoke-Test (Prio 1)
1. Test-Box: Docker+Compose, Ports 80/443 (bzw. hinter Proxy), Wildcard-DNS `*.DOMAIN`.
2. `cp env/.env.example env/.env`; setzen: `DOMAIN`, `ACME_EMAIL`, `TLS_MODE=behind-proxy`,
   `TRUSTED_PROXY_IPS` (IP des äußeren Traefik).
3. `scripts/bootstrap.sh`, dann Init in Reihenfolge (siehe `RUNBOOK.md`):
   `lldap-init` → `vault-init` → `gitea-seed` → `vault-seed` → `seaweedfs-init`;
   danach `gitea-runner` neu erzeugen.
4. **Akzeptanz:** alle Container healthy; `gitea.<DOMAIN>` Login; Vault unsealed;
   `s3.seaweedfs.<DOMAIN>` erreichbar; `homelab.<DOMAIN>` lädt; Deployer-API antwortet;
   App-Gateway routet eine Test-App unter `app.<DOMAIN>`.

### M2 — Bekannte Baustellen (Prio 1)
1. **Authelia-LDAP-Passwort**: `authelia/configuration.yml` hat `password: "changeme"`.
   → aus `LLDAP_ADMIN_PASSWORD` (Env/Datei). **Blocker für Login.**
2. **Authelia-Env-Templating**: `{{ env "…" }}` muss von der Authelia-Version unterstützt
   werden; sonst `AUTHELIA_*`-Env-Overrides bzw. gerenderte Config.
3. **App-Deployer-Entrypoint**: `command: ["python","-m","homelab_app.deployer","serve",
   "--host","0.0.0.0","--port","8091"]` (Base-Image-Default prüfen).
4. **Frontend-App-DB**: `HOMELAB_DATABASE_URL` (Postgres) verifizieren; Schema/Migrationen.
5. **Runner-Ordering**: `GITEA_RUNNER_TOKEN` entsteht in `gitea-seed` → Runner danach
   neu erzeugen (Hinweis im Bootstrap) — automatisieren/testen.
6. **CI → Vault-Netz**: `CI_VAULT_ENDPOINT` (Default `http://vault:8200`) aus Job-Containern
   erreichbar? Ggf. Host-IP/`host.docker.internal` + Doku.
7. **Forwarded-Header (Fall A)**: `TRUSTED_PROXY_IPS` + `X-Forwarded-Proto` testen.
8. **SeaweedFS S3**: `s3.configure`/Buckets real prüfen; S3-Endpoint in Apps.

### M3 — Härtung & Betrieb (Prio 2)
1. `scripts/backup.sh`/`restore.sh` (Vault-Keys/Snapshot, Volumes, `./secrets`); RUNBOOK.
2. Healthchecks/`depends_on`; Init-Skripte **zweimal** laufen lassen (Idempotenz).
3. Traefik: HSTS/Redirect, ACME-Rate-Limits/SAN (acme), Logs.
4. Secrets: Rechte/Backup; `vault-unseal.json`-Warnung prominent.

### M4 — Optional (nur auf Zuruf)
- `mirror-import.sh` (Entscheidung #6: derzeit aus).
- Preview-Apps (Entscheidung #9: nein) — nicht bauen.
- MinIO/Seafile/InfluxDB aktivieren (auskommentiert vorhanden).

## 3. Bekannte Fallstricke
- **Private Images** (`homelab-frontend`, `homelab-app-base` aus
  `ghcr.io/macmattes-homelab`) müssen auf der Box erreichbar/gemirrort sein.
- **Nur eine ACME-Instanz** (Fall A/B nicht mischen).
- `secrets/generated.env` bei manuellen Compose-Aufrufen via `--env-file` mitgeben.
- Container-Namen = Projekt `homelab-stack` → `homelab-stack-app-gateway-1`
  (passt zu `HOMELAB_APP_GATEWAY_NAME`).
- Actions-Secrets nur für **existierende** Repos → nach Repo-Anlage `gitea-seed` erneut.
- `docker compose down -v` löscht Daten — RUNBOOK beachten.

## 4. Definition of Done
- Frische Box: `bootstrap.sh` + Init-Reihenfolge laufen **zweimal idempotent** durch.
- Alle Subdomains erreichbar, Auth greift; Vault unsealed, Runner online, S3 nutzbar,
  Frontend + Deployer + App-Gateway funktionsfähig.
- Backup/Restore dokumentiert und einmal getestet.
- `docs/RUNBOOK.md` aktuell; CI grün; keine offenen TODOs in `init/`.

## 5. Erste Schritte für openclaw
1. Repo klonen; `docs/DECISIONS.md` + `docs/TLS.md` lesen.
2. M1 auf einer Test-Box durchführen, Ergebnisse protokollieren.
3. M2-Fixes als kleine PRs (je Fix ein PR, CI grün).
4. Bei Blockern, die andere Repos betreffen: Rücksprache.
