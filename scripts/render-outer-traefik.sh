#!/usr/bin/env bash
# Rendert eine fertige Outer-Traefik-Konfiguration + Kurzanleitung aus env/.env.
#
# Ergebnis (gitignored):
#   out/outer-traefik.toml   — Copy&Paste für den äußeren Traefik (v2, File-Provider)
#   out/OUTER_TRAEFIK.md     — DNS-, TLS- und Routing-Anleitung
#
# Aufruf: scripts/render-outer-traefik.sh [--with-apps]
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f env/.env ]; then
  echo "❌ env/.env fehlt — bitte 'cp env/.env.example env/.env' und DOMAIN setzen." >&2
  exit 1
fi
set -a; . env/.env; set +a

INCLUDE_APPS=0
for arg in "$@"; do
  case "$arg" in
    --with-apps) INCLUDE_APPS=1 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "❌ Unbekannte Option: $arg" >&2; exit 1 ;;
  esac
done

if [ -z "${DOMAIN:-}" ]; then
  echo "❌ DOMAIN fehlt in env/.env" >&2
  exit 1
fi

BACKEND="${OUTER_TRAEFIK_BACKEND:-homelab.internal}"
PORT="${OUTER_TRAEFIK_BACKEND_PORT:-80}"
CERT="${OUTER_TRAEFIK_CERT_RESOLVER:-letsencrypt}"
MWS="${OUTER_TRAEFIK_MIDDLEWARES:-}"

mkdir -p out

python3 - "$DOMAIN" "$BACKEND" "$PORT" "$CERT" "$MWS" "$INCLUDE_APPS" <<'PY'
import sys, os

domain, backend, port, cert, mws, include_apps = sys.argv[1:7]
middlewares = [m.strip() for m in mws.split(',') if m.strip()]
hosts = [
    ("traefik", f"traefik.{domain}"),
    ("authelia", f"authelia.{domain}"),
    ("lldap", f"lldap.{domain}"),
    ("vault", f"vault.{domain}"),
    ("gitea", f"gitea.{domain}"),
    ("registry", f"registry.{domain}"),
    ("seaweedfs", f"seaweedfs.{domain}"),
    ("s3", f"s3.seaweedfs.{domain}"),
]
if include_apps == "1":
    hosts += [("homelab", f"homelab.{domain}"), ("app", f"app.{domain}")]

def slug(name):
    return name.replace('.', '-').replace('_', '-')

lines = []
lines.append("# Outer-Traefik (v2, File-Provider) — generiert aus env/.env")
lines.append("# Ziel-Backend: http://%s:%s/" % (backend, port))
lines.append("# Hinweis: Der Stack bringt Authelia selbst mit; hier KEIN Authelia-Middleware")
lines.append("#          setzen, sonst gibt es einen doppelten Login.")
lines.append("")
lines.append("[http]")
lines.append("")
lines.append("  [http.routers]")
for name, host in hosts:
    r = "homelab-stack-" + slug(name)
    lines.append("")
    lines.append("    [http.routers.%s]" % r)
    lines.append('      entryPoints = ["websecure"]')
    if middlewares:
        lines.append("      middlewares = [%s]" % ", ".join('"%s"' % m for m in middlewares))
    lines.append('      rule = "Host(`%s`)"' % host)
    lines.append('      service = "homelab-stack"')
    lines.append("      [http.routers.%s.tls]" % r)
    lines.append('        certResolver = "%s"' % cert)
lines.append("")
lines.append("  [http.services]")
lines.append("")
lines.append("    [http.services.homelab-stack]")
lines.append("      [http.services.homelab-stack.loadBalancer]")
lines.append("        passHostHeader = true")
lines.append("        [[http.services.homelab-stack.loadBalancer.servers]]")
lines.append('          url = "http://%s:%s/"' % (backend, port))
lines.append("")
open("out/outer-traefik.toml", "w").write("\n".join(lines))

md = []
md.append("# Outer-Traefik / DNS — generiert aus env/.env")
md.append("")
md.append("**Domain:** `%s`" % domain)
md.append("")
md.append("**Backend:** `http://%s:%s/`" % (backend, port))
md.append("")
md.append("## 1. DNS")
md.append("")
md.append("| Name | Typ | Ziel |")
md.append("| --- | --- | --- |")
md.append("| `*.%s` | A/CNAME | öffentliche IP bzw. Outer-Traefik |" % domain)
md.append("| `s3.seaweedfs.%s` | A/CNAME | öffentliche IP bzw. Outer-Traefik |" % domain)
md.append("")
md.append("`*.%s` deckt alle einstufigen Namen ab (`gitea`, `vault`, ...)." % domain)
md.append("`s3.seaweedfs.%s` ist zweistufig und braucht einen **eigenen** Eintrag." % domain)
if include_apps == "1":
    md.append("")
    md.append("Zusätzlich sind `homelab.%s` und `app.%s` enthalten (App-Profil)." % (domain, domain))
md.append("")
md.append("## 2. Outer Traefik")
md.append("")
md.append("Die Datei `out/outer-traefik.toml` in das Dynamic-Config-Verzeichnis des")
md.append("äußeren Traefik kopieren (File-Provider, `watch` aktiv). Enthaltene Routen:")
md.append("")
for name, host in hosts:
    md.append("- `%s` → `http://%s:%s/`" % (host, backend, port))
md.append("")
md.append("Wichtig:")
md.append("- `passHostHeader = true` ist gesetzt; der innere Traefik matcht dieselben Hosts.")
md.append("- **Kein** Authelia-Middleware im äußeren Traefik für diese Routen — der Stack")
md.append("  hat sein eigenes Authelia (`authelia.%s`)." % domain)
if middlewares:
    md.append("- Als Middleware ist `%s` eingetragen; bei Bedarf in `env/.env` über" % ", ".join(middlewares))
    md.append("  `OUTER_TRAEFIK_MIDDLEWARES` anpassen (komma-getrennt).")
else:
    md.append("- Es ist keine zusätzliche Middleware eingetragen.")
md.append("")
md.append("## 3. TLS")
md.append("")
md.append("Jede Route nutzt `certResolver = \"%s\"`. Bei HTTP-01 muss Port 80," % cert)
md.append("bei TLS-ALPN Port 443 öffentlich erreichbar sein. Für `s3.seaweedfs.%s`" % domain)
md.append("wird ein eigenes Zertifikat benötigt (Wildcard `*.%s` deckt es nicht ab)." % domain)
md.append("")
md.append("## 4. Prüfen")
md.append("")
md.append("```bash")
md.append("curl -I https://gitea.%s/" % domain)
md.append("curl -I https://authelia.%s/" % domain)
md.append("curl -I https://s3.seaweedfs.%s/" % domain)
md.append("```")
md.append("")
md.append("Ein `502` bedeutet: Route steht, aber das Backend `%s:%s` ist nicht" % (backend, port))
md.append("erreichbar. Dann Routing/Firewall zwischen Outer-Traefik und Docker-Host prüfen.")
md.append("")
open("out/OUTER_TRAEFIK.md", "w").write("\n".join(md))

print("   → out/outer-traefik.toml")
print("   → out/OUTER_TRAEFIK.md")
PY
