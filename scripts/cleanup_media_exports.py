"""Purge expired M02 export objects from the isolated local Storage service."""
import argparse
import json
import uuid
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from local_db import sql
from local_storage import token


STORAGE_ORIGIN = 'http://127.0.0.1:55435'


def _uuid(value):
    parsed = uuid.UUID(value)
    if str(parsed) != value.lower():
        raise ValueError('invalid cleanup artifact identifier')
    return str(parsed)


def delete_expired_object(bucket, object_key):
    if bucket != 'media-exports':
        raise ValueError('unexpected export bucket')
    object_key = _uuid(object_key)
    request = Request(
        f'{STORAGE_ORIGIN}/object/{bucket}/{object_key}',
        headers={'Authorization': 'Bearer ' + token('service_role')},
        method='DELETE',
    )
    try:
        with urlopen(request, timeout=30) as response:
            if response.status not in (200, 204):
                raise RuntimeError('Storage deletion failed')
    except HTTPError as error:
        if error.code == 404:
            return
        if error.code == 400:
            try:
                body = json.loads(error.read().decode('utf-8'))
            except (UnicodeDecodeError, json.JSONDecodeError):
                raise RuntimeError('Storage deletion failed') from None
            if isinstance(body, dict) and (
                body.get('code') == 'NoSuchKey' or body.get('statusCode') == '404'
            ):
                return
        raise RuntimeError('Storage deletion failed') from None


def cleanup(limit=100, database='ourspace', delete_object=delete_expired_object):
    if type(limit) is not int or not 1 <= limit <= 1000:
        raise ValueError('batch size must be 1..1000')
    claim = (
        "SELECT coalesce(json_agg(row_to_json(c)),'[]'::json)::text "
        f'FROM app_internal.claim_expired_media_export_artifacts({limit}) c;'
    )
    records = json.loads(sql(claim, database))
    if not isinstance(records, list):
        raise RuntimeError('Invalid artifact cleanup claim response')
    removed = 0
    failed = 0
    for item in records:
        job_id = _uuid(item.get('job_id', ''))
        part_number = item.get('part_number')
        token_id = _uuid(item.get('cleanup_token', ''))
        if type(part_number) is not int or part_number < 0:
            raise RuntimeError('Invalid artifact cleanup claim response')
        try:
            delete_object(item.get('bucket'), item.get('object_key'))
        except Exception:
            release = (
                'SELECT app_internal.release_expired_media_export_artifact_cleanup('
                f"'{job_id}',{part_number},'{token_id}');"
            )
            try:
                sql(release, database)
            except Exception:
                # The database lease expires automatically if release also fails.
                pass
            failed += 1
            continue

        finish = (
            'SELECT app_internal.finish_expired_media_export_artifact_cleanup('
            f"'{job_id}',{part_number},'{token_id}');"
        )
        if sql(finish, database) == 't':
            removed += 1
        else:
            failed += 1
    return {'claimed': len(records), 'removed': removed, 'failed': failed}


def cleanup_orphan_parts(limit=100, database='ourspace', delete_object=delete_expired_object):
    if type(limit) is not int or not 1 <= limit <= 1000:
        raise ValueError('batch size must be 1..1000')
    claim = (
        "SELECT coalesce(json_agg(row_to_json(c)),'[]'::json)::text "
        f'FROM app_internal.claim_media_export_orphan_cleanup({limit}) c;'
    )
    records = json.loads(sql(claim, database))
    if not isinstance(records, list):
        raise RuntimeError('Invalid orphan cleanup claim response')
    removed = 0
    failed = 0
    for item in records:
        job_id = _uuid(item.get('job_id', ''))
        object_key = _uuid(item.get('object_key', ''))
        token_id = _uuid(item.get('cleanup_token', ''))
        try:
            delete_object('media-exports', object_key)
        except Exception:
            release = (
                'SELECT app_internal.release_media_export_orphan_cleanup('
                f"'{job_id}','{object_key}','{token_id}');"
            )
            try:
                sql(release, database)
            except Exception:
                # The database lease expires automatically if release also fails.
                pass
            failed += 1
            continue

        finish = (
            'SELECT app_internal.finish_media_export_orphan_cleanup('
            f"'{job_id}','{object_key}','{token_id}');"
        )
        if sql(finish, database) == 't':
            removed += 1
        else:
            failed += 1
    return {'claimed': len(records), 'removed': removed, 'failed': failed}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--limit', type=int, default=100)
    parser.add_argument('--database', default='ourspace')
    args = parser.parse_args()
    result = cleanup(args.limit, args.database)
    remaining = args.limit - result['claimed']
    orphan_result = cleanup_orphan_parts(remaining, args.database) if remaining else {'failed': 0, 'removed': 0}
    print('Expired media export artifacts removed: ' + str(result['removed']))
    print('Unreferenced failed export parts removed: ' + str(orphan_result['removed']))
    print('Retryable cleanup failures: ' + str(result['failed'] + orphan_result['failed']))
    if result['failed'] or orphan_result['failed']:
        raise SystemExit(2)
