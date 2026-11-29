# Entscheidungen (DECISIONS)

| # | Thema | Entscheidung |
|---|-------|--------------|
| 1 | DNS/ACME | **HTTP-01**, Betrieb **hinter vorhandenem Traefik** (`TLS_MODE=behind-proxy`, Fall A). Der Stack veröffentlicht dafür Port 80 (und optional 2222 für Gitea-SSH); der äußere Traefik routet die Subdomains dorthin. Fall B `acme-http` dokumentiert (`docs/TLS.md`), `acme-dns` optional. |
| 2 | Vault-Unseal | **Shamir-Keys auf Disk** (`./secrets/vault-unseal.json`) → Auto-Unseal. ⚠️ ** Sicherheitshinweis: in Produktion ersetzen (KMS/Transit-Auto-Unseal).** |
| 3 | Umfang | **Infra + homelab-frontend + App-Deployer** (Deployer mit `docker.sock`). |
| 4 | Storage | Default: **SeaweedFS (S3) + Postgres**. MinIO/Seafile/InfluxDB nur **auskommentiert** vorbereitet (Optionen). |
| 5 | Authelia-Notifier | **SMTP**. |
| 6 | Mirror | **Vorerst weggelassen** (`init/mirror-import.sh` bleibt als optionaler Stub). |
| 7 | Vault-Auth | **Token/AppRole**. |
| 8 | Umgebung | **Single-Node**, Port 80 extern verfügbar. |
| 9 | Preview-Apps | **Nein** (kein Wildcard-Cert nötig). |
| 10 | Gitea-DB | **Postgres-Container**. |

## Konsequenzen
- **#2:** `init/vault-init.sh` erzeugt Shamir-Keys, unsealt automatisch und **warnt** deutlich. Keys liegen neben den Secrets → Backup + Rechte wichtig.
- **#3:** `homelab-frontend` (eigene Postgres-App-DB) + `homelab-app-deployer` + App-Gateway; Deployer/Gateway benötigen `docker.sock` (privilegiert).
- **#4:** Netzwerk + Volumes für SeaweedFS + 2 Postgres (Gitea-DB, Frontend-DB). Optionale Backends als auskommentierte Services.
- **#5:** `authelia/configuration.yml` nutzt SMTP; Creds aus `env/.env`/`./secrets`.
- **#9:** Apps laufen nur über ihre feste Subdomain (`app.<DOMAIN>` / `<app>.<DOMAIN>`), keine Branch-Previews.
