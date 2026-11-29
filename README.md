# homelab-stack

Ein-Kommando-Bootstrap eines kompletten Homelab-Stacks auf einem x86-64
Docker-Host — alles unter **Subdomains deiner Domain**:

**Traefik (Let's Encrypt)** · **Authelia + lldap** · **Vault** · **Gitea**
(+ Registry + Actions-Runner) · **SeaweedFS (S3)**

> Status: **deploybar**. `scripts/bootstrap.sh` richtet Secrets, Traefik,
> Authelia, lldap, Vault, Gitea (+Runner) und SeaweedFS in einem Lauf ein.
> Aufbau/Reihenfolge: [`docs/PLAN.md`](docs/PLAN.md), Betrieb:
> [`docs/RUNBOOK.md`](docs/RUNBOOK.md) · Übergabe/Arbeitsplan:
> [`docs/HANDOFF.md`](docs/HANDOFF.md).

> **Images:** `homelab-frontend` und `homelab-app-base` kommen aus
> `ghcr.io/macmattes-homelab/…`. Solange die Pakete privat sind, vor dem
> Deploy einmal `docker login ghcr.io -u <user>` (Token mit `read:packages`)
> ausfuehren bzw. den Token als Registry-Credential im Stack hinterlegen.

## Services & Subdomains

| Dienst | Subdomain | Ingress |
| --- | --- | --- |
| Traefik | `traefik.${DOMAIN}` | 443 (Authelia) |
| Authelia | `authelia.${DOMAIN}` | 443 |
| lldap | `lldap.${DOMAIN}` | 443 (Authelia) |
| Vault | `vault.${DOMAIN}` | 443 (Authelia) |
| Gitea | `gitea.${DOMAIN}` | 443 (Authelia + Gitea) |
| Gitea-Registry | `registry.${DOMAIN}` | 443 (Gitea-Token) |
| Gitea-SSH | — | TCP 2222 |
| SeaweedFS Filer/UI | `seaweedfs.${DOMAIN}` | 443 (Authelia) |
| SeaweedFS S3 | `s3.seaweedfs.${DOMAIN}` | 443 (S3-Key) |
| *(optional)* homelab-frontend | `homelab.${DOMAIN}` | 443 (Authelia) |

Interne Dienste (postgres, gitea-runner, seaweedfs-master/volume) haben
**keinen** Ingress.

## Quickstart

```bash
git clone ssh://git@git.example.com/HomeLab/homelab-stack.git
cd homelab-stack
cp env/.env.example env/.env      # DOMAIN, ACME_EMAIL, TLS_MODE eintragen
scripts/bootstrap.sh              # Secrets + Stack + Init/Seed + Runner in einem Lauf
```

Das App-Profil (`homelab-frontend`, `app-deployer`) ist optional und braucht
erreichbare Images:

```bash
scripts/bootstrap.sh --with-apps
```

Oder auf einem bereits laufenden Core nachziehen:

```bash
scripts/deploy-apps.sh          # startet homelab-frontend, app-deployer, app-gateway
scripts/deploy-apps.sh --pull   # vorher die Images explizit ziehen
```

Das Skript prüft Core und Images, startet das Compose-Profil `apps`, wartet auf
die Container und erweitert `out/OUTER_TRAEFIK.md` um `homelab.<DOMAIN>` und
`app.<DOMAIN>`.

Status prüfen: `scripts/smoke-test.sh`.

Der Bootstrap erzeugt außerdem `out/OUTER_TRAEFIK.md` und
`out/outer-traefik.toml` (gitignored) — eine fertige Outer-Traefik-Konfiguration
plus DNS-/TLS-Anleitung für die gewählte `DOMAIN`.

Die generierten Zugangsdaten (Gitea-Admin, lldap, Vault, DBs, S3, Tokens)
stehen zusätzlich lesbar in `out/CREDENTIALS.md` (gitignored, `chmod 600`).

Auf Hosts ohne `bash` (z. B. Alpine) führt der Wrapper denselben Bootstrap in
einem wegwerfbaren `docker:cli`-Container aus — ohne Pakete auf dem Host:

```bash
./scripts/bootstrap-docker.sh
```

Getestet auf Alpine 3.23 / Docker 29.5 mit `TLS_MODE=behind-proxy` und der
Test-Domain `homelab.test` (drei Läufe, idempotent).

## Vorbedingungen

- Docker + Compose-Plugin, x86-64, Ports **80/443** (und **2222** TCP) frei.
- Wildcard-DNS `*.${DOMAIN}` → Host-IP.
- Für Wildcard-TLS: DNS-Provider-API-Token (DNS-01).

Details, Blocker und offene Entscheidungen: siehe `docs/`.
