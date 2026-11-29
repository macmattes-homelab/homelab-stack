# TLS-Modi

Der Stack unterstützt drei TLS-Modi über `TLS_MODE` in `env/.env`:

| `TLS_MODE` | ACME | Ports exponiert | Einsatz |
|---|---|---|---|
| `behind-proxy` (**Fall A / Standard hier**) | nein (äußerer Proxy) | 80, 2222 | Stack hinter vorhandenem Traefik |
| `acme-http` (Fall B) | HTTP-01 (interner Traefik) | 80, 443, 2222 | eigener Traefik löst Let's Encrypt |
| `acme-dns` | DNS-01 (nur Provider mit API) | 80, 443, 2222 | Wildcard möglich |

`bootstrap.sh` rendert `compose/traefik/dynamic.yml` passend zum Modus
(Entrypoint `web` bzw. `websecure` + Certresolver) und wählt das passende
Compose-Overlay (`compose/tls/<modus>.yml`).

## Fall A — `behind-proxy` (dein Setup)
- **Kein** ACME. Der innere Traefik veröffentlicht `:80` (Ziel für die
  Forward-Rules) und `:2222` (Gitea-SSH, optional).
- Der **äußere** Traefik: terminiert TLS, macht ACME (HTTP-01), und routet die
  Subdomains auf den inneren Traefik:
  `traefik, authelia, lldap, vault, gitea, registry, seaweedfs` → `http://<innerer-traefik>:80`.
  `s3.seaweedfs` je nach Cert-Strategie (separate Subdomain/Route).
- **Pflicht:** `TRUSTED_PROXY_IPS` = IP(s) des äußeren Traefik, damit
  `X-Forwarded-Proto/Host` vertraut wird (sonst falsche Redirect-URLs in
  Authelia/Gitea).
- Redirect 80→443 macht der **äußere** Proxy.

## Fall B — `acme-http`
- Innerer Traefik exponiert 80/443/2222 und löst ACME via HTTP-01.
- Voraussetzung: Let's Encrypt erreicht `http://<subdomain>/.well-known/acme-challenge/...`
  am **inneren** Traefik. Hinter einem äußeren Proxy bedeutet das
  **TCP-Durchleitung** (L4) von Port 80/443 an den inneren Traefik — der äußere
  darf für diese Hosts **nicht** terminieren/redirecten.
- Kein Wildcard-Cert; Traefik bündelt SANs bei Bedarf via `tls.domains`.

## Fall `acme-dns` (optional)
- DNS-01 über Provider-API (`CF_DNS_API_TOKEN` o. Ä.); Wildcard `*.DOMAIN` möglich.
- Nur für Provider mit API-Zugang.

## Gemeinsame Hinweise
- Der Stack braucht **externe DNS-Auflösung** und (in `acme-*`) Port 80.
- `s3.seaweedfs.<DOMAIN>` und `registry.<DOMAIN>` ebenfalls als Route/Cert bedenken.
- Bei Doppel-Proxy: `trustForwardHeader` + `trustedips` konsistent halten.
