"""Run authenticated M09 desktop and mobile E2E tests against a fresh disposable database."""
import os
import subprocess
import sys
import uuid

from local_db import ROOT, compose
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


def main():
    args = [
        'node', str(ROOT / 'node_modules/@playwright/test/cli.js'),
        'test', '--config', 'config/playwright/media.config.ts',
        'e2e/couple-interaction/', '--project=desktop', '--project=mobile',
    ]
    if '--list' in sys.argv[1:]:
        return subprocess.run(args + sys.argv[1:], cwd=ROOT, check=False).returncode

    database = 'ourspace_m09_e2e_' + uuid.uuid4().hex[:12]
    compose('exec', '-T', 'db', 'createdb', '-U', 'ourspace_owner', database)
    try:
        migrate(database=database)
        seed(database)
        provision(database)
        env = {**os.environ, 'OURSPACE_E2E_DATABASE': database}
        env.pop('OURSPACE_E2E_DATABASE_URL', None)
        return subprocess.run(args + sys.argv[1:], env=env, cwd=ROOT, check=False).returncode
    finally:
        compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', database)


if __name__ == '__main__':
    raise SystemExit(main())
