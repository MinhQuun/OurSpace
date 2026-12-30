"""Run isolated, loopback-only Supabase Storage with generated local credentials."""
import argparse
import base64
import hashlib
import hmac
import json
import re
import subprocess
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from local_auth import local_secret
from local_db import ROOT


def compose_storage(*args, **kwargs):
    return subprocess.run(
        ['docker', 'compose', '-f', str(ROOT / 'config/docker/compose.storage.yaml'), *args],
        cwd=ROOT, check=True, **kwargs)


def token(role, subject=None):
    """Short-lived test/server token, never an application user's credential."""
    def encode(value):
        return base64.urlsafe_b64encode(value).rstrip(b'=')

    now = int(time.time())
    payload = {'role': role, 'iat': now, 'exp': now + 900}
    if subject:
        payload['sub'] = subject
    data = b'.'.join(encode(json.dumps(value).encode()) for value in (
        {'alg': 'HS256', 'typ': 'JWT'}, payload))
    signature = hmac.new(local_secret('storage-jwt-secret').encode(), data,
                         hashlib.sha256).digest()
    return (data + b'.' + encode(signature)).decode()


def provision_private_bucket(bucket_id):
    if not isinstance(bucket_id, str) or not re.fullmatch(r'[a-z][a-z0-9-]{0,62}', bucket_id):
        raise ValueError('Invalid local Storage bucket id')
    headers = {
        'Authorization': 'Bearer ' + token('service_role'),
        'Content-Type': 'application/json',
    }
    create_request = Request(
        'http://127.0.0.1:55435/bucket',
        data=json.dumps({'id': bucket_id, 'name': bucket_id, 'public': False}).encode(),
        headers=headers,
        method='POST',
    )
    create_error = None
    try:
        with urlopen(create_request, timeout=15):
            pass
    except HTTPError as error:
        create_error = error

    get_request = Request('http://127.0.0.1:55435/bucket/' + bucket_id, headers=headers)
    try:
        with urlopen(get_request, timeout=15) as response:
            bucket = json.loads(response.read())
    except HTTPError:
        if create_error:
            raise create_error
        raise
    if bucket.get('id') != bucket_id or bucket.get('public') is not False:
        raise RuntimeError('Private Storage bucket is unavailable')


def provision_media_bucket():
    provision_private_bucket('media')
    provision_private_bucket('media-exports')
    provision_private_bucket('trip-documents')


def provision():
    password = local_secret('storage-db-password')
    signing_key = local_secret('storage-jwt-secret')
    # These secrets belong only to the isolated local Storage container.
    (ROOT / '.local/storage.env').write_text(
        'DATABASE_URL=postgres://postgres:' + password + '@storage-db:5432/storage\n'
        + 'AUTH_JWT_SECRET=' + signing_key + '\n', encoding='utf-8')
    compose_storage('up', '-d', '--wait')
    provision_media_bucket()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['start', 'stop', 'status'])
    args = parser.parse_args()
    if args.command == 'start':
        provision()
    elif args.command == 'stop':
        compose_storage('stop')
    else:
        compose_storage('ps')
