import subprocess
import tempfile
import unittest
import uuid
import base64
import hashlib
import hmac
import json
import csv
import io
import secrets
import time
from datetime import date
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from pathlib import Path
from local_db import ROOT, sql
from migrate_db import migrate
from seed_local import seed

class DatabaseCase(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_test_' + uuid.uuid4().hex
        sql(f'CREATE DATABASE {self.database};')

    def tearDown(self):
        sql(f'DROP DATABASE {self.database};')

    def command_and_event(self):
        return """
INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash)
VALUES ('10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'M10', 'profile.updated', repeat('a',64));
INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
VALUES ('30000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'M10', '10000000-0000-4000-8000-000000000001', 1, 'profile.updated');
INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
VALUES ('40000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'M10', 'profile.updated', '10000000-0000-4000-8000-000000000001');
"""

    def check_photobook_cover_and_overview(self, owner, partner, space):
        def query(statement):
            return sql(statement, self.database)

        query(f"""GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{partner}',repeat('c',64),now()+interval '1 hour')""")
        cover = query(f"""SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}',
            'Cover','image/png','media','{uuid.uuid4()}',68,repeat('e',64))""")
        command = uuid.uuid4()

        def create(media, role='viewer', token='a', key=command):
            return query(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.register_photobook_with_presentation(repeat('{token}',64),
                '{key}','Cover test',NULL,'portrait','warm','blank-canvas','{role}','[]'::jsonb,'{media}')""")

        # Neither a recipient nor the other account implicitly gains image access.
        with self.assertRaises(subprocess.CalledProcessError):
            create(cover)
        with self.assertRaises(subprocess.CalledProcessError):
            create(cover, 'private', 'c', uuid.uuid4())
        self.assertEqual(query("SELECT count(*) FROM photobooks.photobooks WHERE title='Cover test'"), '0')
        query(f"""INSERT INTO account_platform.resource_grants
            (id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES ('{uuid.uuid4()}','{cover}','{owner}','{partner}','{space}','viewer')""")
        book = create(cover)
        self.assertEqual(create(cover), book)
        with self.assertRaises(subprocess.CalledProcessError):
            create(uuid.uuid4())
        self.assertEqual(query(f"""SELECT count(*) FROM media_library.media_usage_links
            WHERE consumer_resource_id='{book}' AND media_id='{cover}' AND usage_type='cover'"""), '1')

        def presentation(token, source='current'):
            result = query(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.photobook_presentation(repeat('{token}',64),'{book}','{source}')""")
            return json.loads(result) if result else None

        self.assertIsNone(presentation('c'))
        self.assertEqual(presentation('a')['coverMediaId'], cover)
        self.assertEqual(presentation('a')['collaborator']['role'], 'viewer')
        query(f"SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',1,true)")
        self.assertIsNone(presentation('c', 'draft'))
        visible = presentation('c')
        self.assertEqual(visible['theme'], 'warm')
        self.assertEqual(visible['publicationVersion'], '1')
        self.assertEqual(visible['coverMediaId'], cover)
        self.assertEqual([item['action'] for item in visible['activity']], ['photobook.publish'])
        query(f"UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id='{cover}'")
        self.assertNotIn(cover, json.dumps(presentation('c')))
        self.assertEqual(presentation('a')['coverMediaId'], cover)
        with self.assertRaises(subprocess.CalledProcessError):
            create(cover, 'private', 'c', uuid.uuid4())
        query(f"UPDATE account_platform.resources SET deleted_at=now() WHERE id='{cover}'")
        self.assertIsNone(presentation('a')['coverMediaId'])
        with self.assertRaises(subprocess.CalledProcessError):
            create(cover, 'private', 'a', uuid.uuid4())
        self.assertEqual(create(cover), book)

    def check_creation_permission_history(self, owner, partner, space, book, retry):
        def query(statement):
            return sql('SET ROLE ourspace_runtime; ' + statement, self.database)

        def history(token='a', limit=10, offset=0):
            return json.loads(query(f"""SELECT row_to_json(h)
                FROM app_internal.read_photobook_permission_history(
                    repeat('{token}',64),'{book}',{limit},{offset}) h"""))

        # Mirror the two M10 permissions granted by provision_runtime in this isolated database.
        sql("""GRANT EXECUTE ON FUNCTION
            app_internal.revoke_resource_grant(text,uuid,uuid,uuid,bigint,boolean),
            app_internal.issue_resource_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean)
            TO ourspace_runtime""", self.database)
        initial = history()
        self.assertEqual(initial['total_count'], 1)
        event, = initial['entries']
        self.assertEqual(event['action'], 'permission.grant')
        self.assertEqual(event['actorId'], owner)
        self.assertEqual(event['bookId'], book)
        self.assertEqual(event['granteeId'], partner)
        self.assertEqual(event['granteeRole'], 'editor')
        self.assertIsNone(event['pageId'])
        with self.assertRaises(subprocess.CalledProcessError):
            history('c')

        grant = sql(f"""SELECT id FROM account_platform.resource_grants
            WHERE resource_id='{book}' AND granted_at='{event['recordedAt']}'""", self.database)
        self.assertTrue(grant)
        query(f"""SELECT app_internal.revoke_resource_grant(
            repeat('a',64),'{uuid.uuid4()}','{book}','{grant}',1,true)""")
        self.assertEqual(sql(retry, self.database), book)
        self.assertEqual(sql(f"""SELECT count(*) FROM account_platform.resource_grants
            WHERE resource_id='{book}' AND revoked_at IS NULL""", self.database), '0')
        query(f"""SELECT app_internal.issue_resource_grant(
            repeat('a',64),'{uuid.uuid4()}','{book}','{space}','{partner}','viewer',2,true)""")
        changes = history()
        self.assertEqual(changes['total_count'], 3)
        self.assertEqual([(item['action'], item['granteeRole']) for item in changes['entries']], [
            ('permission.grant', 'viewer'), ('permission.revoke', 'editor'), ('permission.grant', 'editor'),
        ])
        self.assertEqual(history(limit=1, offset=2)['entries'], [event])
        self.assertEqual(len({item['eventId'] for item in changes['entries']}), 3)

    def check_confirmed_diary_snapshot(self, entry, book, page, media, usage, owner, partner, space):
        def query(statement):
            return sql(statement, self.database)

        query("GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime")
        self.assertEqual(query("""SELECT has_function_privilege('ourspace_runtime',
            'app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean)',
            'EXECUTE')"""), 'f')
        partner_entry = query("""SELECT app_internal.create_diary_entry(
            repeat('b',64),gen_random_uuid(),'2026-06-19','Private partner title','Partner story')""")

        def preview(source=entry, token='a', target='NULL', ids='ARRAY[]'):
            return json.loads(query(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.preview_diary_snapshot(
                    repeat('{token}',64),'{source}','{book}',{target},{ids}::uuid[])"""))

        def insert(key, confirmation, source=entry, token='a', target='NULL', ids='ARRAY[]'):
            return query(f"""SET ROLE ourspace_runtime;
                SELECT * FROM app_internal.insert_confirmed_diary_snapshot(
                    repeat('{token}',64),'{key}','{source}','{book}',{target},{ids}::uuid[],'{confirmation}')""")

        def page_count():
            return query(f"SELECT count(*) FROM photobooks.pages WHERE book_id='{book}'")

        with self.assertRaises(subprocess.CalledProcessError):
            preview(partner_entry, 'b')  # Viewer cannot insert their own Diary.
        with self.assertRaises(subprocess.CalledProcessError):
            preview(entry, 'b')  # Another account's source stays private.

        # Changing the source, target Page, or Book invalidates the old consent
        # even when the visible audience has not changed.
        for table, resource, target in (
            ('diary_entries', entry, 'NULL'),
            ('pages', page, f"'{page}'"),
            ('photobooks', book, 'NULL'),
        ):
            previous = preview(target=target)
            query(f"UPDATE photobooks.{table} SET version=version+1 WHERE id='{resource}'")
            stale_key = uuid.uuid4()
            with self.assertRaises(subprocess.CalledProcessError):
                insert(stale_key, previous['confirmation'], target=target)
            self.assertEqual(query(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{stale_key}'"), '0')
            self.assertEqual(page_count(), '1')
        self.assertEqual(query(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE page_id='{page}'"), '1')

        selected = f"ARRAY['{usage}']"
        shared = preview(ids=selected)
        self.assertEqual(len(shared['readers']), 2)
        self.assertEqual(shared['media'][0]['id'], usage)
        query(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}'")
        with self.assertRaises(subprocess.CalledProcessError):
            insert(uuid.uuid4(), shared['confirmation'], ids=selected)
        with self.assertRaises(subprocess.CalledProcessError):
            preview(ids=selected)
        self.assertEqual(page_count(), '1')

        query(f"UPDATE photobooks.pages SET access_mode='private' WHERE id='{page}'")
        private = preview(target=f"'{page}'", ids=selected)
        self.assertEqual([reader['self'] for reader in private['readers']], [True])
        self.assertEqual(private['accessMode'], 'private')
        self.assertIn('Private memory', private['text'])
        self.assertEqual(len(preview()['readers']), 2)
        with self.assertRaises(subprocess.CalledProcessError):
            insert(uuid.uuid4(), private['confirmation'])
        self.assertEqual(page_count(), '1')

        query(f"""UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{book}';
            INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES(gen_random_uuid(),'{book}','{owner}','{partner}','{space}','editor')""")
        with self.assertRaises(subprocess.CalledProcessError):
            preview(partner_entry, 'b', f"'{page}'")
        with self.assertRaises(subprocess.CalledProcessError):
            preview(entry, 'b')
        draft = preview(partner_entry, 'b')
        key = uuid.uuid4()
        inserted = insert(key, draft['confirmation'], partner_entry, 'b')
        self.assertEqual(insert(key, draft['confirmation'], partner_entry, 'b'), inserted)
        self.assertEqual(page_count(), '2')
        snapshot_id, target_id, _ = inserted.split('|')
        self.assertNotEqual(target_id, page)
        self.assertEqual(query(f"""SELECT count(*) FROM photobooks.diary_snapshot_provenance
            WHERE id='{snapshot_id}' AND page_id='{target_id}' AND source_entry_id='{partner_entry}'"""), '1')
        self.assertIn('Partner story', query(f"SELECT content FROM photobooks.pages WHERE id='{target_id}'"))
        with self.assertRaises(subprocess.CalledProcessError):
            insert(key, draft['confirmation'], partner_entry, 'b', f"'{target_id}'")
        query(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{book}' AND revoked_at IS NULL")
        with self.assertRaises(subprocess.CalledProcessError):
            insert(key, draft['confirmation'], partner_entry, 'b')
        self.assertEqual(page_count(), '2')

    def setUp(self):
        self.database = 'ourspace_test_' + uuid.uuid4().hex
        sql(f'CREATE DATABASE {self.database};')
