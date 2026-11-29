# Plan / Architektur

## Zielbild
Ein `docker compose`-Stack auf einer x86-64 Docker-Instanz: Traefik (Edge),
Authelia + lldap (Identität), Vault (Secrets), Gitea (+Registry +Actions),
SeaweedFS (S3). Alle HTTP-Dienste unter Subdomains einer `DOMAIN`.

## Subdomain-Schema
`traefik.`, `authelia.`, `lldap.`, `vault.`, `gitea.`, `registry.`,
`seaweedfs.`, `s3.seaweedfs.<DOMAIN>`; Git-SSH über TCP 2222.
Interne Dienste (postgres, gitea-runner, seaweedfs-master/volume,
authelia-storage) **ohne** Ingress.

## Bootstrap-Reihenfolge
0. `secrets-init` (idempotent, `./secrets/`)
1. `traefik` (Dynamic-Config je TLS-Modus)
2. `lldap` (+ Admin/Gruppen)
3. `vault` (init/unseal, KV, Policies, Seeds)
4. `authelia` (LDAP=lldap, OIDC-Provider)
5. `postgres` → `gitea` (+ Registry) → Seed (Orgs/Token/Actions-Secrets) → `gitea-runner`
6. `seaweedfs` (master/volume/filer/s3) + Buckets/Access-Keys
7. optional: `mirror-import` (Repos aus Quell-Registry)

## Blocker / Risiken (Grill)
1. **DNS-Auflösung** der Subdomains + (bei acme-http) Port-80-Pfad zum Solver.
2. **Vault-Unseal** — Auto-Unseal nur via Keys-auf-Disk/M-KMS (Sicherheits-Tradeoff).
3. **Registry-Henne-Ei** — Base-/App-Images kommen aus privater Quell-Registry → vorab spiegeln/bauen.
4. **Nur HTTP-Dienste** bekommen Subdomains (DB/Volume/Master intern lassen).
5. **Gitea-Actions-Secrets** nicht trivial per API → CLI/UI-Bootstrap nötig.
6. **Authelia Notifier/Storage** (SMTP vs. Datei; robuster Storage).
7. **lldap-Gruppen → Authelia-Gruppen → Admin** konsistent seeden.
8. **`docker.sock`/privileged** für Runner (und ggf. App-Deployer).
9. **Secrets-Persistenz/Backup** (Vault-Keys, generierte Secrets).
10. **Umfang**: SeaweedFS ersetzt MinIO? Seafile/InfluxDB/Postgres zusätzlich?
11. **Doppel-Proxy**: Forwarded-Header/`trustedips` korrekt.
12. **Ressourcen/Ports/Zeit**, ACME-Rate-Limits.

## Offene Entscheidungen
Siehe [`DECISIONS.md`](DECISIONS.md).
