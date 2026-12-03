import io
import json
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

import cleanup_media_exports as cleanup


def http_error(code, body=b'{}'):
    return HTTPError('http://127.0.0.1/object/media-exports/test', code, 'error', {}, io.BytesIO(body))


class MediaExportCleanupTests(unittest.TestCase):
    def test_storage_delete_accepts_success_and_missing_object_for_retry(self):
        with patch.object(cleanup, 'token', return_value='local-only-token'), \
             patch.object(cleanup, 'urlopen', side_effect=[
                 type('Response', (), {'status': 204, '__enter__': lambda self: self,
                                       '__exit__': lambda self, *_: None})(),
                 http_error(404),
                 http_error(400, b'{"code":"NoSuchKey"}'),
             ]) as send:
            cleanup.delete_expired_object('media-exports', '00000000-0000-4000-8000-000000000001')
            cleanup.delete_expired_object('media-exports', '00000000-0000-4000-8000-000000000002')
            cleanup.delete_expired_object('media-exports', '00000000-0000-4000-8000-000000000003')
        self.assertEqual(send.call_count, 3)

    def test_storage_delete_rejects_other_bucket_and_authorization_errors(self):
        with self.assertRaises(ValueError):
            cleanup.delete_expired_object('media', '00000000-0000-4000-8000-000000000001')
        with patch.object(cleanup, 'token', return_value='local-only-token'), \
             patch.object(cleanup, 'urlopen', side_effect=http_error(403)):
            with self.assertRaisesRegex(RuntimeError, 'Storage deletion failed'):
                cleanup.delete_expired_object('media-exports', '00000000-0000-4000-8000-000000000001')

    def test_cleanup_acks_success_and_releases_failed_deletion_for_retry(self):
        records = [
            {'job_id': '00000000-0000-4000-8000-000000000011', 'part_number': 0,
             'bucket': 'media-exports', 'object_key': '00000000-0000-4000-8000-000000000021',
             'cleanup_token': '00000000-0000-4000-8000-000000000031'},
            {'job_id': '00000000-0000-4000-8000-000000000012', 'part_number': 1,
             'bucket': 'media-exports', 'object_key': '00000000-0000-4000-8000-000000000022',
             'cleanup_token': '00000000-0000-4000-8000-000000000032'},
        ]
        statements = []

        def run_sql(statement, database):
            statements.append((statement, database))
            if 'claim_expired_media_export_artifacts' in statement:
                return json.dumps(records)
            if 'finish_expired_media_export_artifact_cleanup' in statement:
                return 't'
            return 't'

        def delete(bucket, key):
            if key.endswith('0022'):
                raise RuntimeError('synthetic Storage outage')

        with patch.object(cleanup, 'sql', side_effect=run_sql):
            result = cleanup.cleanup(2, 'ourspace_test', delete)
        self.assertEqual(result, {'claimed': 2, 'removed': 1, 'failed': 1})
        self.assertEqual(len(statements), 3)
        self.assertIn('finish_expired_media_export_artifact_cleanup', statements[1][0])
        self.assertIn('release_expired_media_export_artifact_cleanup', statements[2][0])
        self.assertTrue(all(database == 'ourspace_test' for _, database in statements))

    def test_orphan_part_cleanup_acks_success_and_releases_failed_deletion_for_retry(self):
        records = [
            {'job_id': '00000000-0000-4000-8000-000000000041',
             'object_key': '00000000-0000-4000-8000-000000000051',
             'cleanup_token': '00000000-0000-4000-8000-000000000061'},
            {'job_id': '00000000-0000-4000-8000-000000000042',
             'object_key': '00000000-0000-4000-8000-000000000052',
             'cleanup_token': '00000000-0000-4000-8000-000000000062'},
        ]
        statements = []

        def run_sql(statement, database):
            statements.append((statement, database))
            if 'claim_media_export_orphan_cleanup' in statement:
                return json.dumps(records)
            if 'finish_media_export_orphan_cleanup' in statement:
                return 't'
            return 't'

        def delete(bucket, key):
            self.assertEqual(bucket, 'media-exports')
            if key.endswith('0052'):
                raise RuntimeError('synthetic Storage outage')

        with patch.object(cleanup, 'sql', side_effect=run_sql):
            result = cleanup.cleanup_orphan_parts(2, 'ourspace_test', delete)
        self.assertEqual(result, {'claimed': 2, 'removed': 1, 'failed': 1})
        self.assertEqual(len(statements), 3)
        self.assertIn('finish_media_export_orphan_cleanup', statements[1][0])
        self.assertIn('release_media_export_orphan_cleanup', statements[2][0])
        self.assertTrue(all(database == 'ourspace_test' for _, database in statements))

    def test_cleanup_rejects_unbounded_or_empty_batches(self):
        for limit in (0, 1001, True, 1.5):
            with self.subTest(limit=limit), self.assertRaises(ValueError):
                cleanup.cleanup(limit)
            with self.subTest(limit=limit), self.assertRaises(ValueError):
                cleanup.cleanup_orphan_parts(limit)


if __name__ == '__main__':
    unittest.main(verbosity=2)
