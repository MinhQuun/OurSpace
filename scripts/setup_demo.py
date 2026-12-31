"""Bootstrap the two local demo logins on a fresh development machine."""
import base64
import getpass
import hmac
import html
import json
import re
import secrets
import subprocess
import time
from http.client import HTTPConnection

import local_auth
import local_db
import migrate_db
import provision_runtime
from local_db import ROOT

ENV = ROOT / '.env.local'
MARKER = '# OurSpace local demo (scripts/setup_demo.py)'
AUTH = 'http://127.0.0.1:55433'


def configure():
    if (ROOT / '.env').exists() or (ROOT / '.env.development.local').exists():
        raise SystemExit('Existing development environment found. Use a fresh checkout.')
    if ENV.exists():
        config = ENV.read_text(encoding='utf-8')
        key = re.search(r'^OURSPACE_LOCAL_DEMO_KEY=([0-9a-f]{64})$', config, re.M)
        if not config.startswith(MARKER + '\n') or not key:
            raise SystemExit('Existing .env.local left unchanged. Use a fresh checkout.')
        return key[1]

    volumes = subprocess.check_output(
        ['docker', 'volume', 'ls', '-q', '--filter', 'label=com.docker.compose.project=ourspace-local'],
        text=True)
    if volumes.strip() or (ROOT / '.local/db-password').exists():
        raise SystemExit('Existing OurSpace database found. Keep its original configuration.')

    key = secrets.token_hex(32)
    password = local_auth.local_secret('runtime-db-password')
    with ENV.open('x', encoding='utf-8') as file:
        file.write(f"""{MARKER}
APP_ORIGIN=http://127.0.0.1:3100
SUPABASE_AUTH_URL={AUTH}
DATABASE_URL=postgresql://ourspace_runtime:{password}@127.0.0.1:55432/ourspace
RECOVERY_COOKIE_KEY={secrets.token_urlsafe(32)}
OURSPACE_LOCAL_DEMO_KEY={key}
""")
    return key


def demo_password(key, email, password):
    # Match loginCredentials() in local-demo.server.ts, including JSON encoding.
    message = json.dumps([email, password], ensure_ascii=False, separators=(',', ':'))
    digest = hmac.digest(key.encode(), message.encode(), 'sha256')
    return base64.urlsafe_b64encode(digest).decode().rstrip('=')


def request(port, path, data=None, *, verify=False):
    # Never follow verification redirects or log tokens.
    connection = HTTPConnection('127.0.0.1', port, timeout=15)
    try:
        body = None if data is None else json.dumps(data)
        connection.request('GET' if body is None else 'POST', path, body,
                           {'Content-Type': 'application/json'})
        response = connection.getresponse()
        if verify:
            if response.status != 303 or 'error=' in response.getheader('Location', ''):
                raise SystemExit('Confirmation failed. Check Mailpit at http://127.0.0.1:55434')
            return
        if response.status != 200:
            raise SystemExit(f'Local service on port {port} returned HTTP {response.status}.')
        return json.load(response)
    finally:
        connection.close()


def confirm(email):
    for _ in range(20):
        for mail in request(55434, '/api/v1/messages')['messages']:
            if not any(to['Address'] == email for to in mail['To']):
                continue
            detail = request(55434, '/api/v1/message/' + mail['ID'])
            link = re.search(re.escape(AUTH) + r'(/verify\?[^"<>\s]+)', detail['HTML'])
            if link:
                request(55433, html.unescape(link[1]), verify=True)
                return
        time.sleep(0.5)
    raise SystemExit('Open http://127.0.0.1:55434 to confirm the email, then rerun setup.')


def main():
    key = configure()
    local_db.start()
    migrate_db.migrate()
    provision_runtime.provision()
    local_auth.provision()
    for name in ('admin', 'test'):
        email = name + '@ourspace.test'
        # Only the two fixed fixture addresses are queried. Never reset existing users.
        def confirmed():
            return local_db.sql(
                f"SELECT 1 FROM auth.users WHERE email='{email}' AND email_confirmed_at IS NOT NULL",
                'ourspace_auth') == '1'

        if confirmed():
            print(f'HUIT.{name} already confirmed. Password unchanged.')
            continue
        password = getpass.getpass(f'New local password for HUIT.{name} (8+ characters): ')
        if not 8 <= len(password.encode('utf-16-le')) // 2 <= 1024:
            raise SystemExit('Password must have 8 to 1024 characters. Rerun setup.')
        request(55433, '/signup', {
            'email': email, 'password': demo_password(key, email, password),
            'data': {'display_name': name.title()},
        })
        confirm(email)
        if not confirmed():
            raise SystemExit(f'Could not confirm HUIT.{name}. Check Mailpit and rerun setup.')
        print(f'HUIT.{name} confirmed.')
    print('Run npm run dev and open http://127.0.0.1:3100/account')


if __name__ == '__main__':
    main()
