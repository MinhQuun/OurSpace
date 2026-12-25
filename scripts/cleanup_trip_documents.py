"""Drain purged M04 document keys on the loopback Storage instance only."""
import argparse
import json
import re
import uuid
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from local_db import sql
from local_storage import token


def absent(error):
    if error.code == 404:
        return True
    if error.code == 400:
        data = json.loads(error.read())
        return data.get('code') == 'NoSuchKey' or str(data.get('statusCode')) == '404'
    return False


def cleanup(database, only=None):
    if not re.fullmatch(r'ourspace(?:_[a-z0-9_]+)?', database):
        raise ValueError('Expected local database')
    condition = f"AND q.object_key='{uuid.UUID(only)}'" if only else ''
    keys = sql(f"""SELECT q.object_key FROM travel_planner.document_cleanup q
        WHERE NOT EXISTS(SELECT FROM travel_planner.documents d WHERE d.object_key=q.object_key)
        {condition} ORDER BY queued_at LIMIT 100""", database)
    failed = 0
    for value in keys.splitlines():
        key = uuid.UUID(value)
        url = f'http://127.0.0.1:55435/object/trip-documents/{key}'
        headers = {'Authorization': 'Bearer ' + token('service_role')}
        try:
            try:
                with urlopen(Request(url, headers=headers, method='DELETE'), timeout=30):
                    pass
            except HTTPError as error:
                if not absent(error):
                    raise
            # Acknowledge only after an authenticated read confirms absence.
            try:
                with urlopen(Request(url, headers=headers), timeout=30):
                    failed += 1
                    continue
            except HTTPError as error:
                if not absent(error):
                    raise
        except (OSError, ValueError):
            failed += 1
            continue
        sql(f"DELETE FROM travel_planner.document_cleanup WHERE object_key='{key}'", database)
    if failed:
        raise RuntimeError('Document cleanup incomplete, pending objects retained for retry')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('database')
    parser.add_argument('--only')
    args = parser.parse_args()
    cleanup(args.database, args.only)
