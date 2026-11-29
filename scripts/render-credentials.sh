#!/usr/bin/env bash
# Erzeugt eine menschenlesbare Übersicht der generierten Zugangsdaten.
#
#   out/CREDENTIALS.md   (gitignored, chmod 600)
#
# Die maschinenlesbaren Werte bleiben in secrets/generated.env und den
# secrets/*.txt-Dateien. Diese Übersicht ist nur zum Nachschlagen.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f env/.env ]; then
  echo "❌ env/.env fehlt." >&2
  exit 1
fi
if [ ! -f secrets/generated.env ]; then
  echo "❌ secrets/generated.env fehlt — zuerst scripts/bootstrap.sh laufen lassen." >&2
  exit 1
fi

mkdir -p out
chmod 700 out

python3 - <<'PY'
import json
import os

def parse(path):
    d = {}
    try:
        for line in open(path):
            line = line.strip()
            if not line or line.startswith('#') or '=' not in line:
                continue
            k, v = line.split('=', 1)
            d[k] = v
    except FileNotFoundError:
        pass
    return d

def read(path):
    try:
        return open(path).read().strip()
    except FileNotFoundError:
        return ''

def val(d, key):
    v = d.get(key, '')
    return v if v else '—'

env = parse('env/.env')
gen = parse('secrets/generated.env')
unseal = {}
try:
    unseal = json.load(open('secrets/vault-unseal.json'))
except Exception:
    pass

domain = env.get('DOMAIN', 'example.com')
backend = env.get('OUTER_TRAEFIK_BACKEND', 'homelab.internal')
port = env.get('OUTER_TRAEFIK_BACKEND_PORT', '80')

services = [
    ('Gitea', 'gitea'),
    ('Gitea Registry', 'registry'),
    ('Authelia', 'authelia'),
    ('lldap', 'lldap'),
    ('Vault', 'vault'),
    ('SeaweedFS Filer/UI', 'seaweedfs'),
    ('SeaweedFS S3', 's3.seaweedfs'),
    ('Traefik Dashboard', 'traefik'),
]

lines = []
lines.append('# Generierte Zugangsdaten')
lines.append('')
lines.append('> ⚠️ **Vertraulich.** Diese Datei ist gitignored (`out/`), liegt mit')
lines.append('> `chmod 600` auf dem Docker-Host und darf nicht committet oder geteilt')
lines.append('> werden. Sie ist nur eine lesbare Kopie der Werte aus `secrets/`.')
lines.append('')
lines.append(f'**Domain:** `{domain}`  ')
lines.append(f'**Backend (äußerer Traefik):** `http://{backend}:{port}/`')
lines.append('')
lines.append('## URLs')
lines.append('')
lines.append('| Dienst | URL |')
lines.append('| --- | --- |')
for label, host in services:
    lines.append(f'| {label} | https://{host}.{domain}/ |')
lines.append('')
lines.append('## Benutzer / Passwörter')
lines.append('')
lines.append('| Zugang | Benutzer | Passwort |')
lines.append('| --- | --- | --- |')
lines.append(f"| Gitea Admin | `{val(env, 'GITEA_ADMIN_USER')}` | `{val(gen, 'GITEA_ADMIN_PASSWORD')}` |")
lines.append(f"| Gitea Admin E-Mail | `{val(env, 'GITEA_ADMIN_EMAIL')}` | — |")
lines.append(f"| lldap Admin | `admin` | `{val(gen, 'LLDAP_ADMIN_PASSWORD')}` |")
lines.append('')
lines.append('## Datenbanken (intern)')
lines.append('')
lines.append('| Datenbank | Benutzer | Passwort |')
lines.append('| --- | --- | --- |')
lines.append(f"| Gitea Postgres | `gitea` | `{val(gen, 'GITEA_DB_PASSWORD')}` |")
lines.append(f"| Homelab Postgres | `homelab` | `{val(gen, 'HOMELAB_DB_PASSWORD')}` |")
lines.append('')
lines.append('## Tokens / Keys')
lines.append('')
lines.append('| Zweck | Wert / Datei |')
lines.append('| --- | --- |')
lines.append(f"| Gitea API-Token | `{read('secrets/gitea.token') or '—'}` (`secrets/gitea.token`) |")
lines.append(f"| Gitea Runner-Registration | `{val(gen, 'GITEA_RUNNER_TOKEN')}` (`secrets/generated.env`) |")
lines.append(f"| Vault Root-Token | `{unseal.get('root_token', '—')}` (`secrets/vault-unseal.json`) |")
lines.append('| Vault Unseal-Keys | siehe `secrets/vault-unseal.json` (5 Keys, Threshold 3) |')
lines.append(f"| Vault Frontend-Token | `{read('secrets/frontend-token.txt') or '—'}` (`secrets/frontend-token.txt`) |")
lines.append(f"| Vault CI-Token | `{read('secrets/ci-token.txt') or '—'}` (`secrets/ci-token.txt`) |")
lines.append(f"| App-Deployer-Token | `{val(gen, 'HOMELAB_APP_DEPLOYER_TOKEN')}` |")
lines.append(f"| SeaweedFS Access Key | `{val(gen, 'SEAWEEDFS_ACCESS_KEY')}` |")
lines.append(f"| SeaweedFS Secret Key | `{val(gen, 'SEAWEEDFS_SECRET_KEY')}` |")
lines.append(f"| lldap JWT Secret | `{val(gen, 'LLDAP_JWT_SECRET')}` |")
lines.append('')
lines.append('## Dateien')
lines.append('')
lines.append('- `secrets/generated.env` — maschinenlesbare Env-Werte')
lines.append('- `secrets/gitea.token` — Gitea-API-Token')
lines.append('- `secrets/vault-unseal.json` — Vault Root-Token + Unseal-Keys')
lines.append('- `secrets/frontend-token.txt`, `secrets/ci-token.txt` — Vault-Tokens')
lines.append('- `secrets/authelia-*.yml` — gerenderte Authelia-Config (LDAP-Bind)')
lines.append('- `compose/traefik/dynamic.yml` — gerenderte Traefik-Config')
lines.append('')
lines.append('## Hinweise')
lines.append('')
lines.append('- `secrets/` und `out/` sind in `.gitignore`; **nicht** committen.')
lines.append('- Backup: `secrets/` komplett sichern (enthält Vault-Unseal-Keys).')
lines.append('- Nach einem `docker compose down -v` sind die Daten weg; die Secrets')
lines.append('  bleiben, passen dann aber nicht mehr zu einer frischen DB. Dann')
lines.append('  `secrets/` leeren und neu bootstrappen.')
lines.append('')

open('out/CREDENTIALS.md', 'w').write('\n'.join(lines))
os.chmod('out/CREDENTIALS.md', 0o600)
PY

echo "   → out/CREDENTIALS.md (chmod 600, gitignored)"
