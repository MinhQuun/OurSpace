"""Install the OurSpace baseline and subsequent migrations in one transaction."""
import hashlib
import json
import re
from pathlib import Path

from local_db import ROOT, sql


DB = ROOT / 'db'
BASELINE = '0000_ourspace_baseline'
MIGRATIONS = DB / 'migrations'


def read_baseline(root=DB):
    """Hash ordered names and SQL with normalized newlines, including on Windows."""
    manifest = json.loads((root / 'manifest.json').read_text(encoding='utf-8'))
    if not isinstance(manifest, list) or not manifest:
        raise ValueError('Empty or invalid SQL manifest')

    files = {}
    digest = hashlib.sha256()
    for name in manifest:
        if not isinstance(name, str) or not re.fullmatch(
            r'(schema|modules)/(?:[a-z0-9_]+/)*[a-z0-9_]+\.sql', name
        ):
            raise ValueError(f'Invalid SQL path: {name}')
        path = root / name
        if name in files or not path.is_file() or path.resolve() != root.resolve() / name:
            raise ValueError(f'Duplicate, missing or redirected SQL file: {name}')
        body = path.read_text(encoding='utf-8')
        if not body.strip():
            raise ValueError(f'Empty SQL file: {name}')
        files[name] = body
        digest.update(f'{name}\0{body}\0'.encode('utf-8'))

    discovered = {
        path.relative_to(root).as_posix()
        for folder in ('schema', 'modules')
        for path in (root / folder).rglob('*.sql')
    }
    if discovered != files.keys():
        raise ValueError(f'Unlisted SQL files: {sorted(discovered - files.keys())}')
    return digest.hexdigest(), files


def incremental_files(directory):
    directory = Path(directory)
    if not directory.exists() and directory == MIGRATIONS:
        return []
    if not directory.is_dir():
        raise ValueError(f'Invalid migration directory: {directory}')
    paths = sorted(directory.rglob('*.sql'))
    for path in paths:
        if path.parent != directory or not re.fullmatch(r'\d{4}_[a-z0-9_]+\.sql', path.name):
            raise ValueError(f'Invalid migration filename: {path}')
    return paths


def migration_sql(directory=MIGRATIONS, *, root=DB):
    checksum, files = read_baseline(root)
    paths = incremental_files(directory)
    # Names have been restricted to literal filenames before interpolation.
    known = ', '.join(f"'{name}'" for name in [BASELINE, *(p.name for p in paths)])
    parts = [f"""BEGIN;
SET LOCAL lock_timeout = '15s';
SELECT pg_advisory_xact_lock(60426901);
CREATE SCHEMA IF NOT EXISTS app_migrations;
REVOKE ALL ON SCHEMA app_migrations FROM PUBLIC;
CREATE TABLE IF NOT EXISTS app_migrations.history (
    name text PRIMARY KEY,
    checksum text NOT NULL,
    applied_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

DO $runner$
BEGIN
    IF NOT EXISTS (SELECT FROM app_migrations.history WHERE name = '{BASELINE}')
       AND (EXISTS (SELECT FROM app_migrations.history)
            OR EXISTS (SELECT FROM pg_namespace WHERE nspname IN (
                'account_platform', 'app_internal', 'photobooks', 'media_library',
                'food_places', 'travel_planner', 'couple_calendar', 'bucket_list',
                'budget_savings', 'special_moments', 'couple_interaction'
            ) OR nspname ~ '^m(0[1-9]|10)$')) THEN
        RAISE EXCEPTION 'Legacy or untracked OurSpace database. Use a fresh database (db/README.md).';
    END IF;
    IF EXISTS (SELECT FROM app_migrations.history WHERE name NOT IN ({known})) THEN
        RAISE EXCEPTION 'Applied migration missing from disk';
    END IF;
END;
$runner$;
"""]
    parts.append(apply_once(BASELINE, checksum, files))
    for path in paths:
        body = path.read_text(encoding='utf-8')
        digest = hashlib.sha256(body.encode('utf-8')).hexdigest()
        parts.append(apply_once(path.name, digest, {path.name: body}))
    parts.append('COMMIT;')
    return '\n'.join(parts)


def apply_once(name, checksum, sources):
    """Execute one history entry atomically, identifying the file on failure."""
    commands = []
    for path, body in sources.items():
        if '$runner$' in body or '$source$' in body:
            raise ValueError(f'Reserved SQL delimiter in {path}')
        commands.append(f"current_file := '{path}';\nEXECUTE $source$\n{body}\n$source$;")
    statements = '\n'.join(commands)
    return f"""DO $runner$
DECLARE
    current_file text;
    recorded text;
BEGIN
    SELECT checksum INTO recorded FROM app_migrations.history WHERE name = '{name}';
    IF FOUND THEN
        IF recorded <> '{checksum}' THEN
            RAISE EXCEPTION 'Applied migration checksum changed: {name}';
        END IF;
        RETURN;
    END IF;
    {statements}
    INSERT INTO app_migrations.history (name, checksum) VALUES ('{name}', '{checksum}');
EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION USING ERRCODE = SQLSTATE,
        MESSAGE = coalesce(current_file, '{name}') || ': ' || SQLERRM;
END;
$runner$;"""


def migrate(directory=MIGRATIONS, database='ourspace'):
    sql(migration_sql(directory), database)


if __name__ == '__main__':
    migrate()
    print('Local baseline and migrations verified.')
