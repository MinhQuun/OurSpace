"""Real database tests; creates/drops only a fresh randomly named test database."""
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
from places_integration import PlacesIntegrationTests  # included in unittest discovery


class MigrationIntegrationTests(unittest.TestCase):
    def test_original_filename_is_persisted_and_owner_scoped(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        command=str(uuid.uuid4())
        upload=sql(f"SELECT app_internal.begin_media_upload_with_name(repeat('a',64),'{command}','Initial title','camera-original.jpg','image/jpeg',3,repeat('a',64));",self.database)
        self.assertEqual(sql(f"SELECT app_internal.begin_media_upload_with_name(repeat('a',64),'{command}','Initial title','camera-original.jpg','image/jpeg',3,repeat('a',64));",self.database),upload)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.begin_media_upload_with_name(repeat('a',64),'{command}','Initial title','different.jpg','image/jpeg',3,repeat('a',64));",self.database)
        media=sql(f"SELECT app_internal.finalize_media_upload(repeat('a',64),'{upload}','image/jpeg',3,repeat('a',64));",self.database)
        self.assertEqual(sql(f"SELECT original_name FROM media_library.media WHERE id='{media}';",self.database),'camera-original.jpg')
        self.assertEqual(sql(f"SELECT app_internal.read_media_original_name(repeat('a',64),'{media}');",self.database),'camera-original.jpg')
        self.assertEqual(sql(f"SELECT app_internal.read_media_original_name(repeat('b',64),'{media}') IS NULL;",self.database),'t')
        version=sql(f"SELECT version FROM media_library.media WHERE id='{media}';",self.database)
        sql(f"SELECT app_internal.update_media_metadata(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,{version},'Edited title',NULL);",self.database)
        self.assertEqual(sql(f"SELECT title||':'||original_name FROM media_library.media WHERE id='{media}';",self.database),'Edited title:camera-original.jpg')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.begin_media_upload_with_name(repeat('a',64),'{uuid.uuid4()}','Bad title','../private.jpg','image/jpeg',3,repeat('b',64));",self.database)

    def test_capture_metadata_is_owner_scoped_and_idempotent(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Capture','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        upload=str(uuid.uuid4())
        sql(f"INSERT INTO media_library.upload_items(id,owner_id,title,mime_type,byte_size,sha256,media_id,completed_at) VALUES ('{upload}','{owner}','Capture','image/jpeg',3,repeat('a',64),'{media}',clock_timestamp());",self.database)
        role='capture_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.record_media_capture_metadata(text,uuid,timestamp without time zone,smallint) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def record(token='a',date='2020-02-29 23:58:57',offset='420'):
            return sql(f"SET ROLE {role}; SELECT app_internal.record_media_capture_metadata(repeat('{token}',64),'{upload}','{date}'::timestamp,{offset}::smallint);",self.database)
        self.assertEqual(record(),media)
        self.assertEqual(record(),media)
        self.assertEqual(sql(f"SELECT captured_local_at::text||':'||captured_offset_minutes||':'||captured_provenance FROM media_library.media WHERE id='{media}';",self.database),'2020-02-29 23:58:57:420:exif:DateTimeOriginal')
        with self.assertRaises(subprocess.CalledProcessError): record(token='b')
        with self.assertRaises(subprocess.CalledProcessError): record(date='2020-03-01 00:00:00')
        unknown=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Unknown date','image/jpeg','media','{uuid.uuid4()}',3,repeat('b',64));",self.database)
        self.assertEqual(sql(f"SELECT (captured_local_at IS NULL AND captured_offset_minutes IS NULL AND captured_provenance IS NULL)::text FROM media_library.media WHERE id='{unknown}';",self.database),'true')

    def test_media_metadata_versioned_command(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Before','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        role='metadata_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.update_media_metadata(text,uuid,uuid,uuid,bigint,text,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.media_metadata_edit_context(text,uuid) TO {role};",self.database)
        def context(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(json_build_object('space_id',c.space_id)),'[]') FROM app_internal.media_metadata_edit_context(repeat('{token}',64),'{media}') c;",self.database))
        self.assertEqual(context(),[{'space_id':None}])
        self.assertEqual(context('b'),[])
        binary=sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE resource_id='{media}';",self.database)
        def update(version=1,title='After',token='a',command=None,space=None):
            context=f"'{space}'" if space else 'NULL'
            return sql(f"SET ROLE {role}; SELECT app_internal.update_media_metadata(repeat('{token}',64),'{command or uuid.uuid4()}','{media}',{context},{version},'{title}','Synthetic description');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(token='b')
        with self.assertRaises(subprocess.CalledProcessError): update(title=' ')
        command=str(uuid.uuid4())
        self.assertEqual(update(command=command),media)
        self.assertEqual(update(command=command),media)
        self.assertEqual(sql(f"SELECT title||':'||version FROM media_library.media WHERE id='{media}';",self.database),'After:2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): update(command=command,title='Different')
        with self.assertRaises(subprocess.CalledProcessError): update(version=1,title='Stale')
        def race(title):
            try: return update(version=2,title=title)
            except subprocess.CalledProcessError: return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes=list(pool.map(race,['Writer one','Writer two']))
        self.assertEqual(outcomes.count(media),1)
        self.assertEqual(sql(f"SELECT version FROM media_library.media WHERE id='{media}';",self.database),'3')
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(context(),[{'space_id':space}])
        self.assertEqual(context('b'),[])
        with self.assertRaises(subprocess.CalledProcessError): update(version=3)
        with self.assertRaises(subprocess.CalledProcessError): update(version=3,token='b',space=space)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor');",self.database)
        self.assertEqual(context('b'),[{'space_id':space}])
        editor_command=str(uuid.uuid4())
        self.assertEqual(update(version=3,title='Editor title',token='b',space=space,command=editor_command),media)
        self.assertEqual(update(version=3,title='Editor title',token='b',space=space,command=editor_command),media)
        self.assertEqual(update(version=4,title='Shared owner title',space=space),media)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND role='editor';",self.database)
        self.assertEqual(context('b'),[])
        with self.assertRaises(subprocess.CalledProcessError): update(version=3,title='Editor title',token='b',space=space,command=editor_command)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor'); UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        for token in ['a','b']:
            self.assertEqual(context(token),[])
            with self.assertRaises(subprocess.CalledProcessError): update(version=5,token=token,space=space)
        with self.assertRaises(subprocess.CalledProcessError): update(version=5)
        self.assertEqual(sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE resource_id='{media}';",self.database),binary)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND revoked_at IS NULL; UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(version=5)
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(command=command)

    def test_media_tags_versioned_command(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Before','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        role='metadata_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.update_media_tags(text,uuid,uuid,uuid,bigint,text[]) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.media_metadata_edit_context(text,uuid) TO {role};",self.database)
        def context(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(json_build_object('space_id',c.space_id)),'[]') FROM app_internal.media_metadata_edit_context(repeat('{token}',64),'{media}') c;",self.database))
        self.assertEqual(context(),[{'space_id':None}])
        self.assertEqual(context('b'),[])
        binary=sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE resource_id='{media}';",self.database)
        def update(version=1,title='After',token='a',command=None,space=None):
            context=f"'{space}'" if space else 'NULL'
            return sql(f"SET ROLE {role}; SELECT app_internal.update_media_tags(repeat('{token}',64),'{command or uuid.uuid4()}','{media}',{context},{version},ARRAY['{title}']::text[]);",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(token='b')
        with self.assertRaises(subprocess.CalledProcessError): update(title=' ')
        for invalid in ["NULL","ARRAY[NULL]::text[]","ARRAY['x','x']","ARRAY[['x']]","ARRAY[' padded ']"]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SET ROLE {role}; SELECT app_internal.update_media_tags(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,1,{invalid});",self.database)
        command=str(uuid.uuid4())
        self.assertEqual(update(command=command),media)
        self.assertEqual(update(command=command),media)
        self.assertEqual(sql(f"SELECT title||':'||version FROM media_library.media WHERE id='{media}';",self.database),'Before:2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): update(command=command,title='Different')
        with self.assertRaises(subprocess.CalledProcessError): update(version=1,title='Stale')
        def race(title):
            try: return update(version=2,title=title)
            except subprocess.CalledProcessError: return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes=list(pool.map(race,['Writer one','Writer two']))
        self.assertEqual(outcomes.count(media),1)
        self.assertEqual(sql(f"SELECT version FROM media_library.media WHERE id='{media}';",self.database),'3')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_tags WHERE media_id='{media}';",self.database),'1')
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(context(),[{'space_id':space}])
        self.assertEqual(context('b'),[])
        with self.assertRaises(subprocess.CalledProcessError): update(version=3)
        with self.assertRaises(subprocess.CalledProcessError): update(version=3,token='b',space=space)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor');",self.database)
        self.assertEqual(context('b'),[{'space_id':space}])
        editor_command=str(uuid.uuid4())
        self.assertEqual(update(version=3,title='Editor title',token='b',space=space,command=editor_command),media)
        self.assertEqual(update(version=3,title='Editor title',token='b',space=space,command=editor_command),media)
        self.assertEqual(update(version=4,title='Shared owner title',space=space),media)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND role='editor';",self.database)
        self.assertEqual(context('b'),[])
        with self.assertRaises(subprocess.CalledProcessError): update(version=3,title='Editor title',token='b',space=space,command=editor_command)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor'); UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        for token in ['a','b']:
            self.assertEqual(context(token),[])
            with self.assertRaises(subprocess.CalledProcessError): update(version=5,token=token,space=space)
        with self.assertRaises(subprocess.CalledProcessError): update(version=5)
        self.assertEqual(sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE resource_id='{media}';",self.database),binary)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND revoked_at IS NULL; UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(version=5)
        sql(f"UPDATE account_platform.resources SET deleted_at=NULL WHERE id='{media}';",self.database)
        sql(f"SET ROLE {role}; SELECT app_internal.update_media_tags(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,5,ARRAY[]::text[]);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_tags WHERE media_id='{media}';",self.database),'0')
        self.assertEqual(update(version=6,title='After'),media)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.tags WHERE owner_id='{a}' AND value='After';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.tags WHERE owner_id='{b}';",self.database),'0')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(command=command)

    def test_media_memory_date_versioned_command(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Before','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        role='metadata_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.update_media_memory_date(text,uuid,uuid,uuid,bigint,date) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.media_metadata_edit_context(text,uuid) TO {role};",self.database)
        def context(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(json_build_object('space_id',c.space_id)),'[]') FROM app_internal.media_metadata_edit_context(repeat('{token}',64),'{media}') c;",self.database))
        self.assertEqual(context(),[{'space_id':None}])
        self.assertEqual(context('b'),[])
        binary=sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE resource_id='{media}';",self.database)
        def update(version=1,day='2020-02-29',token='a',command=None,space=None):
            context=f"'{space}'" if space else 'NULL'
            return sql(f"SET ROLE {role}; SELECT app_internal.update_media_memory_date(repeat('{token}',64),'{command or uuid.uuid4()}','{media}',{context},{version},{'NULL' if day is None else chr(39)+day+chr(39)});",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(token='b')
        with self.assertRaises(subprocess.CalledProcessError): update(day=' ')
        for invalid in ['2023-02-29','infinity','10000-01-01','0001-01-01 BC']:
            with self.assertRaises(subprocess.CalledProcessError): update(day=invalid)
        command=str(uuid.uuid4())
        self.assertEqual(update(command=command),media)
        self.assertEqual(update(command=command),media)
        self.assertEqual(sql(f"SELECT memory_date||':'||version FROM media_library.media WHERE id='{media}';",self.database),'2020-02-29:2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): update(command=command,day='2021-01-01')
        with self.assertRaises(subprocess.CalledProcessError): update(version=1,day='2022-01-01')
        def race(day):
            try: return update(version=2,day=day)
            except subprocess.CalledProcessError: return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes=list(pool.map(race,['2023-01-01','2023-01-02']))
        self.assertEqual(outcomes.count(media),1)
        self.assertEqual(sql(f"SELECT version FROM media_library.media WHERE id='{media}';",self.database),'3')
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(context(),[{'space_id':space}])
        self.assertEqual(context('b'),[])
        with self.assertRaises(subprocess.CalledProcessError): update(version=3)
        with self.assertRaises(subprocess.CalledProcessError): update(version=3,token='b',space=space)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor');",self.database)
        self.assertEqual(context('b'),[{'space_id':space}])
        editor_command=str(uuid.uuid4())
        self.assertEqual(update(version=3,day='2024-01-01',token='b',space=space,command=editor_command),media)
        self.assertEqual(update(version=3,day='2024-01-01',token='b',space=space,command=editor_command),media)
        self.assertEqual(sql(f"SELECT memory_date_set_by FROM media_library.media WHERE id='{media}';",self.database),b)
        self.assertEqual(update(version=4,day='2024-01-02',space=space),media)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND role='editor';",self.database)
        self.assertEqual(context('b'),[])
        with self.assertRaises(subprocess.CalledProcessError): update(version=3,day='2024-01-01',token='b',space=space,command=editor_command)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor'); UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        for token in ['a','b']:
            self.assertEqual(context(token),[])
            with self.assertRaises(subprocess.CalledProcessError): update(version=5,token=token,space=space)
        with self.assertRaises(subprocess.CalledProcessError): update(version=5)
        self.assertEqual(sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE resource_id='{media}';",self.database),binary)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND revoked_at IS NULL; UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(version=5)
        sql(f"UPDATE account_platform.resources SET deleted_at=NULL WHERE id='{media}';",self.database)
        self.assertEqual(update(version=5,day=None),media)
        self.assertEqual(sql(f"SELECT (memory_date IS NULL AND memory_date_set_by='{a}' AND memory_date_set_at IS NOT NULL)::text FROM media_library.media WHERE id='{media}';",self.database),'true')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(command=command)

    def test_duplicate_completion_requires_resolution(self):
        migrate(database=self.database); seed(self.database)
        users=['10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002']
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in zip(users,['a','b']):
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        def begin(token='a'):
            return sql(f"SELECT app_internal.begin_media_upload(repeat('{token}',64),'{uuid.uuid4()}','Synthetic','image/png',3,repeat('a',64));",self.database)
        def finish(item,token='a'):
            return sql(f"SELECT app_internal.finalize_media_upload(repeat('{token}',64),'{item}','image/png',3,repeat('a',64));",self.database)
        items=[begin(),begin()]
        def attempt(item):
            try: return finish(item)
            except subprocess.CalledProcessError: return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes=list(pool.map(attempt,items))
        self.assertEqual(sum(value is not None for value in outcomes),1)
        winner=next(i for i,value in enumerate(outcomes) if value)
        self.assertEqual(finish(items[winner]),outcomes[winner])
        loser=items[1-winner]
        with self.assertRaises(subprocess.CalledProcessError): finish(loser)
        sql(f"SELECT app_internal.keep_upload_separate(repeat('a',64),'{loser}',true);",self.database)
        separate=finish(loser); self.assertNotEqual(separate,outcomes[winner])
        self.assertEqual(finish(loser),separate)
        self.assertNotIn(finish(begin('b'),'b'),[separate,outcomes[winner]])

    def test_upload_keep_separate_decision(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        def begin():
            return sql(f"SELECT app_internal.begin_media_upload(repeat('a',64),'{uuid.uuid4()}','Synthetic','image/png',3,repeat('a',64));",self.database)
        def finish(item):
            return sql(f"SELECT app_internal.finalize_media_upload(repeat('a',64),'{item}','image/png',3,repeat('a',64));",self.database)
        def separate(item,token='a',confirmed='true'):
            return sql(f"SELECT app_internal.keep_upload_separate(repeat('{token}',64),'{item}',{confirmed});",self.database)
        original=finish(begin()); item=begin()
        for args in [(item,'b','true'),(item,'a','false')]:
            with self.assertRaises(subprocess.CalledProcessError): separate(*args)
        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _:separate(item),range(2)))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{item}' AND action='upload.keep_separate';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.reuse_media_upload(repeat('a',64),'{item}','{original}',true);",self.database)
        created=finish(item)
        self.assertNotEqual(created,original)
        self.assertEqual(finish(item),created)
        separate(item)
        self.assertEqual(sql("SELECT count(*) FROM media_library.media;",self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{created}';",self.database),'0')
        for query in [f"DELETE FROM media_library.upload_separate_decisions WHERE upload_id='{item}';",f"UPDATE media_library.upload_separate_decisions SET confirmed_at=clock_timestamp() WHERE upload_id='{item}';"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(query,self.database)
        cancelled=begin(); separate(cancelled)
        sql(f"SELECT app_internal.cancel_media_upload(repeat('a',64),'{cancelled}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): separate(cancelled)
        reused=begin()
        sql(f"SELECT app_internal.reuse_media_upload(repeat('a',64),'{reused}','{original}',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError): separate(reused)
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): separate(item)

    def test_upload_reuse_resolution(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        def begin(token='a',digest='a'):
            return sql(f"SELECT app_internal.begin_media_upload(repeat('{token}',64),'{uuid.uuid4()}','Synthetic','image/png',3,repeat('{digest}',64));",self.database)
        original=begin()
        media=sql(f"SELECT app_internal.finalize_media_upload(repeat('a',64),'{original}','image/png',3,repeat('a',64));",self.database)
        def reuse(item,token='a',confirmed='true'):
            return sql(f"SELECT app_internal.reuse_media_upload(repeat('{token}',64),'{item}','{media}',{confirmed});",self.database)
        item=begin()
        for args in [(item,'a','false'),(item,'b','true'),(begin('b'),'b','true'),(begin(digest='b'),'a','true')]:
            with self.assertRaises(subprocess.CalledProcessError): reuse(*args)
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _:reuse(item),range(2))),[media,media])
        self.assertEqual(reuse(begin()),media)
        self.assertEqual(sql("SELECT count(*) FROM media_library.media;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id=(SELECT finalize_command FROM media_library.upload_items WHERE id='{item}');",self.database),'1')
        self.assertEqual(sql(f"SELECT reused FROM media_library.upload_items WHERE id='{item}';",self.database),'t')
        for query in [f"UPDATE media_library.upload_items SET reused=false WHERE id='{item}';",f"SELECT app_internal.cancel_media_upload(repeat('a',64),'{item}');",f"SELECT app_internal.finalize_media_upload(repeat('a',64),'{item}','image/png',3,repeat('a',64));"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(query,self.database)
        def attempt(query):
            try: sql(query,self.database); return True
            except subprocess.CalledProcessError: return False
        for competing in ['cancel','finalize']:
            racing=begin()
            other=(f"SELECT app_internal.cancel_media_upload(repeat('a',64),'{racing}');" if competing=='cancel' else f"SELECT app_internal.finalize_media_upload(repeat('a',64),'{racing}','image/png',3,repeat('a',64));")
            with ThreadPoolExecutor(max_workers=2) as pool:
                outcomes=list(pool.map(attempt,[f"SELECT app_internal.reuse_media_upload(repeat('a',64),'{racing}','{media}',true);",other]))
            self.assertEqual(sum(outcomes),1)
        cancelled=begin()
        sql(f"SELECT app_internal.cancel_media_upload(repeat('a',64),'{cancelled}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): reuse(cancelled)
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): reuse(item)
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): reuse(item)

    def test_upload_cancel_serializes_with_finalize(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        def begin():
            item=sql(f"SELECT app_internal.begin_media_upload(repeat('a',64),'{uuid.uuid4()}','Synthetic','image/png',3,repeat('a',64));",self.database)
            sql(f"SELECT app_internal.keep_upload_separate(repeat('a',64),'{item}',true);",self.database)
            return item
        def cancel(item,token='a'):
            return sql(f"SELECT app_internal.cancel_media_upload(repeat('{token}',64),'{item}');",self.database)
        def finish(item):
            return sql(f"SELECT app_internal.finalize_media_upload(repeat('a',64),'{item}','image/png',3,repeat('a',64));",self.database)
        item=begin()
        with self.assertRaises(subprocess.CalledProcessError): cancel(item,'b')
        cancel(item); cancel(item)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{item}' AND action='upload.cancel';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): finish(item)
        self.assertEqual(sql("SELECT count(*) FROM app_internal.list_pending_media_uploads(repeat('a',64),NULL);",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError): sql(f"UPDATE media_library.upload_items SET cancelled_at=NULL WHERE id='{item}';",self.database)
        completed=begin(); media=finish(completed)
        with self.assertRaises(subprocess.CalledProcessError): cancel(completed)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')
        def attempt(fn,item):
            try: fn(item); return True
            except subprocess.CalledProcessError: return False
        for _ in range(3):
            racing=begin()
            with ThreadPoolExecutor(max_workers=2) as pool:
                futures=[pool.submit(attempt,fn,racing) for fn in [cancel,finish]]
                outcomes=[f.result() for f in futures]
            self.assertEqual(sum(outcomes),1)
            self.assertEqual(sql(f"SELECT ((media_id IS NOT NULL)::integer+(cancelled_at IS NOT NULL)::integer) FROM media_library.upload_items WHERE id='{racing}';",self.database),'1')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): cancel(item)

    def test_owned_upload_reservation_and_atomic_finalize(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='upload_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.begin_media_upload(text,uuid,text,text,bigint,text),app_internal.read_media_upload(text,uuid),app_internal.finalize_media_upload(text,uuid,text,bigint,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def begin(command_id=command,title='Synthetic',token='a',size=3):
            return sql(f"SET ROLE {role}; SELECT app_internal.begin_media_upload(repeat('{token}',64),'{command_id}','{title}','image/png',{size},repeat('a',64));",self.database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            ids=list(pool.map(lambda _: begin(),range(2)))
        upload=ids[0]
        self.assertEqual(ids,[upload,upload])
        def read(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(u),'[]') FROM app_internal.read_media_upload(repeat('{token}',64),'{upload}') u;",self.database))
        item=read()[0]
        self.assertEqual(item['bucket'],'media')
        self.assertNotEqual(item['object_key'],upload)
        self.assertIsNone(item['media_id'])
        self.assertEqual(read('b'),[])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE uploaded_by='{a}';",self.database),'0')
        for args in [dict(title='Changed'),dict(size=0)]:
            with self.assertRaises(subprocess.CalledProcessError): begin(**args)
        # Identical content from another owner is a separate intent, no cross-owner dedup leak.
        self.assertNotEqual(begin(token='b'),upload)
        def finish(token='a',size=3,mime='image/png',sha='a'):
            return sql(f"SET ROLE {role}; SELECT app_internal.finalize_media_upload(repeat('{token}',64),'{upload}','{mime}',{size},repeat('{sha}',64));",self.database)
        for args in [dict(token='b'),dict(size=4),dict(mime='image/jpeg'),dict(sha='b')]:
            with self.assertRaises(subprocess.CalledProcessError): finish(**args)
        sql(f"BEGIN; SET ROLE {role}; SELECT app_internal.finalize_media_upload(repeat('a',64),'{upload}','image/png',3,repeat('a',64)); ROLLBACK;",self.database)
        self.assertIsNone(read()[0]['media_id'])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE uploaded_by='{a}';",self.database),'0')
        with ThreadPoolExecutor(max_workers=2) as pool:
            media=list(pool.map(lambda _: finish(),range(2)))
        self.assertEqual(media,[media[0],media[0]])
        self.assertEqual(read()[0]['media_id'],media[0])
        self.assertEqual(finish(),media[0])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE uploaded_by='{a}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{media[0]}';",self.database),'0')
        self.assertEqual(sql(f"SELECT object_key FROM app_internal.binary_objects WHERE resource_id='{media[0]}';",self.database),item['object_key'])
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{media[0]}' AND action='media.register';",self.database),'1')
        for query in [f"SET ROLE {role}; SELECT * FROM media_library.upload_items;",f"UPDATE media_library.upload_items SET object_key='{uuid.uuid4()}' WHERE id='{upload}';",f"UPDATE media_library.upload_items SET media_id=NULL,completed_at=NULL WHERE id='{upload}';"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(query,self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Forged','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        self.assertEqual(read(),[])
        with self.assertRaises(subprocess.CalledProcessError): finish()
        with self.assertRaises(subprocess.CalledProcessError): begin()


    def test_m02_media_usage_links_are_acl_bound_and_non_cascading(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        owner_book=sql(f"SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Owner book',NULL,'portrait');",self.database)
        partner_book=sql(f"SELECT app_internal.register_photobook(repeat('b',64),'{uuid.uuid4()}','Partner book',NULL,'portrait');",self.database)
        owner_page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{owner_book}';",self.database)
        partner_page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{partner_book}';",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Usage source','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        source_binary=sql(f"SELECT id FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database)
        variant=str(uuid.uuid4())
        sql(f"""INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
VALUES ('{variant}','{media}','{source_binary}','{owner}','{uuid.uuid4()}',1,'{{}}','image/jpeg','ready',3,repeat('b',64),clock_timestamp());
INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256)
VALUES ('{variant}','{media}','variant','media','{uuid.uuid4()}',3,repeat('b',64));""",self.database)
        invitation,space,grant,book_grant,editor_grant=[str(uuid.uuid4()) for _ in range(5)]
        role='media_usage_'+uuid.uuid4().hex
        sql(f"""CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA app_internal TO {role};
GRANT EXECUTE ON FUNCTION app_internal.register_media_usage_link(text,uuid,uuid,uuid,text,uuid,uuid,text,boolean),
app_internal.read_media_usage_links(text,uuid),
app_internal.revoke_media_usage_link(text,uuid,uuid,boolean) TO {role};""",self.database)
        self.addCleanup(lambda: sql(f"DROP ROLE {role};"))
        def link(token,media_id,target,placement,selected_variant='NULL',confirmed='true',command=None):
            try:
                return sql(f"""SET ROLE {role};
SELECT app_internal.register_media_usage_link(repeat('{token}',64),'{command or uuid.uuid4()}','{media_id}',{selected_variant},
'M01','{target}','{placement}','photobook_page',{confirmed});""",self.database)
            except subprocess.CalledProcessError: raise
        def read(token,media_id):
            return json.loads(sql(f"""SET ROLE {role};
SELECT coalesce(json_agg(u),'[]') FROM app_internal.read_media_usage_links(repeat('{token}',64),'{media_id}') u;""",self.database))
        def revoke(token,usage_id,command=None):
            return sql(f"""SET ROLE {role};
SELECT app_internal.revoke_media_usage_link(repeat('{token}',64),'{command or uuid.uuid4()}','{usage_id}',true);""",self.database)
        first_placement,second_placement,partner_placement,editor_placement=[str(uuid.uuid4()) for _ in range(4)]
        with self.assertRaises(subprocess.CalledProcessError):
            link('b',media,partner_page,partner_placement)
        command=str(uuid.uuid4())
        first=link('a',media,owner_page,first_placement,selected_variant=f"'{variant}'",command=command)
        self.assertEqual(link('a',media,owner_page,first_placement,selected_variant=f"'{variant}'",command=command),first)
        self.assertEqual(link('a',media,owner_page,first_placement,selected_variant=f"'{variant}'",command=str(uuid.uuid4())),first)
        second=link('a',media,owner_page,second_placement)
        self.assertNotEqual(first,second)
        self.assertEqual([row['variant_id'] for row in read('a',media)],[variant,None])
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND revoked_at IS NULL;",self.database),'2')
        self.assertEqual(read('b',media),[])
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
('{grant}','{media}','{owner}','{partner}','{space}','viewer'),
('{book_grant}','{partner_book}','{partner}','{owner}','{space}','viewer');
COMMIT;""",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            link('a',media,partner_page,editor_placement)
        sql(f"""UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{book_grant}';
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
VALUES ('{editor_grant}','{partner_book}','{partner}','{owner}','{space}','editor');""",self.database)
        editor_link=link('a',media,partner_page,editor_placement)
        third=link('b',media,partner_page,partner_placement)
        self.assertEqual([row['id'] for row in read('b',media)],[editor_link,third])
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(read('b',media),[])
        self.assertEqual(revoke('b',third),third)
        self.assertEqual(len(read('a',media)),3)
        self.assertEqual(revoke('a',first),first)
        self.assertEqual([row['id'] for row in read('a',media)],[second,editor_link])
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        self.assertEqual(read('a',media),[])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}';",self.database),'4')
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','media_library.media_usage_links','SELECT')::text;",self.database),'false')
        self.assertEqual(sql("SELECT has_function_privilege('public','app_internal.register_media_usage_link(text,uuid,uuid,uuid,text,uuid,uuid,text,boolean)','EXECUTE')::text;",self.database),'false')
    def test_media_sharing_copy_identity_and_lifecycle(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT; UPDATE account_platform.accounts SET state='active';""",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Synthetic','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        role='media_share_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.share_media(text,uuid,uuid,uuid,uuid,text,bigint,boolean),app_internal.list_media(text,integer),app_internal.resolve_readable_binary(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def share(mode='shared_copy',version=1,command=None,token='a',confirmed='true'):
            return sql(f"SET ROLE {role}; SELECT app_internal.share_media(repeat('{token}',64),'{command or uuid.uuid4()}','{media}','{b}','{space}','{mode}',{version},{confirmed});",self.database)
        def listing(token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.list_media(repeat('{token}',64),50) m;",self.database))
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.find_media_duplicates(text,text,bigint,uuid) TO {role};",self.database)
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.list_media_page(text,timestamptz,uuid) TO {role};",self.database)
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.read_media_preview_source(text,uuid) TO {role};",self.database)
        def preview(media_id,token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.read_media_preview_source(repeat('{token}',64),'{media_id}') m;",self.database))
        self.assertEqual(preview(media),[])
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.read_media_detail(text,uuid) TO {role};",self.database)
        def detail(media_id,token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.read_media_detail(repeat('{token}',64),'{media_id}') m;",self.database))
        self.assertEqual(detail(media),[])
        self.assertEqual(detail(str(uuid.uuid4())),[])
        sql(f"UPDATE media_library.media SET description='Synthetic description' WHERE id='{media}';",self.database)
        original_detail=detail(media,'a')[0]
        self.assertEqual(set(original_detail),{'id','title','description','mime_type','created_at','updated_at','version','byte_size'})
        self.assertEqual(original_detail['description'],'Synthetic description')
        self.assertEqual(original_detail['byte_size'],3)
        self.assertEqual(original_detail['version'],2)
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.read_media_memory_date(text,uuid) TO {role};",self.database)
        def memory_date(media_id,token='b',zone='UTC'):
            return json.loads(sql(f"SET TIME ZONE '{zone}'; SET ROLE {role}; SELECT coalesce(json_agg(json_build_object('memory_date',d.memory_date)),'[]') FROM app_internal.read_media_memory_date(repeat('{token}',64),'{media_id}') d;",self.database))
        self.assertEqual(memory_date(media),[])
        self.assertEqual(memory_date(media,'a'),[{'memory_date':None}])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"UPDATE media_library.media SET memory_date='2020-02-29' WHERE id='{media}';",self.database)
        sql(f"UPDATE media_library.media SET memory_date='2020-02-29',memory_date_set_by='{a}',memory_date_set_at=clock_timestamp() WHERE id='{media}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"UPDATE media_library.media SET memory_date='infinity' WHERE id='{media}';",self.database)
        self.assertEqual(memory_date(media,'a','Pacific/Kiritimati'),[{'memory_date':'2020-02-29'}])
        self.assertEqual(memory_date(media,'a','Pacific/Honolulu'),[{'memory_date':'2020-02-29'}])
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.read_media_favorite(text,uuid) TO {role};",self.database)
        def favorite(media_id,token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(f),'[]') FROM app_internal.read_media_favorite(repeat('{token}',64),'{media_id}') f;",self.database))
        self.assertEqual(favorite(media),[])
        self.assertEqual(favorite(media,'a'),[{'favorited':False,'version':0}])
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.set_media_favorite(text,uuid,uuid,bigint,boolean) TO {role};",self.database)
        def set_favorite(media_id,version=0,value=True,token='a',command=None):
            return sql(f"SET ROLE {role}; SELECT app_internal.set_media_favorite(repeat('{token}',64),'{command or uuid.uuid4()}','{media_id}',{version},{str(value).lower()});",self.database)
        with self.assertRaises(subprocess.CalledProcessError): set_favorite(media,token='b')
        favorite_command=str(uuid.uuid4())
        self.assertEqual(set_favorite(media,command=favorite_command),media)
        self.assertEqual(set_favorite(media,command=favorite_command),media)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{favorite_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): set_favorite(media,command=favorite_command,value=False)
        with self.assertRaises(subprocess.CalledProcessError): set_favorite(media)

        self.assertEqual(favorite(media,'a'),[{'favorited':True,'version':1}])
        self.assertEqual(favorite(media),[])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM media_library.media_favorites;",self.database)
        before_favorite=detail(media,'a')[0]
        def favorite_race(value):
            try: return set_favorite(media,version=1,value=value)
            except subprocess.CalledProcessError: return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(favorite_race,[True,False])).count(media),1)
        self.assertEqual(set_favorite(media,version=2,value=False),media)
        self.assertEqual(set_favorite(media,command=favorite_command),media)
        self.assertEqual(favorite(media,'a'),[{'favorited':False,'version':3}])
        self.assertEqual(detail(media,'a')[0],before_favorite)
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.read_media_tags(text,uuid) TO {role};",self.database)
        def tags(media_id,token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(t),'[]') FROM app_internal.read_media_tags(repeat('{token}',64),'{media_id}') t;",self.database))
        tag=str(uuid.uuid4())
        sql(f"INSERT INTO media_library.tags(id,owner_id,value) VALUES ('{tag}','{a}','Synthetic tag'); INSERT INTO media_library.media_tags(media_id,tag_id) VALUES ('{media}','{tag}');",self.database)
        self.assertEqual(tags(media),[])
        self.assertEqual(tags(media,'a'),[{'id':tag,'value':'Synthetic tag'}])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"INSERT INTO media_library.tags(owner_id,value) VALUES ('{a}','Synthetic tag');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"INSERT INTO media_library.tags(owner_id,value) VALUES ('{a}',' ');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM media_library.tags;",self.database)
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.search_media_page(text,text,text,boolean,timestamptz,uuid) TO {role};",self.database)
        def search(query='',tag_filter=None,favorites=False,token='b'):
            tag_sql="NULL" if tag_filter is None else "'"+tag_filter.replace("'","''")+"'"
            escaped=query.replace("'","''")
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.search_media_page(repeat('{token}',64),'{escaped}',{tag_sql},{str(favorites).lower()}) m;",self.database))
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.search_media_uploader_page(text,text,text,boolean,text,uuid,timestamptz,uuid) TO {role};",self.database)
        def by_uploader(uploader,token='b',kind='photo',favorite_only=False):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.search_media_uploader_page(repeat('{token}',64),'Synthetic',NULL,{str(favorite_only).lower()},'{kind}','{uploader}') m;",self.database))
        self.assertEqual(by_uploader(a),[])
        self.assertEqual([m['id'] for m in by_uploader(a,token='a')],[media])
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.list_media_uploaders(text,uuid) TO {role};",self.database)
        def uploaders(token='b',after=None):
            cursor="NULL" if after is None else "'"+after+"'"
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(u),'[]') FROM app_internal.list_media_uploaders(repeat('{token}',64),{cursor}) u;",self.database))
        self.assertEqual(uploaders(),[])
        self.assertEqual(uploaders('a')[0]['id'],a)
        self.assertTrue(uploaders('a')[0]['is_self'])
        self.assertEqual(uploaders('a',a),[])
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.search_media_memory_page(text,text,text,boolean,text,uuid,date,date,timestamptz,uuid) TO {role};",self.database)
        def by_memory(start=None,end=None,token='b'):
            bounds=["NULL" if value is None else "'"+value+"'" for value in [start,end]]
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.search_media_memory_page(repeat('{token}',64),NULL,NULL,false,'photo',NULL,{','.join(bounds)}) m;",self.database))
        self.assertEqual(by_memory('2020-02-29','2020-02-29'),[])
        self.assertEqual([m['id'] for m in by_memory('2020-02-29','2020-02-29','a')],[media])
        self.assertEqual([m['id'] for m in by_memory(None,'2020-02-29','a')],[media])
        self.assertEqual([m['id'] for m in by_memory('2020-02-29',None,'a')],[media])
        self.assertEqual(by_memory('2020-03-01',None,'a'),[])
        self.assertEqual(by_memory(None,'2020-02-28','a'),[])
        self.assertEqual(by_memory('2021-01-01','2020-01-01','a'),[])
        self.assertEqual(by_memory('-infinity',None,'a'),[])
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.search_media_uploaded_page(text,text,text,boolean,text,uuid,date,date,date,date,text,timestamptz,uuid) TO {role};",self.database)
        def by_uploaded(day,zone='America/New_York',token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.search_media_uploaded_page(repeat('{token}',64),NULL,NULL,false,'photo',NULL,NULL,NULL,'{day}','{day}','{zone}') m;",self.database))
        original_created=sql(f"SELECT created_at::text FROM media_library.media WHERE id='{media}';",self.database)
        sql(f"UPDATE media_library.media SET created_at='2024-03-10 04:59:59.999999+00' WHERE id='{media}';",self.database)
        self.assertEqual([m['id'] for m in by_uploaded('2024-03-09')],[media])
        self.assertEqual(by_uploaded('2024-03-10'),[])
        self.assertEqual([m['id'] for m in by_uploaded('2024-03-10','UTC')],[media])
        for instant in ['2024-03-10 05:00:00+00','2024-03-10 06:59:59+00','2024-03-10 07:00:00+00','2024-03-11 03:59:59.999999+00']:
            sql(f"UPDATE media_library.media SET created_at='{instant}' WHERE id='{media}';",self.database)
            self.assertEqual([m['id'] for m in by_uploaded('2024-03-10')],[media])
        self.assertEqual(by_uploaded('2024-03-10',token='b'),[])
        self.assertEqual(by_uploaded('2024-03-10','Invalid/Zone'),[])
        sql(f"UPDATE media_library.media SET created_at='2024-03-11 04:00:00+00' WHERE id='{media}';",self.database)
        self.assertEqual(by_uploaded('2024-03-10'),[])
        sql(f"UPDATE media_library.media SET created_at='{original_created}' WHERE id='{media}';",self.database)
        self.assertEqual(by_uploader(b,token='a'),[])
        self.assertEqual(by_uploader(str(uuid.uuid4()),token='a'),[])
        self.assertEqual(by_uploader(a,token='a',kind='video'),[])
        self.assertEqual(search('Synthetic'),[])
        self.assertEqual([m['id'] for m in search('SYNTHETIC',token='a')],[media])
        self.assertEqual([m['id'] for m in search('description',token='a')],[media])
        self.assertEqual([m['id'] for m in search('tag',token='a')],[media])
        self.assertEqual(search('%',token='a'),[])
        self.assertEqual(search('_',token='a'),[])
        self.assertEqual(search('missing',tag_filter='Synthetic tag',token='a'),[])
        original_binding=preview(media,'a')[0]
        self.assertEqual(original_binding['media_id'],media)
        unsupported=sql("SELECT app_internal.register_media(repeat('a',64),gen_random_uuid(),'Synthetic unsupported','video/mp4','media',gen_random_uuid(),3,repeat('c',64));",self.database)
        self.assertEqual(preview(unsupported,'a'),[])
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{unsupported}';",self.database)
        def gallery(token='b',after=None):
            cursor=f"'{after['created_at']}','{after['id']}'" if after else 'NULL,NULL'
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.list_media_page(repeat('{token}',64),{cursor}) m;",self.database))
        self.assertEqual(gallery(),[])
        self.assertEqual([m['id'] for m in gallery('a')],[media])
        self.assertEqual(set(gallery('a')[0]),{'id','title','mime_type','created_at','byte_size'})
        def duplicates(token='b',digest='a',size=3,after=None):
            cursor=f"'{after}'" if after else 'NULL'
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.find_media_duplicates(repeat('{token}',64),repeat('{digest}',64),{size},{cursor}) m;",self.database))
        self.assertEqual(duplicates(),[])
        self.assertEqual(duplicates('a'),[{'id':media,'title':'Synthetic','mime_type':'image/png'}])
        self.assertEqual(duplicates('a',digest='b'),[])
        self.assertEqual(duplicates('a',size=4),[])
        self.assertEqual(duplicates('a',after=media),[])
        self.assertEqual(share('private'),media)
        self.assertEqual(listing(),[])
        for args in [dict(confirmed='false'),dict(version=0),dict(token='b'),dict(version=2)]:
            with self.assertRaises(subprocess.CalledProcessError): share(**args)
        command=str(uuid.uuid4())
        with ThreadPoolExecutor(max_workers=2) as pool:
            copies=list(pool.map(lambda _: share(command=command),range(2)))
        copy=copies[0]
        self.assertEqual(copies,[copy,copy])
        self.assertNotEqual(copy,media)
        self.assertEqual(favorite(copy),[{'favorited':False,'version':0}])
        self.assertEqual(favorite(copy,'a'),[{'favorited':False,'version':0}])
        self.assertEqual(set_favorite(copy,token='b'),copy)
        self.assertEqual(favorite(copy),[{'favorited':True,'version':1}])
        self.assertEqual(favorite(copy,'a'),[{'favorited':False,'version':0}])
        self.assertEqual(tags(copy),[{'id':tag,'value':'Synthetic tag'}])
        sql(f"DELETE FROM media_library.media_tags WHERE media_id='{media}';",self.database)
        self.assertEqual(tags(media,'a'),[])
        self.assertEqual(tags(copy),[{'id':tag,'value':'Synthetic tag'}])
        self.assertEqual([m['id'] for m in search('tag',tag_filter='Synthetic tag',favorites=True)],[copy])
        self.assertEqual([m['id'] for m in by_uploader(a,favorite_only=True)],[copy])
        self.assertEqual(by_uploader(b,favorite_only=True),[])
        self.assertEqual(uploaders(),[{'id':a,'is_self':False,'display_name':None}])
        name_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.profiles(user_id,display_name) VALUES ('{a}','Synthetic uploader') ON CONFLICT(user_id) DO UPDATE SET display_name=excluded.display_name; INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{name_grant}','{a}','display_name','{b}','{space}');",self.database)
        self.assertEqual(uploaders(),[{'id':a,'is_self':False,'display_name':'Synthetic uploader'}])
        sql(f"UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp() WHERE id='{name_grant}';",self.database)
        self.assertEqual(uploaders(),[{'id':a,'is_self':False,'display_name':None}])
        self.assertEqual(search('tag',tag_filter='other',favorites=True),[])
        self.assertEqual(search('tag',tag_filter='Synthetic tag',favorites=True,token='a'),[])
        self.assertEqual([m['id'] for m in search('tag',token='a')],[copy])
        copied_detail=detail(copy)[0]
        self.assertEqual(copied_detail['description'],'Synthetic description')
        self.assertEqual(copied_detail['version'],2)
        self.assertEqual(memory_date(copy),[{'memory_date':'2020-02-29'}])
        sql(f"UPDATE media_library.media SET memory_date='2021-01-01' WHERE id='{media}';",self.database)
        self.assertEqual(memory_date(copy),[{'memory_date':'2020-02-29'}])
        sql(f"UPDATE media_library.media SET description='Changed source only' WHERE id='{media}';",self.database)
        self.assertEqual(detail(copy)[0],copied_detail)
        self.assertEqual(memory_date(copy),[{'memory_date':'2020-02-29'}])
        self.assertEqual(detail(media,'a')[0]['description'],'Changed source only')
        self.assertEqual([m['id'] for m in by_memory('2020-02-29','2020-02-29')],[copy])
        self.assertEqual([m['id'] for m in by_memory('2021-01-01','2021-01-01','a')],[media])
        self.assertEqual([m['id'] for m in listing()],[copy])
        self.assertEqual([m['id'] for m in duplicates()],[copy])
        self.assertEqual([m['id'] for m in gallery()],[copy])
        self.assertEqual(preview(copy)[0],{**original_binding,'media_id':copy})
        self.assertEqual(detail(copy)[0],copied_detail)
        self.assertEqual(memory_date(copy),[{'memory_date':'2020-02-29'}])
        self.assertEqual(detail(media),[])
        self.assertEqual(preview(media),[])
        self.assertEqual(sql(f"SELECT source_media_id FROM media_library.media_copy_sources WHERE copy_id='{copy}';",self.database),media)
        self.assertEqual(sql(f"SELECT owner_id FROM account_platform.resources WHERE id='{copy}';",self.database),a)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_readable_binary(repeat('b',64),'{copy}');",self.database),'1')
        share('share_existing')
        self.assertEqual({m['id'] for m in listing()},{media,copy})
        self.assertEqual({m['id'] for m in duplicates()},{media,copy})
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND revoked_at IS NULL; UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        self.assertEqual([m['id'] for m in listing()],[copy])
        self.assertEqual([m['id'] for m in duplicates()],[copy])
        self.assertEqual([m['id'] for m in gallery()],[copy])
        self.assertEqual(preview(copy)[0],{**original_binding,'media_id':copy})
        self.assertEqual(detail(copy)[0],copied_detail)
        self.assertEqual(memory_date(copy),[{'memory_date':'2020-02-29'}])
        self.assertEqual(detail(media),[])
        self.assertEqual(preview(media),[])
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_readable_binary(repeat('b',64),'{copy}');",self.database),'1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{copy}' AND revoked_at IS NULL;",self.database)
        self.assertEqual(listing(),[])
        self.assertEqual(duplicates(),[])
        self.assertEqual(gallery(),[])
        self.assertEqual(preview(copy),[])
        self.assertEqual(detail(copy),[])
        self.assertEqual(memory_date(copy),[])
        self.assertEqual(tags(copy),[])
        self.assertEqual(search('tag',tag_filter='Synthetic tag'),[])
        self.assertEqual(by_uploader(a),[])
        self.assertEqual(uploaders(),[])
        self.assertEqual(by_memory('2020-02-29','2020-02-29'),[])
        self.assertEqual(favorite(copy),[])
        with self.assertRaises(subprocess.CalledProcessError): set_favorite(copy,version=1,token='b',value=False)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_readable_binary(repeat('b',64),'{copy}');",self.database),'0')
        sql("SELECT app_internal.register_media(repeat('a',64),gen_random_uuid(),'Synthetic','image/png','media',gen_random_uuid(),3,repeat('a',64)) FROM generate_series(1,52);",self.database)
        page1=duplicates('a'); page2=duplicates('a',after=page1[-1]['id'])
        self.assertEqual(len(page1),51)
        self.assertEqual(len(page2),2)
        self.assertEqual(len({m['id'] for m in page1+page2}),53)
        sql("UPDATE media_library.media SET created_at=statement_timestamp();",self.database)
        self.assertEqual([m['id'] for m in by_memory('0001-01-01','9999-12-31','a')],[copy])
        gallery1=gallery('a');gallery2=gallery('a',gallery1[-1])
        self.assertEqual(len(gallery1),51);self.assertEqual(len(gallery2),2)
        self.assertEqual({m['id'] for m in gallery1+gallery2},{m['id'] for m in page1+page2})
        self.assertEqual(len({m['id'] for m in gallery1+gallery2}),53)
        self.assertEqual(gallery('a',gallery2[-1]),[])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"UPDATE media_library.media_copy_sources SET source_media_id='{copy}' WHERE copy_id='{copy}';",self.database)
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): share(command=command)
        self.assertEqual(duplicates('a'),[])
        self.assertEqual(gallery('a'),[])
        self.assertEqual(preview(copy,'a'),[])
        self.assertEqual(detail(copy,'a'),[])
        self.assertEqual(memory_date(copy,'a'),[])
        self.assertEqual(tags(copy,'a'),[])
        self.assertEqual(search('tag',token='a'),[])
        self.assertEqual(by_uploader(a,token='a'),[])
        self.assertEqual(uploaders('a'),[])
        self.assertEqual(favorite(copy,'a'),[])
        with self.assertRaises(subprocess.CalledProcessError): set_favorite(media,command=favorite_command)


    def test_expired_export_cleanup_boundaries(self):
        migrate(database=self.database)
        seed(self.database)
        actor='10000000-0000-4000-8000-000000000001'
        before=sql('SELECT json_agg(p) FROM account_platform.profiles p;',self.database)
        sql(f"INSERT INTO account_platform.account_export_artifacts(account_id,section,payload,created_at,expires_at) SELECT '{actor}','m10.account_profile_preferences',convert_to('expired','UTF8'),now()-interval '2 hours',now()-interval '1 hour' FROM generate_series(1,7); INSERT INTO account_platform.account_export_artifacts(account_id,section,payload) VALUES ('{actor}','m10.account_profile_preferences',convert_to('live','UTF8'));",self.database)
        sql(f"INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref) SELECT '{actor}',gen_random_uuid(),'M10','account.export.create',repeat('a',64),id FROM account_platform.account_export_artifacts WHERE expires_at<now();",self.database)
        history=sql('SELECT json_agg(r ORDER BY result_ref) FROM app_internal.command_receipts r;',self.database)
        role='cleanup_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f'SET ROLE {role}; SELECT app_internal.purge_expired_account_export_artifacts(100);',self.database)
        for invalid in ['NULL','0','1001','-1']:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f'SELECT app_internal.purge_expired_account_export_artifacts({invalid});',self.database)
        self.assertEqual(sql('BEGIN; SELECT app_internal.purge_expired_account_export_artifacts(2); ROLLBACK;',self.database),'2')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.account_export_artifacts;',self.database),'8')
        sql(f'GRANT EXECUTE ON FUNCTION app_internal.purge_expired_account_export_artifacts(integer) TO {role};',self.database)
        def purge():
            return int(sql(f'SET ROLE {role}; SELECT app_internal.purge_expired_account_export_artifacts(2);',self.database))
        with ThreadPoolExecutor(max_workers=4) as pool:
            counts=list(pool.map(lambda _: purge(),range(4)))
        self.assertEqual(sum(counts),7)
        self.assertTrue(all(0<=count<=2 for count in counts))
        self.assertEqual(purge(),0)
        self.assertEqual(sql('SELECT json_agg(r ORDER BY result_ref) FROM app_internal.command_receipts r;',self.database),history)
        self.assertEqual(sql("SELECT convert_from(payload,'UTF8') FROM account_platform.account_export_artifacts;",self.database),'live')
        self.assertEqual(sql('SELECT json_agg(p) FROM account_platform.profiles p;',self.database),before)

    def test_account_export_artifact_retry_bytes_and_access(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');", self.database)
        role='artifact_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_account_export_artifact(text,uuid),app_internal.read_account_export_artifact(text,uuid) TO {role};", self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def create(rollback=False):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.create_account_export_artifact(repeat('a',64),'{command}'); {'ROLLBACK' if rollback else 'COMMIT'};",self.database)
        create(rollback=True)
        self.assertEqual(sql("SELECT count(*) FROM account_platform.account_export_artifacts;",self.database),'0')
        with ThreadPoolExecutor(max_workers=2) as pool:
            identifiers=list(pool.map(lambda _: create(),range(2)))
        self.assertEqual(identifiers[0],identifiers[1])
        artifact=identifiers[0]
        def read(token='a',identifier=artifact):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(json_build_object('bytes',encode(payload,'hex'),'sha256',sha256)),'[]') FROM app_internal.read_account_export_artifact(repeat('{token}',64),'{identifier}');",self.database))
        result=read()[0]
        payload=bytes.fromhex(result['bytes'])
        self.assertEqual(hashlib.sha256(payload).hexdigest(),result['sha256'])
        self.assertEqual(json.loads(payload)['account_id'],a)
        self.assertEqual(json.loads(payload)['section'],'m10.account_profile_preferences')
        self.assertEqual(read('b'),[])
        self.assertEqual(read('c'),[])
        self.assertEqual(read(identifier=str(uuid.uuid4())),[])
        for statement in [f"UPDATE account_platform.account_export_artifacts SET payload=convert_to('changed','UTF8') WHERE id='{artifact}'", f"UPDATE account_platform.account_export_artifacts SET account_id='{b}' WHERE id='{artifact}'"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        sql(f"UPDATE account_platform.profiles SET bio='new profile version' WHERE user_id='{a}';",self.database)
        self.assertEqual(create(),artifact)
        self.assertEqual(read()[0],result)
        expired=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.account_export_artifacts(id,account_id,section,payload,created_at,expires_at) VALUES ('{expired}','{a}','m10.account_profile_preferences',convert_to('expired','UTF8'),now()-interval '2 hours',now()-interval '1 hour');",self.database)
        self.assertEqual(read(identifier=expired),[])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM account_platform.account_export_artifacts;",self.database)
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table};",self.database),'1')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        self.assertEqual(read(),[])
        with self.assertRaises(subprocess.CalledProcessError): create()
        self.assertEqual(sql("SELECT count(*) FROM account_platform.export_jobs;",self.database),'0')

    def test_account_export_section_live_owner_allowlist(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');", self.database)
        sql(f"UPDATE account_platform.profiles SET display_name='Synthetic A',nickname='A only',birthday='2000-02-29',bio='Private A' WHERE user_id='{a}'; UPDATE account_platform.profiles SET bio='Private B sentinel' WHERE user_id='{b}'; INSERT INTO account_platform.personal_preferences(user_id,theme,font_scale) VALUES ('{a}','dark',1.25);", self.database)
        role='export_section_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role};", self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT app_internal.export_my_account_section(repeat('{token}',64));",self.database))
        with self.assertRaises(subprocess.CalledProcessError): read()
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.export_my_account_section(text) TO {role};",self.database)
        section=read()
        self.assertEqual(set(section),{'schema_version','section','account_id','profile','personal_preferences'})
        self.assertEqual(section['account_id'],a)
        self.assertEqual(section['section'],'m10.account_profile_preferences')
        self.assertEqual(section['schema_version'],1)
        self.assertEqual(section['profile'],{'display_name':'Synthetic A','nickname':'A only','birthday':'2000-02-29','bio':'Private A','version':'2'})
        self.assertEqual(set(section['personal_preferences']),{'theme','language','timezone','date_format','hour_cycle','reduced_motion','font_scale','version'})
        self.assertEqual(section['personal_preferences']['font_scale'],'1.25')
        self.assertNotIn('Private B sentinel',json.dumps(section))
        self.assertEqual(read('b')['profile']['bio'],'Private B sentinel')
        self.assertIsNone(read('b')['personal_preferences'])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM account_platform.profiles;",self.database)
        with self.assertRaises(subprocess.CalledProcessError): read('c')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): read()
        # A historical session must still satisfy expires_at > created_at.
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,created_at,expires_at) VALUES ('{uuid.uuid4()}','{b}',repeat('d',64),now()-interval '2 hours',now()-interval '1 hour');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): read('d')
        self.assertEqual(read('b')['account_id'],b)
        self.assertEqual(sql("SELECT count(*) FROM account_platform.export_jobs;",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.command_receipts;",self.database),'0')

    def test_unimplemented_jobs_cannot_report_completion(self):
        # Apply the historical migrations first to reproduce the false-success rows.
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory)
            for source in sorted((ROOT / 'db' / 'migrations').glob('*.sql')):
                if source.name < '0079':
                    (target / source.name).write_bytes(source.read_bytes())
            migrate(directory=target, database=self.database)
        # This fixture runs against 0078, before the domain schema rename.
        actor = '10000000-0000-4000-8000-000000000001'
        sql(f"""INSERT INTO m10.accounts(id) VALUES ('{actor}');
            UPDATE m10.accounts SET state='active' WHERE id='{actor}';
            INSERT INTO m10.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{actor}',repeat('a',64),now()+interval '1 hour');""",
            self.database)
        export = sql(f"SELECT app_internal.create_export_job(repeat('a',64),'{uuid.uuid4()}','personal');", self.database)
        backup = sql(f"SELECT app_internal.create_backup_job(repeat('a',64),'{uuid.uuid4()}','personal');", self.database)
        restore = sql(f"SELECT app_internal.create_restore_job(repeat('a',64),'{uuid.uuid4()}','full_system','{backup}');", self.database)
        migrate(database=self.database)
        for table, identifier in [('export_jobs',export),('backup_jobs',backup),('restore_jobs',restore)]:
            self.assertEqual(sql(f"SELECT status||':'||(result_ref IS NULL)::text||':'||(completed_at IS NULL)::text FROM account_platform.{table} WHERE id='{identifier}';", self.database), 'failed:true:true')
        before = sql("SELECT count(*) FROM app_internal.command_receipts;", self.database)
        role = 'jobs_probe_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_export_job(text,uuid,text),app_internal.create_backup_job(text,uuid,text),app_internal.create_restore_job(text,uuid,text,uuid) TO {role};", self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        for function in ['create_export_job','create_backup_job','create_restore_job']:
            extra = f",'{backup}'" if function == 'create_restore_job' else ''
            with self.assertRaises(subprocess.CalledProcessError) as failure:
                sql(f"SET ROLE {role}; SELECT app_internal.{function}(repeat('a',64),'{uuid.uuid4()}','personal'{extra});", self.database)
            self.assertIn('not implemented', failure.exception.stderr)
        self.assertEqual(sql("SELECT count(*) FROM app_internal.command_receipts;", self.database), before)


    def test_personal_preference_commands_session_isolation_and_retry(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b'),(a,'c')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='preference_commands_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_personal_preferences(text),app_internal.update_personal_preferences(text,uuid,bigint,text,text,text,text,text,text,numeric) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='a'):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(p),'[]') FROM app_internal.read_personal_preferences(repeat('{token}',64)) p; COMMIT;",self.database))
        def update(token='a',version=0,theme='dark',command=None,scale='1.5',rollback=False):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.update_personal_preferences(repeat('{token}',64),'{command or uuid.uuid4()}',{version},'{theme}','vi-VN','UTC','yyyy-MM-dd','h12','reduce',{scale}); {'ROLLBACK' if rollback else 'COMMIT'};",self.database)
        initial=read()
        self.assertEqual(initial[0]['version'],0)
        self.assertEqual(read('b'),initial)
        self.assertEqual(read('d'),[])
        update(rollback=True)
        self.assertEqual(read(),initial)
        command=str(uuid.uuid4())
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _: update(command=command),range(2))),[a,a])
        self.assertEqual(update(command=command,scale='1.50'),a)
        self.assertEqual(read('c')[0]['version'],1)
        self.assertEqual(read('b'),initial)
        for args in [dict(command=command,theme='light'),dict(version=0),dict(token='d'),dict(version=1,scale='1.555'),dict(version=1,theme='invalid')]:
            with self.assertRaises(subprocess.CalledProcessError): update(**args)
        def compete(token):
            try: update(token=token,version=1); return True
            except subprocess.CalledProcessError: return False
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sum(pool.map(compete,['a','c'])),1)
        self.assertEqual(read()[0]['version'],2)
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};',self.database),'2')
        update(token='b')
        self.assertEqual(read()[0]['version'],2)
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        self.assertEqual(read(),[])
        with self.assertRaises(subprocess.CalledProcessError): update(command=command)
        self.assertEqual(read('b')[0]['version'],1)

    def test_personal_preferences_constraints_identity_and_isolation(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        before=sql('SELECT json_agg(p ORDER BY user_id) FROM account_platform.profiles p;',self.database)
        sql(f"INSERT INTO account_platform.personal_preferences(user_id,version) VALUES ('{a}',99),('{b}',99);",self.database)
        def read(actor):
            return json.loads(sql(f"SELECT row_to_json(p) FROM account_platform.personal_preferences p WHERE user_id='{actor}';",self.database))
        initial=read(a)
        self.assertEqual(initial['version'],1)
        self.assertEqual(initial['theme'],'system')
        self.assertEqual(initial['language'],'vi-VN')
        self.assertEqual(initial['timezone'],'Asia/Ho_Chi_Minh')
        other=read(b)
        sql(f"UPDATE account_platform.personal_preferences SET theme='dark',timezone='America/New_York',date_format='yyyy-MM-dd',hour_cycle='h12',reduced_motion='reduce',font_scale=1.5,version=100 WHERE user_id='{a}';",self.database)
        self.assertEqual(read(a)['version'],2)
        self.assertEqual(read(a)['font_scale'],1.5)
        self.assertEqual(read(b),other)
        for field,value in [('theme',"'invalid'"),('language',"'unknown'"),('timezone',"'EST'"),('timezone',"'Not/AZone'"),('timezone',"'posix/UTC'"),('date_format',"'invalid'"),('hour_cycle',"'h25'"),('reduced_motion',"'force-animation'"),('font_scale','0.9'),('font_scale','2.1'),('user_id',f"'{uuid.uuid4()}'")]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"UPDATE account_platform.personal_preferences SET {field}={value} WHERE user_id='{a}';",self.database)
        sql(f"BEGIN; UPDATE account_platform.personal_preferences SET theme='light' WHERE user_id='{a}'; ROLLBACK;",self.database)
        self.assertEqual(read(a)['theme'],'dark')
        self.assertEqual(read(a)['version'],2)
        sql(f"UPDATE account_platform.personal_preferences SET timezone='UTC',font_scale=2 WHERE user_id='{a}';",self.database)
        self.assertEqual(read(a)['version'],3)
        self.assertEqual(sql('SELECT json_agg(p ORDER BY user_id) FROM account_platform.profiles p;',self.database),before)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        role='preferences_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.personal_preferences TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.personal_preferences; COMMIT;',self.database),'0')

    def test_partner_profile_projects_exact_fields_and_live_source_rights(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        sql(f"UPDATE account_platform.profiles SET nickname='Synthetic nickname',birthday='2000-02-29',bio='Synthetic private bio' WHERE user_id='{a}';",self.database)
        role='profile_read_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_partner_profile(text,uuid),app_internal.list_my_profile_field_grants(text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='b',target=space):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.read_partner_profile(repeat('{token}',64),'{target}'); COMMIT;",self.database))
        def listing(token):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(g),'[]') FROM app_internal.list_my_profile_field_grants(repeat('{token}',64)) g; COMMIT;",self.database))
        self.assertEqual(read(),{})
        for field in ['nickname','birthday','avatar_ref']:
            sql(f"INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{uuid.uuid4()}','{a}','{field}','{b}','{space}');",self.database)
        expected={'nickname':'Synthetic nickname','birthday':'2000-02-29'}
        self.assertEqual(read(),expected)
        self.assertEqual(read('a'),{})
        self.assertEqual(read('c'),{})
        self.assertEqual(read(target=str(uuid.uuid4())),{})
        self.assertEqual(len(listing('a')),3)
        self.assertEqual(listing('b'),[])
        self.assertEqual(listing('c'),[])
        media,source_grant=str(uuid.uuid4()),str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{media}','M02','media','{a}'); UPDATE account_platform.profiles SET avatar_ref='{media}' WHERE user_id='{a}';",self.database)
        self.assertEqual(read(),expected)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{source_grant}','{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(read(),dict(expected,avatar_ref=media))
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{source_grant}';",self.database)
        self.assertEqual(read(),expected)
        sql("UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp() WHERE field='birthday';",self.database)
        self.assertEqual(read(),{'nickname':'Synthetic nickname'})
        sql(f"UPDATE account_platform.profiles SET nickname=NULL WHERE user_id='{a}';",self.database)
        self.assertEqual(read(),{'nickname':None})
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{b}';",self.database)
        self.assertEqual(read(),{})
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{b}',repeat('d',64),now()+interval '1 hour');",self.database)
        self.assertEqual(read('d'),{'nickname':None})
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        self.assertEqual(read('d'),{})  # No processing window authorizes this fixture.
        visible=json.loads(sql(f"BEGIN; INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{a}'); SET LOCAL ROLE {role}; SELECT app_internal.read_partner_profile(repeat('d',64),'{space}'); ROLLBACK;",self.database))
        self.assertEqual(visible,{'nickname':None})
        sql(f"INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{space}','{a}',clock_timestamp()-interval '31 days');",self.database)
        self.assertEqual(read('d'),{})
        self.assertEqual(len(listing('a')),3)  # Owner can still inspect/revoke history.

    def test_profile_field_revoke_owner_atomicity_and_frozen_space(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        grants=[str(uuid.uuid4()),str(uuid.uuid4())]
        for i,field in enumerate(['birthday','bio']):
            sql(f"INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{grants[i]}','{a}','{field}','{b}','{space}');",self.database)
        role='profile_revoke_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.revoke_profile_field_grant(text,uuid,uuid,uuid,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def revoke(token='a',cmd=command,profile=a,target=grants[0],version=1,confirmed='true',ending='COMMIT'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.revoke_profile_field_grant(repeat('{token}',64),'{cmd}','{profile}','{target}',{version},{confirmed}); {ending};",self.database)
        for args in [dict(token='b'),dict(token='c'),dict(profile=b),dict(target=str(uuid.uuid4())),dict(version=2),dict(confirmed='false'),dict(confirmed='NULL')]:
            with self.assertRaises(subprocess.CalledProcessError): revoke(**args)
        revoke(ending='ROLLBACK')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'2')
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _:revoke(),range(2))),[grants[0],grants[0]])
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): revoke(target=grants[1])
        with self.assertRaises(subprocess.CalledProcessError): revoke(cmd=str(uuid.uuid4()),version=2)
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        second=str(uuid.uuid4())
        self.assertEqual(revoke(cmd=second,target=grants[1],version=2),grants[1])
        self.assertEqual(revoke(),grants[0])
        self.assertEqual(sql(f"SELECT version FROM account_platform.profiles WHERE user_id='{a}';",self.database),'3')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'0')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): revoke()

    def test_profile_field_issue_confirmation_concurrency_and_lifecycle(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='profile_issue_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.issue_profile_field_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def issue(token='a',cmd=command,profile=a,recipient=b,field='birthday',version=1,confirmed='true',target_space=space,ending='COMMIT'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.issue_profile_field_grant(repeat('{token}',64),'{cmd}','{profile}','{target_space}','{recipient}','{field}',{version},{confirmed}); {ending};",self.database)
        for args in [dict(confirmed='false'),dict(confirmed='NULL'),dict(token='c'),dict(token='b'),dict(profile=b),dict(recipient=a),dict(recipient=str(uuid.uuid4())),dict(field='email'),dict(target_space=str(uuid.uuid4())),dict(version=2)]:
            with self.assertRaises(subprocess.CalledProcessError): issue(**args)
        issue(ending='ROLLBACK')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        with ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda _:issue(),range(2)))
        self.assertEqual(results[0],results[1])
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT version FROM account_platform.profiles WHERE user_id='{a}';",self.database),'2')
        with self.assertRaises(subprocess.CalledProcessError): issue(field='bio')
        with self.assertRaises(subprocess.CalledProcessError): issue(cmd=str(uuid.uuid4()))
        sql('UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp();',self.database)
        self.assertEqual(issue(),results[0])
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'0')
        new_grant=issue(cmd=str(uuid.uuid4()),version=2)
        self.assertNotEqual(new_grant,results[0])
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): issue()
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): issue(token='b',profile=b,recipient=a,cmd=str(uuid.uuid4()))

    def test_couple_profile_reads_history_and_disconnect_window(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        outsider=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active'); INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');",self.database)
        role='couple_read_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_couple_profile(text,uuid),app_internal.read_couple_profile_history(text,uuid,bigint) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='a',history=False,before='NULL',target=space):
            call=f"app_internal.read_couple_profile_history(repeat('{token}',64),'{target}',{before})" if history else f"app_internal.read_couple_profile(repeat('{token}',64),'{target}')"
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(r),'[]') FROM {call} r; COMMIT;",self.database))
        self.assertEqual(read(),[dict(space_id=space,title=None,accent=None,version=0,updated_by=None,updated_at=None)])
        self.assertEqual(read(history=True),[])
        sql(f"INSERT INTO account_platform.couple_profiles(space_id,title,updated_by) VALUES ('{space}','Synthetic first title','{a}');",self.database)
        sql(f"DO $test$ BEGIN FOR i IN 2..52 LOOP UPDATE account_platform.couple_profiles SET title='Synthetic title '||i,updated_by='{b}' WHERE space_id='{space}'; END LOOP; END $test$;",self.database)
        self.assertEqual(read(),read('b'))
        self.assertEqual(read()[0]['version'],52)
        self.assertEqual(read()[0]['updated_by'],b)
        page=read(history=True)
        self.assertEqual([r['version'] for r in page],list(range(52,2,-1)))
        older=read('b',history=True,before=page[-1]['version'])
        self.assertEqual([r['version'] for r in older],[2,1])
        self.assertEqual(older[-1]['actor_id'],a)
        self.assertEqual(older[-1]['title'],'Synthetic first title')
        for history in [False,True]:
            self.assertEqual(read('c',history=history),[])  # Valid outsider session.
            self.assertEqual(read('d',history=history),[])
            self.assertEqual(read(history=history,target=str(uuid.uuid4())),[])
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        self.assertEqual(read(),[])
        self.assertEqual(read(history=True),[])
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        self.assertEqual(read('b'),[])
        visible=json.loads(sql(f"BEGIN; INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{b}'); SET LOCAL ROLE {role}; SELECT json_agg(r) FROM app_internal.read_couple_profile_history(repeat('b',64),'{space}',3) r; ROLLBACK;",self.database))
        self.assertEqual([r['version'] for r in visible],[2,1])
        sql(f"INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{space}','{b}',clock_timestamp()-interval '31 days');",self.database)
        self.assertEqual(read('b'),[])
        self.assertEqual(read('b',history=True),[])

    def test_couple_profile_command_concurrency_and_lifecycle(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='couple_update_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.update_couple_profile(text,uuid,uuid,bigint,text,text) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def update(token='a',version=0,title='Synthetic title',accent='#1a2b3c',command=None,target=space,rollback=False):
            accent_sql='NULL' if accent is None else chr(39)+accent+chr(39)
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.update_couple_profile(repeat('{token}',64),'{command or uuid.uuid4()}','{target}',{version},{'NULL' if title is None else chr(39)+title+chr(39)},{accent_sql}); {'ROLLBACK' if rollback else 'COMMIT'};",self.database)
        for args in [dict(token='c'),dict(target=str(uuid.uuid4())),dict(version=-1),dict(title=' '),dict(title='x'*121),dict(accent='purple'),dict(accent='#12345')]:
            with self.assertRaises(subprocess.CalledProcessError): update(**args)
        update(rollback=True)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profiles;',self.database),'0')
        command=str(uuid.uuid4())
        with ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda _: update(command=command),range(2)))
        self.assertEqual(results,[space,space])
        with self.assertRaises(subprocess.CalledProcessError): update(command=command,title='Changed replay')
        def competing(token):
            try:
                update(token=token,version=1,title='Edit by '+token)
                return token
            except subprocess.CalledProcessError:
                return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            winners=[x for x in pool.map(competing,['a','b']) if x]
        self.assertEqual(len(winners),1)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'2')
        self.assertEqual(sql('SELECT title FROM account_platform.couple_profiles;',self.database),'Edit by '+winners[0])
        self.assertEqual(sql('SELECT accent FROM account_platform.couple_profiles;',self.database),'#1a2b3c')
        update(token='b',version=2,title=None)
        self.assertEqual(sql('SELECT updated_by FROM account_platform.couple_profiles;',self.database),b)
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};',self.database),'3')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'3')
        self.assertEqual(update(command=command),space)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'3')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(command=command)
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(token='b',version=3)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'3')

    def test_couple_profile_revision_history_identity_and_privacy(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        sql(f"INSERT INTO account_platform.couple_profiles(space_id,title,updated_by,version) VALUES ('{space}','Synthetic shared title','{a}',99);",self.database)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'1')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'1')
        sql(f"BEGIN; UPDATE account_platform.couple_profiles SET title='Rolled back title',updated_by='{b}'; ROLLBACK;",self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'1')
        sql(f"UPDATE account_platform.couple_profiles SET title='Synthetic second title',updated_by='{b}',version=99;",self.database)
        rows=json.loads(sql('SELECT json_agg(r ORDER BY version) FROM (SELECT version,title,actor_id FROM account_platform.couple_profile_revisions) r;',self.database))
        self.assertEqual(rows,[{'version':1,'title':'Synthetic shared title','actor_id':a},{'version':2,'title':'Synthetic second title','actor_id':b}])
        for statement in ["UPDATE account_platform.couple_profiles SET title=' '","UPDATE account_platform.couple_profiles SET title=repeat('x',121)",f"UPDATE account_platform.couple_profiles SET updated_by='{uuid.uuid4()}'",f"UPDATE account_platform.couple_profiles SET space_id='{uuid.uuid4()}'",'DELETE FROM account_platform.couple_profiles',"UPDATE account_platform.couple_profile_revisions SET title='tampered'",'DELETE FROM account_platform.couple_profile_revisions']:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        role='couple_profile_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.couple_profiles,account_platform.couple_profile_revisions TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        for table in ['couple_profiles','couple_profile_revisions']:
            self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.{table}; COMMIT;',self.database),'0')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql('UPDATE account_platform.couple_profiles SET title=NULL;',self.database)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'3')

    def test_profile_field_grant_binding_and_irreversible_revocation(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        def insert(field='birthday',recipient=b,space_id=space,grant_id=None):
            return sql(f"INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{grant_id or uuid.uuid4()}','{a}','{field}','{recipient}','{space_id}');",self.database)
        for args in [dict(field='email'),dict(field='*'),dict(recipient=a),dict(recipient=str(uuid.uuid4())),dict(space_id=str(uuid.uuid4()))]:
            with self.assertRaises(subprocess.CalledProcessError): insert(**args)
        insert(grant_id=grant)
        with self.assertRaises(subprocess.CalledProcessError): insert()
        for statement in ["UPDATE account_platform.profile_field_grants SET field='bio'",f"UPDATE account_platform.profile_field_grants SET profile_id='{b}'",'DELETE FROM account_platform.profile_field_grants']:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        role='profile_grant_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.profile_field_grants TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.profile_field_grants; COMMIT;',self.database),'0')
        sql('UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp();',self.database)
        for statement in ['UPDATE account_platform.profile_field_grants SET revoked_at=NULL','UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp()']:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        insert()  # New explicit grant is a new identity, never resurrection.
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'2')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'1')

    def test_own_profile_private_update_conflict_replay_and_atomicity(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='profile_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_my_profile(text),app_internal.update_my_profile(text,uuid,bigint,text,text,date,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(row_to_json(p)),'[]'::json) FROM app_internal.read_my_profile(repeat('{token}',64)) p; COMMIT;",self.database))
        command=str(uuid.uuid4())
        def update(token='a',cmd=command,version=1,name="'Synthetic name'",nickname="'Synthetic nickname'",birthday="'2000-02-29'",bio="'Synthetic private bio'",ending='COMMIT'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.update_my_profile(repeat('{token}',64),'{cmd}',{version},{name},{nickname},{birthday}::date,{bio}); {ending};",self.database)
        self.assertEqual(read('a')[0]['user_id'],a)
        self.assertEqual(read('b')[0]['user_id'],b)
        self.assertIsNone(read('b')[0]['bio'])
        self.assertEqual(read('c'),[])
        for args in [dict(token='c'),dict(name="''"),dict(name="E'\\t'"),dict(birthday="'infinity'"),dict(birthday="'2001-02-29'"),dict(nickname="repeat('x',121)"),dict(bio="repeat('x',4001)"),dict(version=2)]:
            with self.assertRaises(subprocess.CalledProcessError): update(**args)
        update(ending='ROLLBACK')
        self.assertEqual(read('a')[0]['version'],1)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}';",self.database),'0')
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _:update(),range(2))),[a,a])
        self.assertEqual(read('a')[0],{'user_id':a,'display_name':'Synthetic name','nickname':'Synthetic nickname','birthday':'2000-02-29','bio':'Synthetic private bio','avatar_ref':None,'version':2})
        self.assertIsNone(read('b')[0]['bio'])
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): update(name="'changed replay'")
        with self.assertRaises(subprocess.CalledProcessError): update(cmd=str(uuid.uuid4()))
        def competing(_):
            try: return update(cmd=str(uuid.uuid4()),version=2,name="'Next name'",nickname='NULL',birthday='NULL',bio='NULL')
            except subprocess.CalledProcessError: return 'conflict'
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertCountEqual(list(pool.map(competing,range(2))),[a,'conflict'])
        self.assertEqual(read('a')[0]['version'],3)
        self.assertIsNone(read('a')[0]['bio'])
        self.assertEqual(update(),a)  # Replay old receipt never overwrites later profile.
        self.assertEqual(read('a')[0]['display_name'],'Next name')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"UPDATE account_platform.profiles SET user_id='{uuid.uuid4()}' WHERE user_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT * FROM account_platform.profiles; COMMIT;',self.database)
        sql("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('a',64);",self.database)
        self.assertEqual(read('a'),[])
        with self.assertRaises(subprocess.CalledProcessError): update()
        self.assertEqual(read('b')[0]['user_id'],b)

    def test_object_registry_private_default_and_immutable_identity(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        resource=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{resource}','M01','diary','{a}');",self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.resource_grants;',self.database),'0')
        self.assertEqual(sql('SELECT access_mode FROM account_platform.resources;',self.database),'standard')
        for statement in [f"UPDATE account_platform.resources SET owner_id='{b}';", "UPDATE account_platform.resources SET module='M02';", "UPDATE account_platform.resources SET kind='media';", f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{resource}','{b}','{a}','{uuid.uuid4()}','viewer');"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        sql("UPDATE account_platform.resources SET access_mode='conditional';",self.database)
        self.assertEqual(sql('SELECT version FROM account_platform.resources;',self.database),'2')
        invitation,space,grant=str(uuid.uuid4()),str(uuid.uuid4()),str(uuid.uuid4())
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{resource}','{a}','{b}','{space}','viewer');
COMMIT;""",self.database)
        for statement in ["UPDATE account_platform.resource_grants SET role='editor';","DELETE FROM account_platform.resource_grants;",f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{resource}','{a}','{b}','{space}','editor');"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        sql('UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp();',self.database)
        with self.assertRaises(subprocess.CalledProcessError): sql('UPDATE account_platform.resource_grants SET revoked_at=NULL;',self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{resource}','{a}','{b}','{space}','editor');",self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.resource_grants;',self.database),'2')
        child=str(uuid.uuid4())
        sql(f"UPDATE account_platform.accounts SET state='active'; INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{child}','M02','media','{a}');",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        def read(token,key=resource):
            return sql(f"SELECT app_internal.can_read_resource(repeat('{token}',64),'{key}');",self.database)
        inspector_role='inspector_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {inspector_role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {inspector_role}; GRANT EXECUTE ON FUNCTION app_internal.inspect_resource_access(text,uuid) TO {inspector_role};',self.database)
        def inspect(token,key=resource):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {inspector_role}; SELECT coalesce(json_agg(row_to_json(x)),'[]'::json) FROM app_internal.inspect_resource_access(repeat('{token}',64),'{key}') x; COMMIT;",self.database))
        self.addCleanup(lambda: sql(f'DROP ROLE {inspector_role};'))
        sql(f'GRANT EXECUTE ON FUNCTION app_internal.resource_sharing_options(text,uuid) TO {inspector_role};',self.database)
        def options(token,key=resource):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {inspector_role}; SELECT coalesce(json_agg(row_to_json(x)),'[]'::json) FROM app_internal.resource_sharing_options(repeat('{token}',64),'{key}') x; COMMIT;",self.database))
        self.assertEqual(options('a'),[])
        sql(f'GRANT EXECUTE ON FUNCTION app_internal.list_owned_resource_grants(text,uuid) TO {inspector_role};',self.database)
        def grants(token,key=resource):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {inspector_role}; SELECT coalesce(json_agg(row_to_json(x)),'[]'::json) FROM app_internal.list_owned_resource_grants(repeat('{token}',64),'{key}') x; COMMIT;",self.database))
        owned_grants=grants('a')
        self.assertEqual(len(owned_grants),1)  # excludes the previously revoked viewer
        self.assertEqual(owned_grants[0]['role'],'editor')
        self.assertEqual(owned_grants[0]['grantee_id'],b)
        self.assertEqual(owned_grants[0]['space_id'],space)
        self.assertEqual(set(owned_grants[0]),{'grant_id','resource_version','grantee_id','space_id','role','granted_at'})
        self.assertEqual(grants('b'),[])
        self.assertEqual(grants('c'),[])
        self.assertEqual(grants('a',str(uuid.uuid4())),[])
        self.assertEqual(grants('a',child),[])
        self.assertEqual(inspect('a')[0]['read_reason'],'domain_conditions_required')
        self.assertEqual(inspect('a')[0]['base_read_allowed'],False)
        self.assertEqual(inspect('a')[0]['role'],'owner')
        self.assertEqual(inspect('b'),[])
        self.assertEqual(inspect('c'),[])
        self.assertEqual(inspect('b',str(uuid.uuid4())),[])
        self.assertEqual(read('a'),'f')  # conditional blocks even owner until domain rules exist
        self.assertEqual(read('b'),'f')
        sql("UPDATE account_platform.resources SET access_mode='standard';",self.database)
        self.assertEqual(read('a'),'t')
        self.assertEqual(read('b'),'t')
        self.assertEqual(inspect('b')[0]['role'],'editor')
        self.assertEqual(inspect('b')[0]['base_read_allowed'],True)
        self.assertEqual(set(inspect('b')[0]),{'resource_id','resource_version','role','base_read_allowed','read_reason'})
        self.assertEqual(inspect('b',child),[])
        self.assertEqual(read('b',child),'f')  # another resource never inherits the grant
        binary,preview=str(uuid.uuid4()),str(uuid.uuid4())
        sql(f"INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,byte_size,sha256) VALUES ('{binary}','{child}','original','ourspace-private',3,repeat('a',64)),('{preview}','{child}','preview','ourspace-private',2,repeat('b',64));",self.database)
        sql(f'GRANT EXECUTE ON FUNCTION app_internal.resolve_readable_binary(text,uuid) TO {inspector_role};',self.database)
        def resolve(token,key=binary):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {inspector_role}; SELECT coalesce(json_agg(row_to_json(x)),'[]'::json) FROM app_internal.resolve_readable_binary(repeat('{token}',64),'{key}') x; COMMIT;",self.database))
        self.assertEqual(resolve('a')[0]['resource_id'],child)
        self.assertEqual(resolve('a')[0]['purpose'],'original')
        self.assertEqual(resolve('a',preview)[0]['purpose'],'preview')
        self.assertNotEqual(resolve('a')[0]['object_key'],resolve('a',preview)[0]['object_key'])
        self.assertEqual(resolve('b'),[])  # parent Editor never opens private child bytes
        self.assertEqual(resolve('b',preview),[])
        self.assertEqual(resolve('c'),[])
        self.assertEqual(resolve('a',str(uuid.uuid4())),[])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"UPDATE app_internal.binary_objects SET resource_id='{resource}' WHERE id='{binary}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f'BEGIN; SET LOCAL ROLE {inspector_role}; SELECT * FROM app_internal.binary_objects; COMMIT;',self.database)
        # Disposable domain payload POC: real rows and an execute-only reader.
        # This is not a production domain model or a completed export feature.
        payload_role='payload_probe_'+uuid.uuid4().hex
        sql(f"""CREATE SCHEMA payload_poc;
CREATE TABLE payload_poc.documents(resource_id uuid PRIMARY KEY REFERENCES account_platform.resources(id), body text NOT NULL);
INSERT INTO payload_poc.documents VALUES ('{resource}','shared synthetic journal'),('{child}','private synthetic attachment');
REVOKE ALL ON SCHEMA payload_poc FROM PUBLIC;
REVOKE ALL ON payload_poc.documents FROM PUBLIC;
CREATE FUNCTION payload_poc.read_documents(token text, requested uuid DEFAULT NULL, query text DEFAULT '')
RETURNS TABLE(resource_id uuid, body text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT d.resource_id,d.body FROM payload_poc.documents d
 WHERE app_internal.can_read_resource(token,d.resource_id)
 AND (requested IS NULL OR d.resource_id=requested)
 AND position(query in d.body)>0 ORDER BY d.resource_id
$fn$;
REVOKE ALL ON FUNCTION payload_poc.read_documents(text,uuid,text) FROM PUBLIC;
CREATE ROLE {payload_role} NOLOGIN;
GRANT USAGE ON SCHEMA payload_poc TO {payload_role};
GRANT EXECUTE ON FUNCTION payload_poc.read_documents(text,uuid,text) TO {payload_role};""",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {payload_role};'))
        def payload(token,key=None,query=''):
            requested=f"'{key}'::uuid" if key else 'NULL::uuid'
            # All arguments here are fixed synthetic test values, never user input.
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {payload_role}; SELECT json_build_object('count',count(*),'rows',coalesce(json_agg(row_to_json(d)),'[]'::json)) FROM payload_poc.read_documents(repeat('{token}',64),{requested},'{query}') d; COMMIT;",self.database))
        self.assertEqual(payload('a')['count'],2)
        self.assertEqual(payload('b'),{'count':1,'rows':[{'resource_id':resource,'body':'shared synthetic journal'}]})
        empty={'count':0,'rows':[]}
        self.assertEqual(payload('b',child),empty)
        self.assertEqual(payload('b',str(uuid.uuid4())),empty)
        self.assertEqual(payload('b',query='private'),empty)
        self.assertEqual(payload('c'),empty)
        self.assertEqual(payload('b',query='journal')['count'],1)
        def aggregate(token):
            return int(sql(f"BEGIN; SET LOCAL ROLE {payload_role}; SELECT coalesce(sum(octet_length(body)),0) FROM payload_poc.read_documents(repeat('{token}',64)); COMMIT;",self.database))
        def export_payload(token, selected):
            # A saved selection is only a list of IDs, never a saved authorization.
            identifiers=','.join(f"'{uuid.UUID(key)}'::uuid" for key in selected)
            output=sql(f"BEGIN; SET LOCAL ROLE {payload_role}; COPY (SELECT resource_id,body FROM payload_poc.read_documents(repeat('{token}',64)) WHERE resource_id=ANY(ARRAY[{identifiers}])) TO STDOUT WITH CSV HEADER; COMMIT;",self.database)
            return list(csv.DictReader(io.StringIO(output)))
        selected=[resource,child]
        self.assertEqual(aggregate('b'),len('shared synthetic journal'))
        self.assertEqual(aggregate('a'),len('shared synthetic journal')+len('private synthetic attachment'))
        self.assertEqual(aggregate('c'),0)
        self.assertEqual(export_payload('b',selected),[{'resource_id':resource,'body':'shared synthetic journal'}])
        self.assertEqual(export_payload('b',[child]),[])
        self.assertEqual(export_payload('c',selected),[])
        edit_role='edit_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {edit_role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {edit_role}; GRANT EXECUTE ON FUNCTION app_internal.lock_shared_resource_edit(text,uuid,uuid) TO {edit_role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {edit_role};'))
        sql(f"""CREATE FUNCTION payload_poc.edit_document(token text, space_id uuid, target uuid, content text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 PERFORM app_internal.lock_shared_resource_edit(token,space_id,target);
 UPDATE payload_poc.documents SET body=content WHERE resource_id=target;
END;
$fn$;
REVOKE ALL ON FUNCTION payload_poc.edit_document(text,uuid,uuid,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA payload_poc TO {edit_role};
GRANT EXECUTE ON FUNCTION payload_poc.edit_document(text,uuid,uuid,text) TO {edit_role};""",self.database)
        def write_statement(content):
            return f"SELECT payload_poc.edit_document(repeat('b',64),'{space}','{resource}','{content}');"
        def edit(token,key=resource,space_id=space):
            return sql(f"BEGIN; SET LOCAL ROLE {edit_role}; SELECT app_internal.lock_shared_resource_edit(repeat('{token}',64),'{space_id}','{key}'); COMMIT;",self.database)
        self.assertEqual(edit('a'),a)
        self.assertEqual(edit('b'),b)
        for args in [('b',child,space),('c',resource,space),('b',str(uuid.uuid4()),space),('b',resource,str(uuid.uuid4()))]:
            with self.assertRaises(subprocess.CalledProcessError): edit(*args)
        sql(f"UPDATE account_platform.resources SET access_mode='conditional' WHERE id='{resource}';",self.database)
        for token in ['a','b']:
            with self.assertRaises(subprocess.CalledProcessError): edit(token)
        sql(f"UPDATE account_platform.resources SET access_mode='standard' WHERE id='{resource}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f'BEGIN; SET LOCAL ROLE {payload_role}; SELECT * FROM payload_poc.documents; COMMIT;',self.database)
        sql(f"INSERT INTO account_platform.resource_links(source_id,target_id,relation) VALUES ('{resource}','{child}','attachment');",self.database)
        link_role='link_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {link_role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {link_role}; GRANT EXECUTE ON FUNCTION app_internal.visible_resource_links(text,uuid) TO {link_role};',self.database)
        try:
            def links(token,source=resource):
                return json.loads(sql(f"BEGIN; SET LOCAL ROLE {link_role}; SELECT coalesce(json_agg(row_to_json(x)),'[]'::json) FROM app_internal.visible_resource_links(repeat('{token}',64),'{source}') x; COMMIT;",self.database))
            self.assertEqual(links('b'),[])
            self.assertEqual(links('b',str(uuid.uuid4())),[])
            self.assertEqual(links('c'),[])
            self.assertEqual(links('a'),[dict(target_id=child,module='M02',kind='media',relation='attachment')])
            sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{child}','{a}','{b}','{space}','viewer');",self.database)
            self.assertEqual(len(links('b')),1)
            self.assertEqual(resolve('b')[0]['binary_id'],binary)
            self.assertEqual(resolve('b',preview)[0]['binary_id'],preview)
            sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{child}';",self.database)
            self.assertEqual(len(links('b')),0)
            self.assertEqual(resolve('b'),[])
            self.assertEqual(resolve('b',preview),[])
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f'BEGIN; SET LOCAL ROLE {link_role}; SELECT * FROM account_platform.resource_links; COMMIT;',self.database)
            # Removing reference never cascades into either source object.
            sql(f"DELETE FROM account_platform.resource_links WHERE source_id='{resource}';",self.database)
            self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{resource}','{child}');",self.database),'2')
        finally: sql(f'DROP OWNED BY {link_role}; DROP ROLE {link_role};',self.database)

        self.assertEqual(read('a',child),'t')
        self.assertEqual(payload('b',child),empty)
        self.assertEqual(read('b',str(uuid.uuid4())),'f')
        self.assertEqual(read('c'),'f')
        revoke_role='revoke_probe_'+uuid.uuid4().hex
        live_grant=sql(f"SELECT id FROM account_platform.resource_grants WHERE resource_id='{resource}' AND revoked_at IS NULL;",self.database)
        revision=int(sql(f"SELECT version FROM account_platform.resources WHERE id='{resource}';",self.database))
        command=str(uuid.uuid4())
        sql(f'CREATE ROLE {revoke_role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {revoke_role}; GRANT EXECUTE ON FUNCTION app_internal.revoke_resource_grant(text,uuid,uuid,uuid,bigint,boolean) TO {revoke_role};',self.database)
        try:
            def revoke(token='a',version=revision,confirmed='true',ending='COMMIT'):
                return sql(f"BEGIN; SET LOCAL ROLE {revoke_role}; SELECT app_internal.revoke_resource_grant(repeat('{token}',64),'{command}','{resource}','{live_grant}',{version},{confirmed}); {ending};",self.database)
            for token,version,confirmed in [('b',revision,'true'),('c',revision,'true'),('a',revision+1,'true'),('a',revision,'false')]:
                with self.assertRaises(subprocess.CalledProcessError): revoke(token,version,confirmed)
            revoke(ending='ROLLBACK')
            self.assertEqual(read('b'),'t')
            # Hold a real authorized payload write open; observe revoke waiting
            # on this exact PostgreSQL backend before releasing the transaction.
            writer_name='acl_writer_'+uuid.uuid4().hex
            revoker_name='acl_revoker_'+uuid.uuid4().hex
            writer=subprocess.Popen(['docker','compose','-f',str(ROOT/'compose.yaml'),'exec','-T','db','psql','-X','-q','-A','-t','-v','ON_ERROR_STOP=1','-U','ourspace_owner','-d',self.database],cwd=ROOT,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,encoding='utf-8')
            def observed(query):
                deadline=time.monotonic()+15
                while time.monotonic()<deadline:
                    if sql(query,self.database)=='t': return
                    time.sleep(0.05)
                self.fail('Expected PostgreSQL concurrency state was not observed')
            try:
                writer.stdin.write(f"SET application_name='{writer_name}'; BEGIN; SET LOCAL ROLE {edit_role}; {write_statement('committed synthetic edit')}\n")
                writer.stdin.flush()
                observed(f"SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE application_name='{writer_name}' AND state='idle in transaction');")
                # Other connections still see the previously committed payload.
                self.assertEqual(payload('a',resource)['rows'][0]['body'],'shared synthetic journal')
                with ThreadPoolExecutor(max_workers=1) as pool:
                    pending=pool.submit(sql,f"SET application_name='{revoker_name}'; BEGIN; SET LOCAL ROLE {revoke_role}; SELECT app_internal.revoke_resource_grant(repeat('a',64),'{command}','{resource}','{live_grant}',{revision},true); COMMIT;",self.database)
                    try:
                        observed(f"SELECT EXISTS(SELECT 1 FROM pg_stat_activity r JOIN pg_stat_activity w ON w.pid=ANY(pg_blocking_pids(r.pid)) WHERE r.application_name='{revoker_name}' AND w.application_name='{writer_name}');")
                        self.assertFalse(pending.done())
                        output,error=writer.communicate('COMMIT;\n',timeout=15)
                        self.assertEqual(writer.returncode,0,error)
                    finally:
                        if writer.poll() is None: writer.communicate('ROLLBACK;\n',timeout=15)
                    self.assertEqual(pending.result(timeout=15),live_grant)
                self.assertEqual(payload('a',resource)['rows'][0]['body'],'committed synthetic edit')
                with self.assertRaises(subprocess.CalledProcessError):
                    sql(f"BEGIN; SET LOCAL ROLE {edit_role}; {write_statement('denied late edit')} COMMIT;",self.database)
                self.assertEqual(payload('a',resource)['rows'][0]['body'],'committed synthetic edit')
                with ThreadPoolExecutor(max_workers=2) as pool:
                    self.assertEqual(list(pool.map(lambda _: revoke(),range(2))),[live_grant,live_grant])
            finally:
                if writer.poll() is None: writer.communicate('ROLLBACK;\n',timeout=15)
            self.assertEqual(read('b'),'f')
            self.assertEqual(inspect('b'),[])
            self.assertEqual(grants('a'),[])
            self.assertEqual(payload('b'),empty)
            self.assertEqual(payload('b',resource),empty)
            self.assertEqual(payload('b',query='journal'),empty)
            self.assertEqual(aggregate('b'),0)
            self.assertEqual(export_payload('b',selected),[])
            self.assertEqual(len(export_payload('a',selected)),2)
            with self.assertRaises(subprocess.CalledProcessError): edit('b')
            for table in ['command_receipts','audit_events','outbox']:
                self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
            with self.assertRaises(subprocess.CalledProcessError): revoke(version=revision+1)
        finally: sql(f'DROP OWNED BY {revoke_role}; DROP ROLE {revoke_role};',self.database)
        sql("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE revoked_at IS NULL;",self.database)
        self.assertEqual(read('b'),'f')
        issue_role='issue_probe_'+uuid.uuid4().hex
        issue_command=str(uuid.uuid4())
        issue_revision=int(sql(f"SELECT version FROM account_platform.resources WHERE id='{resource}';",self.database))
        sql(f'CREATE ROLE {issue_role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {issue_role}; GRANT EXECUTE ON FUNCTION app_internal.issue_resource_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean) TO {issue_role};',self.database)
        try:
            def issue(token='a',recipient=b,role='viewer',version=issue_revision,confirmed='true',ending='COMMIT'):
                return sql(f"BEGIN; SET LOCAL ROLE {issue_role}; SELECT app_internal.issue_resource_grant(repeat('{token}',64),'{issue_command}','{resource}','{space}','{recipient}','{role}',{version},{confirmed}); {ending};",self.database)
            with self.assertRaises(subprocess.CalledProcessError): issue()
            self.assertEqual(options('a'),[])  # no domain policy
            sql("INSERT INTO app_internal.resource_role_policies VALUES ('M01','diary','viewer');",self.database)
            choices=options('a')
            self.assertEqual(len(choices),1)
            self.assertEqual(choices[0]['recipient_id'],b)
            self.assertEqual(choices[0]['space_id'],space)
            self.assertEqual(choices[0]['role'],'viewer')
            self.assertEqual(choices[0]['resource_version'],issue_revision)
            self.assertEqual(set(choices[0]),{'resource_version','space_id','recipient_id','recipient_name','role'})
            for token,key in [('b',resource),('c',resource),('a',str(uuid.uuid4())),('a',child)]:
                self.assertEqual(options(token,key),[])
            self.assertEqual(sql(f"BEGIN; UPDATE account_platform.resources SET access_mode='conditional' WHERE id='{resource}'; SET LOCAL ROLE {inspector_role}; SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{resource}'); ROLLBACK;",self.database),'0')
            self.assertEqual(sql(f"BEGIN; UPDATE account_platform.accounts SET state='deactivated' WHERE id='{b}'; SET LOCAL ROLE {inspector_role}; SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{resource}'); ROLLBACK;",self.database),'0')
            for args in [dict(token='b'),dict(recipient=a),dict(recipient=str(uuid.uuid4())),dict(role='editor'),dict(version=issue_revision+1),dict(confirmed='false')]:
                with self.assertRaises(subprocess.CalledProcessError): issue(**args)
            issue(ending='ROLLBACK')
            self.assertEqual(read('b'),'f')
            with ThreadPoolExecutor(max_workers=2) as pool:
                results=list(pool.map(lambda _:issue(),range(2)))
            self.assertEqual(results[0],results[1])
            self.assertEqual(options('a'),[])  # existing live grant must be managed explicitly
            self.assertEqual(read('b'),'t')
            for table in ['command_receipts','audit_events','outbox']:
                self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{issue_command}';",self.database),'1')
        finally: sql(f'DROP OWNED BY {issue_role}; DROP ROLE {issue_role};',self.database)
        with self.assertRaises(subprocess.CalledProcessError): edit('b')  # viewer cannot edit
        sql(f"BEGIN; INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{a}'); UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}'; COMMIT;",self.database)
        self.assertEqual(read('b'),'t')  # existing read rights during processing, no write capability
        self.assertEqual(len(grants('a')),1)  # owner can still identify a grant to revoke
        self.assertEqual(grants('b'),[])
        self.assertEqual(options('a'),[])
        for token in ['a','b']:
            with self.assertRaises(subprocess.CalledProcessError): edit(token)
        sql(f"UPDATE account_platform.couple_spaces SET state='archived' WHERE id='{space}';",self.database)
        self.assertEqual(read('b'),'f')
        self.assertEqual(read('a'),'t')
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{resource}';",self.database)
        self.assertEqual(read('a'),'f')
        sql("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('a',64);",self.database)
        self.assertEqual(read('a',child),'f')
        self.assertEqual(resolve('a'),[])
        role='resource_probe_'+uuid.uuid4().hex
        try:
            sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.resources,account_platform.resource_grants TO {role};',self.database)
            self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.resources; COMMIT;',self.database),'0')
        finally: sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_disconnect_step_up_uses_signed_fresh_password_not_refresh_iat(self):
        migrate(database=self.database)
        seed(self.database)
        account='10000000-0000-4000-8000-000000000001'
        key=secrets.token_urlsafe(48)
        sql(f"INSERT INTO app_internal.auth_verifier VALUES (true,'https://auth.ourspace.test','{key}'); UPDATE account_platform.accounts SET state='active'; INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('a',64),now()+interval '1 hour');",self.database)
        now=int(time.time())
        claims=dict(iss='https://auth.ourspace.test',aud='authenticated',role='authenticated',sub=account,email='synthetic@ourspace.test',is_anonymous=False,iat=now-1,exp=now+300,aal='aal1',amr=[dict(method='password',timestamp=now-1)])
        def proof(payload,signing_key=key):
            def encode(value): return base64.urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip('=')
            body=encode(dict(alg='HS256',typ='JWT'))+'.'+encode(payload)
            return body+'.'+base64.urlsafe_b64encode(hmac.new(signing_key.encode(),body.encode(),hashlib.sha256).digest()).decode().rstrip('=')
        session_char="a"
        def check(payload,signing_key=key):
            return sql(f"SELECT app_internal.disconnect_actor(repeat('{session_char}',64),'{proof(payload,signing_key)}');",self.database)
        self.assertEqual(check(claims),account)
        for changed in [dict(amr=[]),dict(amr=None),dict(amr=[dict(method='password',timestamp=now-301)]),dict(amr=[dict(method='password',timestamp=now+300)]),dict(amr=[dict(method='token_refresh',timestamp=now-1)]),dict(sub=str(uuid.uuid4())),dict(exp=now-1)]:
            with self.assertRaises(subprocess.CalledProcessError): check({**claims,**changed})
        with self.assertRaises(subprocess.CalledProcessError): check(claims,secrets.token_urlsafe(48))
        enrollment=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{enrollment}','{account}'); UPDATE account_platform.mfa_enrollments SET state='verified',provider_factor_id='{uuid.uuid4()}',verified_at=clock_timestamp();",self.database)
        # MFA verification intentionally revokes old sessions; use a new AAL2 session fixture.
        session_char="b"
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('b',64),now()+interval '1 hour');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): check(claims)
        for amr in [claims['amr'],claims['amr']+[dict(method='totp',timestamp=now-301)]]:
            with self.assertRaises(subprocess.CalledProcessError): check({**claims,'aal':'aal2','amr':amr})
        self.assertEqual(check({**claims,'aal':'aal2','amr':claims['amr']+[dict(method='totp',timestamp=now-1)]}),account)
        sql("UPDATE account_platform.sessions SET revoked_at=now();",self.database)
        with self.assertRaises(subprocess.CalledProcessError): check(claims)

    def test_disconnect_origin_is_member_bound_immutable_and_thirty_days(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        key, space = str(uuid.uuid4()), str(uuid.uuid4())
        sql(f"""BEGIN;
UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{key}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{key}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{key}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{key}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        insert=f"INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{a}');"
        with self.assertRaises(subprocess.CalledProcessError): sql(insert,self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.space_disconnects;',self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"BEGIN; UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; {insert.replace(a,str(uuid.uuid4()))} COMMIT;",self.database)
        self.assertEqual(sql(f"SELECT state FROM account_platform.couple_spaces WHERE id='{space}';",self.database),'active')
        sql(f"BEGIN; {insert} UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}'; COMMIT;",self.database)
        self.assertEqual(sql("SET timezone='America/New_York'; SELECT extract(epoch FROM processing_until-initiated_at)::bigint FROM account_platform.space_disconnects;",self.database),str(30*86400))
        self.assertEqual(sql("SELECT count(*) FROM account_platform.couple_memberships WHERE space_state='frozen';",self.database),'2')
        for statement in [insert,'DELETE FROM account_platform.space_disconnects;',"UPDATE account_platform.space_disconnects SET initiated_at=now();",f"UPDATE account_platform.couple_spaces SET state='active' WHERE id='{space}';"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        role='disconnect_test_'+uuid.uuid4().hex
        try:
            sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.space_disconnects TO {role};',self.database)
            self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.space_disconnects; COMMIT;',self.database),'0')
        finally: sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_pairing_request_budget_concurrency_identity_and_expiry(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        role = 'budget_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.consume_pairing_request(text,text) TO {role}; UPDATE account_platform.accounts SET state='active';",self.database)
        try:
            for account,token in [(a,'a'),(a,'b'),(b,'c')]:
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
            def consume(token='a',action='inspect'):
                return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT allowed::text || ':' || retry_after::text FROM app_internal.consume_pairing_request(repeat('{token}',64),'{action}'); COMMIT;",self.database)
            with self.assertRaises(subprocess.CalledProcessError): consume()
            sql("INSERT INTO app_internal.pairing_request_policies VALUES ('inspect',3,60),('revoke',2,60);",self.database)
            with ThreadPoolExecutor(max_workers=8) as pool:
                results=list(pool.map(lambda i: consume('a' if i%2 else 'b'),range(8)))
            self.assertEqual(results.count('true:0'),3)
            self.assertEqual(sum(value.startswith('false:') for value in results),5)
            self.assertTrue(all(1 <= int(v.split(':')[1]) <= 60 for v in results if v.startswith('false:')))
            self.assertEqual(consume('c'),'true:0')
            self.assertEqual(consume('a','revoke'),'true:0')
            self.assertEqual(sql(f"SELECT requests FROM app_internal.pairing_request_budgets WHERE account_id='{a}' AND action='inspect';",self.database),'3')
            sql(f"UPDATE app_internal.pairing_request_budgets SET window_started_at=now()-interval '61 seconds' WHERE account_id='{a}';",self.database)
            self.assertEqual(consume(),'true:0')
            with self.assertRaises(subprocess.CalledProcessError): consume('d')
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT * FROM app_internal.pairing_request_budgets; COMMIT;',self.database)
            sql("UPDATE account_platform.sessions SET revoked_at=now() WHERE token_hash=repeat('a',64);",self.database)
            with self.assertRaises(subprocess.CalledProcessError): consume()
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_pairing_identity_inspection_is_capability_and_participant_scoped(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        c = str(uuid.uuid4())
        key = str(uuid.uuid4())
        role = 'inspect_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.inspect_pairing_invitation(text,uuid,text),app_internal.list_pairing_invitations(text) TO {role}; INSERT INTO account_platform.accounts(id) VALUES ('{c}'); UPDATE account_platform.accounts SET state='active';",self.database)
        try:
            for account,token in [(a,'a'),(b,'b'),(c,'c')]:
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
            sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{key}','{a}',repeat('d',64));",self.database)
            def inspect(actor,digest='e',columns='count(*)'):
                return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT {columns} FROM app_internal.inspect_pairing_invitation(repeat('{actor}',64),'{key}',repeat('{digest}',64)); COMMIT;",self.database)
            def listing(actor):
                return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM app_internal.list_pairing_invitations(repeat('{actor}',64)); COMMIT;",self.database)
            self.assertEqual(inspect('a'),'1')
            self.assertEqual(inspect('b'),'0')
            self.assertEqual(inspect('e','d'),'0')
            self.assertEqual(inspect('b','d','creator_id'),a)
            self.assertEqual(inspect('b','d','recipient_id IS NULL'),'t')
            self.assertEqual(listing('b'),'0')
            sql(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{key}';",self.database)
            self.assertEqual(inspect('c','d'),'0')
            self.assertEqual(inspect('b'),'1')
            self.assertEqual(listing('b'),'1')
            fields=json.loads(inspect('a',columns='row_to_json(inspect_pairing_invitation)'))
            self.assertEqual(set(fields),{'id','state','expires_at','version','creator_id','creator_name','recipient_id','recipient_name','space_id'})
            self.assertEqual(fields['recipient_id'],b)
            sql(f"UPDATE account_platform.accounts SET state='deactivated' WHERE id='{b}';",self.database)
            self.assertEqual(inspect('b'),'0')
            self.assertEqual(inspect('a',columns='recipient_name IS NULL'),'t')
            sql(f"UPDATE account_platform.pairing_invitations SET state='revoked',ended_at=clock_timestamp() WHERE id='{key}';",self.database)
            self.assertEqual(inspect('c','d'),'0')
            self.assertEqual(inspect('a',columns='state'),'revoked')
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_final_pairing_confirmation_runtime_concurrency_and_rollback(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        c = str(uuid.uuid4())
        role = 'confirm_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.confirm_pairing(text,uuid,uuid,uuid,bigint,boolean) TO {role}; INSERT INTO account_platform.accounts(id) VALUES ('{c}'); UPDATE account_platform.accounts SET state='active';",self.database)
        try:
            for account,token in [(a,'a'),(b,'b'),(c,'c')]:
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
            def invite(creator):
                key=str(uuid.uuid4())
                sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{key}','{creator}','{secrets.token_hex(32)}'); UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{key}';",self.database)
                return key
            first,second=invite(a),invite(c)
            def command(key=first,actor='a',recipient=b,version=2,confirmed='true',receipt=None,suffix=''):
                return f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.confirm_pairing(repeat('{actor}',64),'{receipt or uuid.uuid4()}','{key}','{recipient}',{version},{confirmed}); {suffix} COMMIT;"
            def denied(statement):
                with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
            for statement in [command(actor='b'),command(recipient=c),command(version=1),command(confirmed='false'),command(suffix='SELECT 1/0;')]:
                denied(statement)
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;',self.database),'0')
            self.assertEqual(sql('SELECT count(*) FROM app_internal.audit_events;',self.database),'0')
            self.assertEqual(sql(f"SELECT state FROM account_platform.pairing_invitations WHERE id='{first}';",self.database),'awaiting_confirmation')
            receipt1,receipt2=str(uuid.uuid4()),str(uuid.uuid4())
            statements=[command(receipt=receipt1),command(key=second,actor='c',receipt=receipt2)]
            def attempt(statement):
                try: return sql(statement,self.database)
                except subprocess.CalledProcessError: return 'denied'
            with ThreadPoolExecutor(max_workers=2) as pool:
                outcomes=list(pool.map(attempt,statements))
            self.assertEqual(outcomes.count('denied'),1)
            winner=0 if outcomes[0]!='denied' else 1
            self.assertEqual(sql(statements[winner],self.database),outcomes[winner])
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;',self.database),'1')
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_memberships;',self.database),'2')
            for table in ['command_receipts','audit_events','outbox']:
                self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};',self.database),'1')
            denied(f'BEGIN; SET LOCAL ROLE {role}; SELECT * FROM account_platform.couple_memberships; COMMIT;')
            self.assertEqual(sql("SELECT count(*) FROM account_platform.pairing_invitations WHERE state='awaiting_confirmation';",self.database),'1')
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_invitation_decisions_authorization_race_and_replay(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        c = str(uuid.uuid4())
        role = 'decision_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.decide_pairing_invitation(text,uuid,uuid,text,text) TO {role}; INSERT INTO account_platform.accounts(id) VALUES ('{c}'); UPDATE account_platform.accounts SET state='active';",self.database)
        try:
            for account,token in [(a,'a'),(b,'b'),(c,'c')]:
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
            def invite(expired=False):
                key=str(uuid.uuid4())
                dates=",created_at,expires_at" if expired else ''
                values=",now()-interval '3 days',now()-interval '1 day'" if expired else ''
                sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash{dates}) VALUES ('{key}','{a}','{hashlib.sha256(key.encode()).hexdigest()}'{values});",self.database)
                return key
            def command(key,actor,action,receipt=None,wrong=False):
                digest='0'*64 if wrong else hashlib.sha256(key.encode()).hexdigest()
                return f"BEGIN; SET LOCAL ROLE {role}; SELECT state FROM app_internal.decide_pairing_invitation(repeat('{actor}',64),'{receipt or uuid.uuid4()}','{key}','{action}','{digest}'); COMMIT;"
            def denied(statement):
                with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
            key=invite()
            denied(command(key,'a','accept'))
            denied(command(key,'b','revoke'))
            denied(command(key,'b','accept',wrong=True))
            receipt=str(uuid.uuid4())
            self.assertEqual(sql(command(key,'b','accept',receipt),self.database),'awaiting_confirmation')
            self.assertEqual(sql(command(key,'b','accept',receipt),self.database),'awaiting_confirmation')
            denied(command(key,'c','accept'))
            denied(command(key,'c','reject'))
            self.assertEqual(sql('SELECT count(*) FROM app_internal.audit_events;',self.database),'1')
            self.assertEqual(sql(command(key,'b','reject'),self.database),'rejected')
            denied(command(key,'b','accept'))
            denied(command(invite(True),'b','accept'))
            key=invite()
            def attempt(statement):
                try: return sql(statement,self.database)
                except subprocess.CalledProcessError: return 'denied'
            with ThreadPoolExecutor(max_workers=2) as pool:
                outcomes=list(pool.map(attempt,[command(key,'b','accept'),command(key,'a','revoke')]))
            self.assertIn('revoked',outcomes)
            self.assertEqual(sql(f"SELECT state FROM account_platform.pairing_invitations WHERE id='{key}';",self.database),'revoked')
            denied(command(key,'b','accept'))
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;',self.database),'0')
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_create_invitation_runtime_authorization_idempotency_and_audit(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        role = 'invite_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_pairing_invitation(text,uuid,text) TO {role};",self.database)
        try:
            sql(f"UPDATE account_platform.accounts SET state='active' WHERE id='{a}'; INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{a}',repeat('a',64),now()+interval '1 hour'),('{uuid.uuid4()}','{b}',repeat('b',64),now()+interval '1 hour');",self.database)
            invitation = str(uuid.uuid4())
            def command(session='a', key=invitation, digest='c', suffix=''):
                return f"BEGIN; SET LOCAL ROLE {role}; SELECT id FROM app_internal.create_pairing_invitation(repeat('{session}',64),'{key}',repeat('{digest}',64)); {suffix} COMMIT;"
            for token in ['b','d']:
                with self.assertRaises(subprocess.CalledProcessError): sql(command(token),self.database)
            with ThreadPoolExecutor(max_workers=2) as pool:
                for result in pool.map(lambda _: sql(command(),self.database),range(2)):
                    self.assertEqual(result,invitation)
            for table in ['account_platform.pairing_invitations','app_internal.command_receipts','app_internal.audit_events','app_internal.outbox']:
                self.assertEqual(sql(f'SELECT count(*) FROM {table};',self.database),'1')
                with self.assertRaises(subprocess.CalledProcessError):
                    sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT * FROM {table}; COMMIT;',self.database)
            with self.assertRaises(subprocess.CalledProcessError): sql(command(digest='e'),self.database)
            with self.assertRaises(subprocess.CalledProcessError): sql(command(key=str(uuid.uuid4()),digest='f',suffix='SELECT 1/0;'),self.database)
            self.assertEqual(sql('SELECT count(*) FROM account_platform.pairing_invitations;',self.database),'1')
            space = str(uuid.uuid4())
            sql(f"""BEGIN;
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
            with self.assertRaises(subprocess.CalledProcessError): sql(command(key=str(uuid.uuid4()),digest='e'),self.database)
            sql("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('a',64);",self.database)
            with self.assertRaises(subprocess.CalledProcessError): sql(command(),self.database)
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;',self.database),'1')
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_couple_space_exact_membership_and_competing_activation(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        c = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{c}','active');", self.database)
        def invitation(recipient):
            key = str(uuid.uuid4())
            sql(f"""INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
VALUES ('{key}','{a}','{secrets.token_hex(32)}');
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{recipient}',accepted_at=clock_timestamp() WHERE id='{key}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{key}';""", self.database)
            return key
        first, second = invitation(b), invitation(c)
        def activation(invite, recipient, incomplete=False):
            space = str(uuid.uuid4())
            statement = f"BEGIN; INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invite}'); INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1)"
            if not incomplete:
                statement += f",('{space}','{recipient}',2)"
            return statement + '; COMMIT;'
        for statement in [activation(first,b,True), activation(first,c)]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;', self.database), '0')
        def attempt(statement):
            try:
                sql(statement,self.database)
                return True
            except subprocess.CalledProcessError:
                return False
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(attempt,[activation(first,b),activation(second,c)]))
        self.assertEqual(sum(results),1)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;', self.database),'1')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_memberships;', self.database),'2')
        for statement in ["DELETE FROM account_platform.couple_memberships;", "UPDATE account_platform.couple_memberships SET slot=3;", "UPDATE account_platform.couple_memberships SET space_state='frozen';"]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement,self.database)
        sql("UPDATE account_platform.couple_spaces SET state='disconnecting'; UPDATE account_platform.couple_spaces SET state='frozen';",self.database)
        self.assertEqual(sql("SELECT count(*) FROM account_platform.couple_memberships WHERE space_state='frozen';",self.database),'2')
        with self.assertRaises(subprocess.CalledProcessError):
            sql("UPDATE account_platform.couple_spaces SET state='active';",self.database)

    def test_pairing_invitation_consent_expiry_and_immutability(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        invitation = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));", self.database)
        self.assertEqual(sql("SELECT expires_at-created_at = interval '48 hours' FROM account_platform.pairing_invitations;", self.database), 't')
        def denied(statement):
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        denied("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp();")
        denied(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{a}',accepted_at=clock_timestamp();")
        denied("UPDATE account_platform.pairing_invitations SET state='expired',ended_at=clock_timestamp();")
        sql(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp();", self.database)
        self.assertEqual(sql("SELECT state || ':' || version FROM account_platform.pairing_invitations;", self.database), 'awaiting_confirmation:2')
        denied("UPDATE account_platform.pairing_invitations SET state='pending',accepted_by=NULL,accepted_at=NULL;")
        sql("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp();", self.database)
        denied("UPDATE account_platform.pairing_invitations SET state='pending',confirmed_at=NULL,ended_at=NULL,accepted_by=NULL,accepted_at=NULL;")
        denied(f"DELETE FROM account_platform.accounts WHERE id='{a}';")
        expired = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash,created_at,expires_at) VALUES ('{expired}','{a}',repeat('b',64),now()-interval '3 days',now()-interval '1 day');", self.database)
        denied(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=created_at+interval '1 hour' WHERE id='{expired}';")
        sql(f"UPDATE account_platform.pairing_invitations SET state='expired',ended_at=clock_timestamp() WHERE id='{expired}';", self.database)
        self.assertEqual(sql("SELECT relrowsecurity AND relforcerowsecurity FROM pg_class WHERE oid='account_platform.pairing_invitations'::regclass;", self.database), 't')

    def test_mfa_transitions_revoke_only_own_sessions_atomically(self):
        migrate(database=self.database)
        seed(self.database)
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        account = '10000000-0000-4000-8000-000000000001'
        other = '10000000-0000-4000-8000-000000000002'
        enrollment = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{enrollment}','{account}');", self.database)
        def add_session(owner, digest):
            sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
VALUES ('{uuid.uuid4()}','{owner}',repeat('{digest}',64),clock_timestamp()+interval '1 hour');""", self.database)
        add_session(account, 'a')
        add_session(account, 'b')
        add_session(other, 'c')
        verify = f"UPDATE account_platform.mfa_enrollments SET state='verified',provider_factor_id='{uuid.uuid4()}',verified_at=clock_timestamp();"
        with self.assertRaises(subprocess.CalledProcessError):
            sql('BEGIN;' + verify + 'SELECT 1/0; COMMIT;', self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '0')
        self.assertEqual(sql('SELECT state FROM account_platform.mfa_enrollments;', self.database), 'pending')
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('a',64));", self.database), account)
        sql(verify, self.database)
        self.assertEqual(sql("SELECT count(*) FROM account_platform.session_revocations WHERE reason='mfa_changed';", self.database), '2')
        for digest in ['a', 'b']:
            self.assertEqual(sql(f"SELECT app_internal.session_actor(repeat('{digest}',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('c',64));", self.database), other)
        add_session(account, 'd')
        sql("UPDATE account_platform.mfa_enrollments SET recovery_issued_at=clock_timestamp();", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('d',64));", self.database), account)
        sql("UPDATE account_platform.mfa_enrollments SET recovery_acknowledged_at=clock_timestamp(),enabled_at=clock_timestamp(),state='enabled';", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('d',64)) IS NULL;", self.database), 't')
        add_session(account, 'e')
        sql("UPDATE account_platform.mfa_enrollments SET state='disabling';", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('e',64)) IS NULL;", self.database), 't')
        add_session(account, 'f')
        sql("UPDATE account_platform.mfa_enrollments SET state='disabled';", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('f',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '5')
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('c',64));", self.database), other)

    def test_mfa_activation_requires_verification_and_recovery_acknowledgment(self):
        migrate(database=self.database)
        seed(self.database)
        account = '10000000-0000-4000-8000-000000000001'
        enrollment = str(uuid.uuid4())
        insert = f"INSERT INTO account_platform.mfa_enrollments(id, account_id) VALUES ('{enrollment}', '{account}');"
        sql(insert, self.database)
        for statement in [
            f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{uuid.uuid4()}', '{account}');",
            "UPDATE account_platform.mfa_enrollments SET state='enabled';",
            "UPDATE account_platform.mfa_enrollments SET state='verified';",
            "UPDATE account_platform.mfa_enrollments SET recovery_acknowledged_at=clock_timestamp();",
        ]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        sql(f"UPDATE account_platform.mfa_enrollments SET provider_factor_id='{uuid.uuid4()}', verified_at=clock_timestamp(), state='verified';", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql("UPDATE account_platform.mfa_enrollments SET enabled_at=clock_timestamp(),state='enabled';", self.database)
        sql("UPDATE account_platform.mfa_enrollments SET recovery_issued_at=clock_timestamp();", self.database)
        sql("UPDATE account_platform.mfa_enrollments SET recovery_acknowledged_at=clock_timestamp(),enabled_at=clock_timestamp(),state='enabled';", self.database)
        self.assertEqual(sql('SELECT state || chr(58) || version FROM account_platform.mfa_enrollments;', self.database), 'enabled:4')
        for statement in [
            "UPDATE account_platform.mfa_enrollments SET state='pending';",
            "UPDATE account_platform.mfa_enrollments SET recovery_acknowledged_at=NULL;",
            "UPDATE account_platform.mfa_enrollments SET account_id='10000000-0000-4000-8000-000000000002';",
        ]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        role = 'probe_' + uuid.uuid4().hex
        self.assertEqual(sql(f'''BEGIN; CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.mfa_enrollments TO {role};
SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.mfa_enrollments; ROLLBACK;''', self.database), '0')
        sql("UPDATE account_platform.mfa_enrollments SET state='disabling';", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{uuid.uuid4()}', '{account}');", self.database)
        sql("UPDATE account_platform.mfa_enrollments SET state='disabled';", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql("UPDATE account_platform.mfa_enrollments SET state='enabled';", self.database)
        sql(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{uuid.uuid4()}', '{account}');", self.database)
        sql("UPDATE account_platform.mfa_enrollments SET state='cancelling' WHERE state='pending';", self.database)
        sql("UPDATE account_platform.mfa_enrollments SET state='cancelled' WHERE state='cancelling';", self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.mfa_enrollments;', self.database), '2')
        with ThreadPoolExecutor(max_workers=2) as pool:
            attempts = [pool.submit(sql,
                f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{uuid.uuid4()}', '{account}');",
                self.database) for _ in range(2)]
            outcomes = []
            for attempt in attempts:
                try:
                    attempt.result()
                    outcomes.append(True)
                except subprocess.CalledProcessError:
                    outcomes.append(False)
        self.assertEqual(sorted(outcomes), [False, True])

    def test_notification_list_and_count_hide_unreadable_sources(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,resource,private,grant=[str(uuid.uuid4()) for _ in range(5)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{resource}','M01','diary','{a}');
        INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{private}','M02','media','{a}');
        INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{resource}','{a}','{b}','{space}','viewer');
        COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        shared_note,private_note,account_note,unknown_note=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,body_key,priority)
        VALUES ('{shared_note}','{b}','{space}','shared','M01','{resource}','shared.title','shared.body','normal');
        INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,body_key,priority)
        VALUES ('{private_note}','{b}','{space}','private','M02','{private}','private.title','private.body','normal');
        INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,body_key,priority)
        VALUES ('{account_note}','{b}',NULL,'account',NULL,NULL,'account.title','account.body','normal');
        INSERT INTO account_platform.notifications(id,recipient_id,notification_type,source_module,source_id,title_key,body_key,priority)
        VALUES ('{unknown_note}','{b}','unknown','M99','{uuid.uuid4()}','unknown.title','unknown.body','normal');
        COMMIT;""",self.database)
        role='notification_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_notifications(text,integer,boolean),app_internal.unread_notification_count(text) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def list_notifications(token='b',limit=50,include_read='true'):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(row_to_json(n)),'[]'::json) FROM app_internal.read_notifications(repeat('{token}',64),{limit},{include_read}) n; COMMIT;",self.database))
        def count_unread(token='b'):
            return int(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.unread_notification_count(repeat('{token}',64)); COMMIT;",self.database))
        visible=list_notifications()
        self.assertEqual(len(visible),2)
        self.assertEqual({n['id'] for n in visible},{shared_note,account_note})
        self.assertEqual(count_unread(),2)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(len(list_notifications()),1)
        self.assertEqual(count_unread(),1)
        self.assertEqual(list_notifications()[0]['id'],account_note)
        self.assertEqual(len(list_notifications()),1)
        self.assertEqual(count_unread(),1)
        own_note=str(uuid.uuid4())
        sql(f"""INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,body_key,priority)
        VALUES ('{own_note}','{a}','{space}','own','M02','{private}','own.title','own.body','normal');""",self.database)
        self.assertEqual(len(list_notifications(token='a')),1)
        self.assertEqual(count_unread(token='a'),1)
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        self.assertEqual(len(list_notifications(token='b')),1)
        self.assertEqual(count_unread(token='b'),1)
        sql(f"INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{space}','{a}',clock_timestamp()-interval '31 days');",self.database)
        self.assertEqual(len(list_notifications(token='b')),1)
        self.assertEqual(count_unread(token='b'),1)
        self.assertEqual(list_notifications(token='b')[0]['id'],account_note)

    def test_m02_timeline_basis_keyset_and_acl(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=[]
        for index in range(52):
            item=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Timeline {index:02d}','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
            media.append(item)
        sql(f"UPDATE media_library.media SET created_at='2024-03-01 00:00:00+00',memory_date='2024-03-01',memory_date_set_by='{owner}',memory_date_set_at=clock_timestamp(),captured_local_at='2024-03-01 23:59:00',captured_provenance='exif:DateTimeOriginal' WHERE id=ANY(ARRAY{media[:51]}::uuid[]); UPDATE media_library.media SET created_at='2024-03-01 00:00:00+00' WHERE id='{media[51]}';",self.database)
        hidden=sql(f"SELECT app_internal.register_media(repeat('b',64),'{uuid.uuid4()}','Hidden timeline','image/png','media','{uuid.uuid4()}',3,repeat('b',64));",self.database)
        role='timeline_'+uuid.uuid4().hex
        function='app_internal.search_media_timeline_page(text,text,text,boolean,text,uuid,date,date,date,date,text,date,date,uuid,text,boolean,timestamp without time zone,timestamptz,uuid)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {function} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def page(sort='memory',token='a',cursor=None):
            before=("NULL,NULL,NULL,NULL" if cursor is None else
                    f"{str(cursor['timeline_missing']).lower()},'{cursor['sort_value']}'::timestamp,'{cursor['created_at']}'::timestamptz,'{cursor['id']}'::uuid")
            statement=f"""SET ROLE {role};
            SELECT coalesce(json_agg(row_to_json(p) ORDER BY p.ordinality),'[]'::json)
            FROM app_internal.search_media_timeline_page(repeat('{token}',64),NULL,NULL,false,NULL,NULL,NULL,NULL,NULL,NULL,'Asia/Ho_Chi_Minh',NULL,NULL,NULL,'{sort}',{before}) WITH ORDINALITY AS p;"""
            return json.loads(sql(statement,self.database))
        for basis in ['memory','captured','uploaded']:
            ordered=sorted(media if basis=='uploaded' else media[:51],reverse=True)
            expected=ordered[:51]
            first=page(basis)
            self.assertEqual(len(first),51)
            self.assertEqual([row['id'] for row in first],expected,
                f"basis={basis} actual={[row['id'] for row in first[:4]]} expected={expected[:4]} last={first[-2:]}")
            self.assertTrue(all(not row['timeline_missing'] for row in first))
            tail=page(basis,cursor=first[-1])
            self.assertEqual([row['id'] for row in tail],
                [media[51] if basis!='uploaded' else ordered[51]])
            self.assertEqual(tail[0]['timeline_missing'],basis!='uploaded')
        self.assertEqual([row['id'] for row in page(token='b')],[hidden])
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','media_library.media','SELECT');",self.database),'f')

    def setUp(self):
        self.database = 'ourspace_test_' + uuid.uuid4().hex
        sql(f'CREATE DATABASE {self.database};')

    def tearDown(self):
        sql(f'DROP DATABASE {self.database};')

    def test_repeatable_and_concurrent(self):
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = [pool.submit(migrate, ROOT / 'db/migrations', self.database) for _ in range(2)]
            for result in results:
                result.result()
        migrate(database=self.database)
        self.assertEqual(sql('SELECT count(*) FROM app_migrations.history;', self.database), str(len(list((ROOT / 'db/migrations').glob('*.sql')))))
        schemas = sql("""
            SELECT nspname FROM pg_namespace WHERE nspname IN (
                'photobooks', 'media_library', 'food_places', 'travel_planner',
                'couple_calendar', 'bucket_list', 'budget_savings', 'special_moments',
                'couple_interaction', 'account_platform'
            ) ORDER BY nspname;
        """, self.database)
        self.assertEqual(len(schemas.splitlines()), 10)

    def test_domain_schema_upgrade_preserves_existing_accounts_and_acl(self):
        migrations = ROOT / 'db/migrations'
        cutover = '0256_platform_rename_domain_schemas.sql'
        with tempfile.TemporaryDirectory() as directory:
            baseline = Path(directory)
            for path in migrations.glob('*.sql'):
                if path.name < cutover:
                    (baseline / path.name).write_bytes(path.read_bytes())
            migrate(baseline, self.database)
            account = str(uuid.uuid4())
            sql(f"INSERT INTO m10.accounts(id) VALUES ('{account}');", self.database)
            history = f"SELECT name, checksum FROM app_migrations.history WHERE name < '{cutover}' ORDER BY name"
            checksums = sql(history, self.database)

            def table_identity(table):
                return sql(f"""
                    SELECT oid, relowner, relacl, relrowsecurity, relforcerowsecurity
                    FROM pg_class WHERE oid = '{table}'::regclass;
                """, self.database)

            before = [table_identity(table) for table in ('m10.accounts', 'm02.album', 'm02.media_album')]
            (baseline / cutover).write_bytes((migrations / cutover).read_bytes())
            migrate(baseline, self.database)
            migrate(baseline, self.database)
            after = [table_identity(table) for table in (
                'account_platform.accounts', 'media_library.albums', 'media_library.album_items'
            )]
            self.assertEqual(after, before)
            self.assertEqual(sql(history, self.database), checksums)
            self.assertEqual(sql("SELECT id FROM account_platform.accounts;", self.database), account)
            self.assertEqual(sql("SELECT count(*) FROM pg_namespace WHERE nspname ~ '^m(0[1-9]|10)$';", self.database), '0')
            self.assertEqual(sql("SELECT count(*) FROM pg_trigger WHERE tgname = 'album_items_position_before_insert';", self.database), '1')
            self.assertEqual(sql("SELECT count(*) FROM pg_trigger WHERE tgname = 'media_album_position_before_insert';", self.database), '0')

    def test_changed_migration_rejected(self):
        migrate(database=self.database)
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, '0001_module_schemas.sql').write_text('SELECT 42;', encoding='utf-8')
            with self.assertRaises(subprocess.CalledProcessError):
                migrate(directory, self.database)
        self.assertEqual(sql('SELECT count(*) FROM app_migrations.history;', self.database), str(len(list((ROOT / 'db/migrations').glob('*.sql')))))

    def test_seed_repeatable_preserves_changes_and_pending_verification(self):
        migrate(database=self.database)
        seed(self.database)
        sql("UPDATE account_platform.profiles SET display_name = 'Edited fixture' WHERE user_id = '10000000-0000-4000-8000-000000000001';", self.database)
        seed(self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.accounts;', self.database), '2')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.accounts WHERE state = 'pending_verification';", self.database), '2')
        self.assertEqual(sql("SELECT display_name FROM account_platform.profiles WHERE user_id = '10000000-0000-4000-8000-000000000001';", self.database), 'Edited fixture')

    def test_unprivileged_actor_cannot_read_seeded_accounts(self):
        migrate(database=self.database)
        seed(self.database)
        role = 'probe_' + uuid.uuid4().hex
        result = sql(f'''BEGIN;
CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA account_platform TO {role};
GRANT SELECT ON account_platform.accounts, account_platform.profiles TO {role};
SET LOCAL ROLE {role};
SELECT count(*) FROM account_platform.accounts;
SELECT count(*) FROM account_platform.profiles;
ROLLBACK;''', self.database)
        self.assertEqual(result.splitlines(), ['0', '0'])

    def test_profile_requires_name_and_account_deletion_does_not_cascade(self):
        migrate(database=self.database)
        seed(self.database)
        for statement in ["UPDATE account_platform.profiles SET display_name = ' ';", 'DELETE FROM account_platform.accounts;']:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profiles;', self.database), '2')

    def command_and_event(self):
        return """
INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash)
VALUES ('10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'M10', 'profile.updated', repeat('a',64));
INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
VALUES ('30000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'M10', '10000000-0000-4000-8000-000000000001', 1, 'profile.updated');
INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
VALUES ('40000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'M10', 'profile.updated', '10000000-0000-4000-8000-000000000001');
"""

    def test_domain_write_receipt_outbox_audit_rollback_together(self):
        migrate(database=self.database)
        seed(self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql("BEGIN; UPDATE account_platform.profiles SET display_name='Must roll back';" + self.command_and_event() + 'SELECT 1/0; COMMIT;', self.database)
        for table in ['command_receipts', 'outbox', 'audit_events']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};', self.database), '0')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.profiles WHERE display_name='Must roll back';", self.database), '0')

    def test_duplicate_command_cannot_create_second_event(self):
        migrate(database=self.database)
        seed(self.database)
        sql('BEGIN;' + self.command_and_event() + 'COMMIT;', self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql('BEGIN;' + self.command_and_event() + 'COMMIT;', self.database)
        for table in ['command_receipts', 'outbox', 'audit_events']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};', self.database), '1')

    def test_failure_rolls_back_schema_and_history(self):
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, '0001_failure.sql').write_text('CREATE SCHEMA rollback_probe; SELECT 1/0;', encoding='utf-8')
            with self.assertRaises(subprocess.CalledProcessError):
                migrate(directory, self.database)
        self.assertEqual(sql("SELECT count(*) FROM pg_namespace WHERE nspname IN ('rollback_probe', 'app_migrations');", self.database), '0')

    def test_session_authentication_and_revocation_boundaries(self):
        migrate(database=self.database)
        seed(self.database)
        sql('''UPDATE account_platform.accounts SET state = 'active';
INSERT INTO account_platform.sessions(id, account_id, token_hash, created_at, expires_at) VALUES
('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',repeat('a',64),now()-interval '1 minute',now()+interval '1 hour'),
('50000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002',repeat('b',64),now()-interval '1 minute',now()+interval '1 hour'),
('50000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001',repeat('c',64),now()-interval '2 hours',now()-interval '1 hour');''', self.database)
        role = 'probe_' + uuid.uuid4().hex
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f'''BEGIN; CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA app_internal TO {role}; SET LOCAL ROLE {role};
SELECT app_internal.session_actor(repeat('a',64)); COMMIT;''', self.database)
        result = sql(f'''BEGIN; CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA app_internal TO {role};
GRANT EXECUTE ON FUNCTION app_internal.session_actor(text), app_internal.revoke_session(text,uuid) TO {role};
SET LOCAL ROLE {role};
SELECT app_internal.session_actor(repeat('a',64));
SELECT app_internal.session_actor(repeat('c',64)) IS NULL;
SELECT app_internal.session_actor('invalid') IS NULL;
SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000002');
SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000001');
SELECT app_internal.session_actor(repeat('a',64)) IS NULL;
SELECT app_internal.session_actor(repeat('b',64));
SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000001');
RESET ROLE;
SELECT count(*) FROM account_platform.session_revocations;
ROLLBACK;''', self.database)
        self.assertEqual(result.splitlines(), [
            '10000000-0000-4000-8000-000000000001', 't', 't', 'f', 't', 't',
            '10000000-0000-4000-8000-000000000002', 'f', '1'])
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '0')
        for state in ['pending_verification', 'deactivated', 'deletion_requested', 'deletion_processing', 'deleted']:
            self.assertEqual(sql(f"BEGIN; UPDATE account_platform.accounts SET state = '{state}'; SELECT app_internal.session_actor(repeat('a',64)) IS NULL; ROLLBACK;", self.database), 't')
        sql("UPDATE account_platform.accounts SET state = 'active';", self.database)
        revoke = "SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000001');"
        with ThreadPoolExecutor(max_workers=2) as pool:
            attempts = [pool.submit(sql, revoke, self.database) for _ in range(2)]
            self.assertEqual(sorted(attempt.result() for attempt in attempts), ['f', 't'])
        # Fresh database connections observe committed revocation immediately.
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('a',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '1')

    def test_issuance_requires_signed_identity_and_preserves_account_state(self):
        migrate(database=self.database)
        key = secrets.token_urlsafe(48)
        sql(f"INSERT INTO app_internal.auth_verifier VALUES (true, 'https://auth.ourspace.test', '{key}');", self.database)
        account = str(uuid.uuid4())
        claims = dict(iss='https://auth.ourspace.test', aud='authenticated', role='authenticated',
                      sub=account, email='synthetic@ourspace.test', is_anonymous=False,
                      iat=int(time.time())-5, exp=int(time.time())+300)

        def token(payload, signing_key=key, algorithm='HS256'):
            def encode(value):
                return base64.urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip('=')
            body = encode({'alg': algorithm, 'typ': 'JWT'}) + '.' + encode(payload)
            signature = base64.urlsafe_b64encode(hmac.new(signing_key.encode(), body.encode(), hashlib.sha256).digest()).decode().rstrip('=')
            return body + '.' + signature

        def issue(jwt, name='Synthetic user'):
            return sql(f"SELECT app_internal.issue_verified_session('{jwt}','{name}','{uuid.uuid4()}','{secrets.token_hex(32)}');", self.database)

        for invalid in [token(claims, secrets.token_urlsafe(48)), token(claims, algorithm='none'),
                        token({**claims, 'exp': 1}), token({**claims, 'iss': 'https://wrong.test'}),
                        token({**claims, 'role': 'service_role'}), token({**claims, 'is_anonymous': True}),
                        token({**claims, 'sub': str(uuid.uuid4())}, secrets.token_urlsafe(48))]:
            with self.assertRaises(subprocess.CalledProcessError):
                issue(invalid)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.accounts;', self.database), '0')
        with self.assertRaises(subprocess.CalledProcessError):
            issue(token(claims), ' ')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.accounts;', self.database), '0')
        issue(token(claims))
        self.assertEqual(sql('SELECT account_id FROM account_platform.sessions;', self.database), account)
        enrollment = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{enrollment}','{account}');", self.database)
        issue(token(claims))  # Unverified setup does not enable MFA.
        verify = f"UPDATE account_platform.mfa_enrollments SET provider_factor_id='{uuid.uuid4()}',verified_at=clock_timestamp(),state='verified';"
        # Both requests start independently. Either issuance wins and its session
        # is revoked by verification, or verification wins and issuance denies.
        with ThreadPoolExecutor(max_workers=2) as pool:
            changing = pool.submit(sql, verify, self.database)
            logging_in = pool.submit(issue, token(claims))
            changing.result()
            try:
                logging_in.result()
            except subprocess.CalledProcessError:
                pass
        self.assertEqual(sql('SELECT count(*) FROM account_platform.sessions WHERE revoked_at IS NULL;', self.database), '0')
        for assurance in [None, 'aal1', 'aal3', 'AAL2']:
            with self.assertRaises(subprocess.CalledProcessError):
                issue(token({**claims, 'aal': assurance}))
        issue(token({**claims, 'aal': 'aal2'}))
        sql("UPDATE account_platform.mfa_enrollments SET state='cancelling';", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            issue(token(claims))
        sql("UPDATE account_platform.mfa_enrollments SET state='cancelled';", self.database)
        issue(token(claims))
        self.assertEqual(sql('SELECT security_version FROM account_platform.accounts;', self.database), '4')
        sql("UPDATE account_platform.accounts SET state='deactivated';", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            issue(token(claims))
        self.assertEqual(sql('SELECT state FROM account_platform.accounts;', self.database), 'deactivated')
        for state in ['deactivated', 'deletion_requested', 'deletion_processing', 'deleted']:
            sql(f"UPDATE account_platform.accounts SET state='{state}';", self.database)
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SELECT app_internal.begin_credential_change('{token(claims)}','{uuid.uuid4()}','{secrets.token_hex(32)}');", self.database)
            self.assertEqual(sql('SELECT state FROM account_platform.accounts;', self.database), state)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.credential_changes;', self.database), '0')


    def test_account_reactivation_cannot_resurrect_sessions(self):
        migrate(database=self.database)
        seed(self.database)
        sql('''UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.sessions(id, account_id, token_hash, created_at, last_seen, expires_at)
VALUES ('50000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001',
repeat('a',64), now()-interval '1 hour', now()-interval '1 hour', now()+interval '1 hour');''', self.database)
        self.assertEqual(sql("SELECT app_internal.authenticate_session(repeat('a',64));", self.database), '10000000-0000-4000-8000-000000000001')
        self.assertEqual(sql('SELECT last_seen > created_at FROM account_platform.sessions;', self.database), 't')
        sql("UPDATE account_platform.accounts SET state='deactivated'; UPDATE account_platform.accounts SET state='active';", self.database)
        self.assertEqual(sql("SELECT app_internal.authenticate_session(repeat('a',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.session_revocations WHERE reason='account_inactive';", self.database), '1')
        sql("UPDATE account_platform.accounts SET state='deletion_requested';", self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '1')

    def test_session_constraints_and_private_storage(self):
        migrate(database=self.database)
        seed(self.database)
        insert = """INSERT INTO account_platform.sessions(id, account_id, token_hash, created_at, expires_at)
VALUES ('50000000-0000-4000-8000-000000000001',
'10000000-0000-4000-8000-000000000001', repeat('a',64),
'2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z');"""
        sql(insert, self.database)
        for statement in [
            "UPDATE account_platform.sessions SET token_hash = 'raw-bearer-token';",
            "UPDATE account_platform.sessions SET expires_at = created_at;",
            "UPDATE account_platform.sessions SET revoked_at = created_at - interval '1 second';",
            insert.replace('50000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000002'),
        ]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        role = 'probe_' + uuid.uuid4().hex
        result = sql(f'''BEGIN;
CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA account_platform TO {role};
GRANT SELECT ON account_platform.sessions TO {role};
SET LOCAL ROLE {role};
SELECT count(*) FROM account_platform.sessions;
ROLLBACK;''', self.database)
        self.assertEqual(result, '0')
        sql("UPDATE account_platform.sessions SET revoked_at = '2026-01-01T12:00:00Z';", self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.sessions WHERE revoked_at IS NOT NULL;', self.database), '1')

    def test_m02_media_schema_private_by_default_and_versioned(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        resource,grant,space,invitation=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{resource}','M02','media','{a}');
        INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ('{resource}','Synthetic media','image/png','{a}');
        COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='media_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.can_read_resource(text,uuid) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token,key=resource):
            return sql(f"SELECT app_internal.can_read_resource(repeat('{token}',64),'{key}');",self.database)
        self.assertEqual(read('a'),'t')
        self.assertEqual(read('b'),'f')
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{resource}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(read('b'),'t')
        self.assertEqual(sql(f"SELECT version FROM media_library.media WHERE id='{resource}';",self.database),'1')
        sql(f"UPDATE media_library.media SET title='Synthetic media updated' WHERE id='{resource}';",self.database)
        self.assertEqual(sql(f"SELECT version FROM media_library.media WHERE id='{resource}';",self.database),'2')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(read('b'),'f')
        role2='media_direct_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role2} NOLOGIN; GRANT USAGE ON SCHEMA media_library TO {role2}; GRANT SELECT ON media_library.media TO {role2};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role2};'))
        result=sql(f'''BEGIN; SET LOCAL ROLE {role2}; SELECT count(*) FROM media_library.media; ROLLBACK;''',self.database)
        self.assertEqual(result,'0')
        self.assertEqual(read('a',str(uuid.uuid4())),'f')

    def test_m02_media_register_and_list_with_acl(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        space,invitation=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        command=str(uuid.uuid4())
        object_key=str(uuid.uuid4())
        def register(token='a',cmd=command,title='Synthetic photo',mime='image/png',bucket='ourspace-private',okey=object_key,size=1024,sha_expr="repeat('a',64)"):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.register_media(repeat('{token}',64),'{cmd}','{title}','{mime}','{bucket}','{okey}',{size},{sha_expr}); COMMIT;",self.database)
        role='media_reg_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),app_internal.list_media(text,integer) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def set_role():
            sql(f"SET ROLE {role};",self.database)
        def list_media(token='b',limit=50):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(row_to_json(m)),'[]'::json) FROM app_internal.list_media(repeat('{token}',64),{limit}) m; COMMIT;",self.database))
        # A registers media
        media_id=register()
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resources WHERE id='{media_id}' AND module='M02' AND kind='media';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media_id}' AND title='Synthetic photo';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media_id}' AND purpose='original';",self.database),'1')
        # Idempotent retry returns same ID
        self.assertEqual(register(),media_id)
        # Changed payload with same commandId is denied
        with self.assertRaises(subprocess.CalledProcessError): register(title='Changed title')
        # B cannot list A's media (private by default)
        self.assertEqual(len(list_media()),0)
        # Grant B viewer access
        grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{media_id}','{a}','{b}','{space}','viewer');",self.database)
        # B can now list A's media
        visible=list_media()
        self.assertEqual(len(visible),1)
        self.assertEqual(visible[0]['id'],media_id)
        self.assertEqual(visible[0]['title'],'Synthetic photo')
        self.assertEqual(visible[0]['byte_size'],1024)
        # Revoke grant hides media again
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(len(list_media()),0)
        # A can still list their own media
        visible_a=list_media(token='a')
        self.assertEqual(len(visible_a),1)
        self.assertEqual(visible_a[0]['id'],media_id)

    def test_album_trash_source_lifecycle(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Trash album',NULL);",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Keep original','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        sql(f"INSERT INTO media_library.album_items(media_id,album_id) VALUES ('{media}','{album}');",self.database)
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('e',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{album}','{a}','{b}','{space}','editor');
        COMMIT;""",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{album}');",self.database),'t')
        role='album_trash_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.trash_album(text,uuid,uuid,bigint,boolean),app_internal.trash_media(text,uuid,uuid,bigint,boolean),app_internal.restore_trashed_item(text,uuid,uuid),app_internal.purge_trashed_item(text,uuid,uuid),app_internal.purge_expired_trashed_items(text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def trash(version=1,command=None,token='a',confirmed='true'):
            return sql(f"SET ROLE {role}; SELECT app_internal.trash_album(repeat('{token}',64),'{command or uuid.uuid4()}','{album}',{version},{confirmed});",self.database)
        def transition(item,action='restore',command=None,token='a'):
            return sql(f"SET ROLE {role}; SELECT app_internal.{action}_trashed_item(repeat('{token}',64),'{command or uuid.uuid4()}','{item}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): trash(confirmed='false')
        with self.assertRaises(subprocess.CalledProcessError): trash(token='b')
        with self.assertRaises(subprocess.CalledProcessError): trash(version=99)
        command=str(uuid.uuid4())
        item=trash(command=command)
        self.assertEqual(trash(command=command),item)
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.trashed_items WHERE source_id='{album}';",self.database),'1')
        self.assertEqual(sql(f"SELECT expires_at-trashed_at=interval '30 days' FROM account_platform.trashed_items WHERE id='{item}';",self.database),'t')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('a',64),'{album}');",self.database),'f')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): transition(item,token='b')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{album}' AND revoked_at IS NULL;",self.database)
        restore_command=str(uuid.uuid4())
        self.assertEqual(transition(item,command=restore_command),item)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{album}');",self.database),'f')
        self.assertEqual(transition(item,command=restore_command),item)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('a',64),'{album}');",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError): transition(item,'purge')
        self.assertEqual(trash(command=command),item)
        self.assertEqual(sql(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{album}';",self.database),'t')
        item2=trash(version=3)
        sql(f"UPDATE account_platform.trashed_items SET expires_at=now()-interval '1 second' WHERE id='{item2}';",self.database)
        expired_media=sql(f"SET ROLE {role}; SELECT app_internal.trash_media(repeat('a',64),'{uuid.uuid4()}','{media}',1,true);",self.database)
        sql(f"UPDATE account_platform.trashed_items SET expires_at=now()-interval '1 second' WHERE id='{expired_media}';",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.purge_expired_trashed_items(repeat('a',64));",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.albums WHERE id='{album}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{expired_media}';",self.database),'trashed')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{media}';",self.database),'t')

    def test_m02_media_trash_source_lifecycle(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Restorable media','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        role='media_trash_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.trash_media(text,uuid,uuid,bigint,boolean),app_internal.restore_trashed_item(text,uuid,uuid),app_internal.purge_trashed_item(text,uuid,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def trash(version=1,command=None,token='a',confirmed='true'):
            return sql(f"SET ROLE {role}; SELECT app_internal.trash_media(repeat('{token}',64),'{command or uuid.uuid4()}','{media}',{version},{confirmed});",self.database)
        def transition(item,action='restore',command=None,token='a'):
            return sql(f"SET ROLE {role}; SELECT app_internal.{action}_trashed_item(repeat('{token}',64),'{command or uuid.uuid4()}','{item}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): trash(confirmed='false')
        with self.assertRaises(subprocess.CalledProcessError): trash(token='b')
        with self.assertRaises(subprocess.CalledProcessError): trash(version=99)
        command=str(uuid.uuid4())
        item=trash(command=command)
        self.assertEqual(trash(command=command),item)
        self.assertEqual(sql(f"SELECT source_type FROM account_platform.trashed_items WHERE id='{item}';",self.database),'media')
        self.assertEqual(sql(f"SELECT expires_at-trashed_at=interval '30 days' FROM account_platform.trashed_items WHERE id='{item}';",self.database),'t')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('a',64),'{media}');",self.database),'f')
        with self.assertRaises(subprocess.CalledProcessError): transition(item,token='b')
        restore_command=str(uuid.uuid4())
        self.assertEqual(transition(item,command=restore_command),item)
        self.assertEqual(transition(item,command=restore_command),item)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('a',64),'{media}');",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError): transition(item,'purge')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')

    def test_m02_media_export_request_acl_and_idempotency(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Export fixture','image/jpeg','media','{uuid.uuid4()}',128,repeat('a',64));",self.database)
        role='media_export_probe_'+uuid.uuid4().hex
        functions='app_internal.create_media_export_request(text,uuid,text,uuid,uuid[]),app_internal.list_media_export_requests(text)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def create(token='a',command_id=command,media_id=media,scope='selection',album='NULL',ids=None):
            selection=f"ARRAY['{media_id}'::uuid]" if ids is None else ids
            return sql(f"SET ROLE {role}; SELECT app_internal.create_media_export_request(repeat('{token}',64),'{command_id}','{scope}',{album},{selection});",self.database)
        job=create()
        self.assertEqual(create(),job)
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{job}';",self.database),'queued')
        self.assertEqual(sql(f"SELECT item_count FROM media_library.media_export_jobs WHERE id='{job}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}' AND action='media.export.request';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}' AND event_type='media.export.requested';",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_media_export_requests(repeat('b',64));",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            create(command_id=str(uuid.uuid4()),token='b')
        with self.assertRaises(subprocess.CalledProcessError):
            create(command_id=command,media_id=str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError):
            create(command_id=str(uuid.uuid4()),ids=f"ARRAY['{media}'::uuid,'{media}'::uuid]")

        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download)
VALUES ('{grant}','{media}','{owner}','{partner}','{space}','viewer',false);
COMMIT;""",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            create(token='b',command_id=str(uuid.uuid4()))
        sql(f"UPDATE account_platform.resource_grants SET can_download=true WHERE id='{grant}';",self.database)
        partner_job=create(token='b',command_id=str(uuid.uuid4()))
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{partner_job}';",self.database),'queued')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{partner_job}';",self.database),'queued')
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','media_library.media_export_jobs','SELECT');",self.database),'f')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_media_export_requests(repeat('a',64));",self.database),'1')
    def test_m02_media_export_worker_lease_and_acl_recheck(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Worker source','image/jpeg','media','{uuid.uuid4()}',128,repeat('a',64));",self.database)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download)
VALUES ('{grant}','{media}','{owner}','{partner}','{space}','viewer',true);
COMMIT;""",self.database)
        job=sql(f"SELECT app_internal.create_media_export_request(repeat('b',64),'{uuid.uuid4()}','selection',NULL,ARRAY['{media}'::uuid]);",self.database)
        role='media_export_worker_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.claim_media_export_job(integer),app_internal.resolve_media_export_source(uuid,uuid,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        claim=f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text||':'||attempt_count::text FROM app_internal.claim_media_export_job(60);"
        claimed=sql(claim,self.database)
        claimed_job,lease,attempt=claimed.split(':')
        self.assertEqual(claimed_job,job)
        self.assertEqual(attempt,'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.claim_media_export_job(60);",self.database),'0')
        source=f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_media_export_source('{job}','{lease}','{media}');"
        self.assertEqual(sql(source,self.database),'1')
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{job}';",self.database),'processing')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.claim_media_export_job(301);",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(sql(source,self.database),'0')
        sql(f"UPDATE media_library.media_export_jobs SET lease_expires_at=clock_timestamp()-interval '1 second' WHERE id='{job}';",self.database)
        reclaimed=sql(claim,self.database)
        claimed_job2,lease2,attempt2=reclaimed.split(':')
        self.assertEqual(claimed_job2,job)
        self.assertNotEqual(lease2,lease)
        self.assertEqual(attempt2,'2')
        self.assertEqual(sql(source,self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_media_export_source('{job}','{lease2}','{media}');",self.database),'0')
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','media_library.media_export_jobs','SELECT');",self.database),'f')

    def test_m02_media_export_source_includes_only_authorized_metadata(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Metadata source','image/jpeg','media','{uuid.uuid4()}',128,repeat('a',64));",self.database)
        sql(f"SELECT app_internal.update_media_memory_date(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,(SELECT version FROM media_library.media WHERE id='{media}'),'2024-05-06'::date);",self.database)
        sql(f"SELECT app_internal.update_media_tags(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,(SELECT version FROM media_library.media WHERE id='{media}'),ARRAY['anniversary']);",self.database)
        tag_id=sql(f"SELECT id FROM media_library.tags WHERE owner_id='{owner}' AND value='anniversary';",self.database)
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Authorized album',NULL);",self.database)
        sql(f"SELECT app_internal.add_media_to_album(repeat('a',64),'{uuid.uuid4()}','{album}','{media}');",self.database)
        job=sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','album','{album}',ARRAY[]::uuid[]);",self.database)
        role='media_export_metadata_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.claim_media_export_job(integer),app_internal.resolve_media_export_source(uuid,uuid,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        claimed=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        claimed_job,lease=claimed.split(':')
        self.assertEqual(claimed_job,job)
        projection=f"SET ROLE {role}; SELECT coalesce(album_title,'NULL')||'|'||memory_date||'|'||(tags->0->>'id')||'|'||(tags->0->>'value') FROM app_internal.resolve_media_export_source('{job}','{lease}','{media}');"
        self.assertEqual(sql(projection,self.database),f'Authorized album|2024-05-06|{tag_id}|anniversary')
        sql(f"UPDATE account_platform.resources SET access_mode='conditional' WHERE id='{album}';",self.database)
        self.assertEqual(sql(projection,self.database),f'NULL|2024-05-06|{tag_id}|anniversary')

    def test_m02_library_export_snapshots_all_downloadable_media_across_albums(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        created=sql(f"""WITH media AS (
  SELECT app_internal.register_media(repeat('a',64),gen_random_uuid(),'Library item '||n,
    'image/jpeg','media',gen_random_uuid(),128,repeat('a',64)) id
  FROM generate_series(1,1005) n
)
SELECT string_agg(id::text,',' ORDER BY id) FROM media;""",self.database)
        media_ids=created.split(',')
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Library fixture album',NULL);",self.database)
        sql(f"SELECT app_internal.add_media_to_album(repeat('a',64),'{uuid.uuid4()}','{album}','{media_ids[0]}');",self.database)
        private=sql(f"SELECT app_internal.register_media(repeat('b',64),'{uuid.uuid4()}','Partner private media','image/jpeg','media','{uuid.uuid4()}',128,repeat('b',64));",self.database)
        command=str(uuid.uuid4())
        def create(command_id=command):
            return sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{command_id}','library',NULL,ARRAY[]::uuid[],'[]'::jsonb);",self.database)
        job=create()
        self.assertEqual(create(),job)
        snapshot=sql(f"""SELECT j.item_count::text||':'||count(i.media_id)::text||':'||bool_and(r.owner_id='{owner}')::text
  ||':'||bool_or(i.media_id='{private}')::text
  ||':'||bool_or(i.media_id='{media_ids[0]}')::text
  ||':'||bool_or(i.media_id='{media_ids[1]}')::text
FROM media_library.media_export_jobs j JOIN media_library.media_export_items i ON i.job_id=j.id
JOIN account_platform.resources r ON r.id=i.media_id WHERE j.id='{job}' GROUP BY j.id;""",self.database)
        self.assertEqual(snapshot,'1005:1005:true:false:true:true')
        self.assertEqual(sql(f"SELECT scope||':'||item_count||':'||cardinality(media_ids) FROM media_library.media_export_jobs WHERE id='{job}';",self.database),'library:1005:0')
        role='library_export_parts_probe_'+uuid.uuid4().hex
        functions='app_internal.claim_media_export_job(integer),app_internal.list_media_export_snapshot_page(uuid,uuid,bigint,integer),app_internal.complete_media_export_library_part(uuid,uuid,integer,uuid,bigint,text,uuid[],uuid[],bigint,timestamptz),app_internal.read_media_export_artifact_part(text,uuid,integer),app_internal.list_media_export_progress(text)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        claim=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        claimed_job,lease=claim.split(':')
        self.assertEqual(claimed_job,job)
        snapshot_ids=[]
        after=0
        while True:
            page=sql(f"SET ROLE {role}; SELECT coalesce(string_agg(ordinal::text||'='||media_id::text,',' ORDER BY ordinal),'') FROM app_internal.list_media_export_snapshot_page('{job}','{lease}',{after},200);",self.database)
            if not page:
                break
            rows=[item.split('=') for item in page.split(',')]
            snapshot_ids.extend(media_id for _,media_id in rows)
            after=int(rows[-1][0])
        self.assertEqual(len(snapshot_ids),1005)
        self.assertEqual(len(set(snapshot_ids)),1005)
        self.assertEqual(snapshot_ids[0],sql(f"SELECT media_id::text FROM media_library.media_export_items WHERE job_id='{job}' AND ordinal=1;",self.database))
        object_one=str(uuid.uuid4()); object_two=str(uuid.uuid4())
        first_ids='ARRAY['+','.join(f"'{media_id}'::uuid" for media_id in snapshot_ids[:1000])+']'
        second_ids='ARRAY['+','.join(f"'{media_id}'::uuid" for media_id in snapshot_ids[1000:])+']'
        first=f"SET ROLE {role}; SELECT app_internal.complete_media_export_library_part('{job}','{lease}',1,'{object_one}',512,repeat('d',64), {first_ids},ARRAY[]::uuid[],1000,clock_timestamp()+interval '1 hour');"
        second=f"SET ROLE {role}; SELECT app_internal.complete_media_export_library_part('{job}','{lease}',2,'{object_two}',256,repeat('e',64), {second_ids},ARRAY[]::uuid[],1005,clock_timestamp()+interval '1 hour');"
        self.assertEqual(sql(first,self.database),'t')
        self.assertEqual(sql(second,self.database),'t')
        self.assertEqual(sql(first,self.database),'t')
        self.assertEqual(sql(f"SELECT status||':'||item_count||':'||exported_count||':'||skipped_count FROM media_library.media_export_jobs WHERE id='{job}';",self.database),'completed:1005:1005:0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_media_export_artifact_part(repeat('a',64),'{job}',1);",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT jsonb_array_length(parts)::text||':'||item_count::text||':'||exported_count::text FROM app_internal.list_media_export_progress(repeat('a',64)) WHERE id='{job}';",self.database),'2:1005:1005')
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media_ids[0]}';",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_media_export_artifact_part(repeat('a',64),'{job}',1);",self.database),'0')
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','media_library.media_export_items','SELECT');",self.database),'f')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','library',NULL,ARRAY['{media_ids[0]}'::uuid],'[]'::jsonb);",self.database)

    def test_m02_failed_library_part_is_terminal_and_orphan_cleanup_is_fenced(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        invitation,space=str(uuid.uuid4()),str(uuid.uuid4())
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{partner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{owner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{partner}',1),('{space}','{owner}',2);
COMMIT;""",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('b',64),'{uuid.uuid4()}','Cleanup source','image/jpeg','media','{uuid.uuid4()}',128,repeat('a',64));",self.database)
        grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download) VALUES ('{grant}','{media}','{partner}','{owner}','{space}','viewer',true);",self.database)
        role='library_part_cleanup_probe_'+uuid.uuid4().hex
        functions='app_internal.create_media_export_request(text,uuid,text,uuid,uuid[],jsonb),app_internal.cancel_media_export_request(text,uuid),app_internal.claim_media_export_job(integer),app_internal.complete_media_export_library_part(uuid,uuid,integer,uuid,bigint,text,uuid[],uuid[],bigint,timestamptz),app_internal.fail_media_export_library_part(uuid,uuid,uuid),app_internal.claim_media_export_orphan_cleanup(integer),app_internal.finish_media_export_orphan_cleanup(uuid,uuid,uuid),app_internal.read_media_export_artifact_part(text,uuid,integer)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        failed_job=sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','library',NULL,ARRAY[]::uuid[],'[]'::jsonb);",self.database)
        claim=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        claimed_job,lease=claim.split(':')
        self.assertEqual(claimed_job,failed_job)
        orphan=str(uuid.uuid4())
        rejected=f"SET ROLE {role}; SELECT app_internal.complete_media_export_library_part('{failed_job}','{lease}',1,'{orphan}',512,repeat('d',64),ARRAY['{media}'::uuid],ARRAY[]::uuid[],1,clock_timestamp()+interval '1 hour');"
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(rejected,self.database)
        fail=f"SET ROLE {role}; SELECT app_internal.fail_media_export_library_part('{failed_job}','{lease}','{orphan}');"
        self.assertEqual(sql(fail,self.database),'t')
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{failed_job}';",self.database),'failed')
        cleanup=sql(f"SET ROLE {role}; SELECT job_id::text||':'||object_key::text||':'||cleanup_token::text FROM app_internal.claim_media_export_orphan_cleanup(10);",self.database)
        cleanup_job,cleanup_object,cleanup_token=cleanup.split(':')
        self.assertEqual((cleanup_job,cleanup_object),(failed_job,orphan))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.finish_media_export_orphan_cleanup('{cleanup_job}','{cleanup_object}','{cleanup_token}');",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_export_orphan_cleanup WHERE object_key='{orphan}';",self.database),'0')

        owner_media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Committed source','image/jpeg','media','{uuid.uuid4()}',128,repeat('b',64));",self.database)
        completed_job=sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','library',NULL,ARRAY[]::uuid[],'[]'::jsonb);",self.database)
        claim=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        claimed_job,completed_lease=claim.split(':')
        self.assertEqual(claimed_job,completed_job)
        committed_object=str(uuid.uuid4())
        complete=f"SET ROLE {role}; SELECT app_internal.complete_media_export_library_part('{completed_job}','{completed_lease}',1,'{committed_object}',512,repeat('d',64),ARRAY['{owner_media}'::uuid],ARRAY[]::uuid[],1,clock_timestamp()+interval '1 hour');"
        self.assertEqual(sql(complete,self.database),'t')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.fail_media_export_library_part('{completed_job}','{completed_lease}','{committed_object}');",self.database),'f')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_export_orphan_cleanup WHERE object_key='{committed_object}';",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_media_export_artifact_part(repeat('a',64),'{completed_job}',1);",self.database),'1')

        cancelled_job=sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','library',NULL,ARRAY[]::uuid[],'[]'::jsonb);",self.database)
        claim=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        claimed_job,cancelled_lease=claim.split(':')
        self.assertEqual(claimed_job,cancelled_job)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.cancel_media_export_request(repeat('a',64),'{cancelled_job}');",self.database),'t')
        cancelled_object=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.fail_media_export_library_part('{cancelled_job}','{cancelled_lease}','{cancelled_object}');",self.database),'t')
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{cancelled_job}';",self.database),'cancelled')
        cleanup=sql(f"SET ROLE {role}; SELECT job_id::text||':'||object_key::text||':'||cleanup_token::text FROM app_internal.claim_media_export_orphan_cleanup(10);",self.database)
        cleanup_job,cleanup_object,cleanup_token=cleanup.split(':')
        self.assertEqual((cleanup_job,cleanup_object),(cancelled_job,cancelled_object))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.finish_media_export_orphan_cleanup('{cleanup_job}','{cleanup_object}','{cleanup_token}');",self.database),'t')

    def test_m02_media_export_cancellation_is_actor_scoped_and_fenced(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Cancellation source','image/png','media','{uuid.uuid4()}',5,repeat('a',64));",self.database)
        role='media_export_cancel_probe_'+uuid.uuid4().hex
        functions='app_internal.cancel_media_export_request(text,uuid),app_internal.claim_media_export_job(integer),app_internal.record_media_export_progress(uuid,uuid,bigint,bigint),app_internal.complete_media_export_job(uuid,uuid,uuid,bigint,text,uuid[],timestamptz),app_internal.can_remove_cancelled_media_export_artifact(uuid,uuid),app_internal.read_media_export_artifact(text,uuid)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def create():
            return sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','selection',NULL,ARRAY['{media}'::uuid]);",self.database)
        def cancel(job,token='a'):
            return sql(f"SET ROLE {role}; SELECT app_internal.cancel_media_export_request(repeat('{token}',64),'{job}');",self.database)

        queued=create()
        self.assertEqual(cancel(queued,'b'),'f')
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{queued}';",self.database),'queued')
        self.assertEqual(cancel(queued),'t')
        self.assertEqual(cancel(queued),'t')
        self.assertEqual(sql(f"SELECT status||':'||coalesce(lease_token::text,'none') FROM media_library.media_export_jobs WHERE id='{queued}';",self.database),'cancelled:none')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.claim_media_export_job(60);",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.can_remove_cancelled_media_export_artifact('{queued}','{uuid.uuid4()}');",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{queued}' AND action='media.export.cancel';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{queued}' AND event_type='media.export.cancelled';",self.database),'1')

        processing=create()
        claimed=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        claimed_job,lease=claimed.split(':')
        self.assertEqual(claimed_job,processing)
        self.assertEqual(cancel(processing),'t')
        self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{processing}';",self.database),'cancelled')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.record_media_export_progress('{processing}','{lease}',0,0);",self.database)
        artifact=str(uuid.uuid4())
        completion=f"SET ROLE {role}; SELECT app_internal.complete_media_export_job('{processing}','{lease}','{artifact}',512,repeat('d',64),ARRAY['{media}'::uuid],clock_timestamp()+interval '1 hour');"
        with self.assertRaises(subprocess.CalledProcessError): sql(completion,self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_export_artifacts WHERE job_id='{processing}';",self.database),'0')

        completed=create()
        claim=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        completed_job,completed_lease=claim.split(':')
        self.assertEqual(completed_job,completed)
        completed_object=str(uuid.uuid4())
        completion=f"SET ROLE {role}; SELECT app_internal.complete_media_export_job('{completed}','{completed_lease}','{completed_object}',512,repeat('e',64),ARRAY['{media}'::uuid],clock_timestamp()+interval '1 hour');"
        self.assertEqual(sql(completion,self.database),'t')
        self.assertEqual(cancel(completed),'f')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_media_export_artifact(repeat('a',64),'{completed}');",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')

    def test_m02_media_export_stale_upload_is_reclaimed_and_queued_for_cleanup(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Stale upload fixture','image/png','media','{uuid.uuid4()}',5,repeat('a',64));",self.database)
        job=sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','selection',NULL,ARRAY['{media}'::uuid],'[]'::jsonb);",self.database)
        role='media_export_stale_upload_probe_'+uuid.uuid4().hex
        functions='app_internal.claim_media_export_job(integer),app_internal.record_media_export_progress(uuid,uuid,bigint,bigint),app_internal.complete_media_export_job(uuid,uuid,uuid,bigint,text,uuid[],timestamptz),app_internal.queue_media_export_orphan_cleanup(uuid,uuid),app_internal.claim_media_export_orphan_cleanup(integer),app_internal.finish_media_export_orphan_cleanup(uuid,uuid,uuid)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))

        first=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(120);",self.database)
        first_job,old_lease=first.split(':')
        self.assertEqual(first_job,job)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.record_media_export_progress('{job}','{old_lease}',1,0);",self.database),'t')
        self.assertEqual(sql("SELECT lease_expires_at>clock_timestamp()+interval '110 seconds' FROM media_library.media_export_jobs WHERE status='processing';",self.database),'t')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.claim_media_export_job(120);",self.database),'0')

        sql(f"UPDATE media_library.media_export_jobs SET lease_expires_at=clock_timestamp()-interval '1 second' WHERE id='{job}';",self.database)
        second=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(120);",self.database)
        second_job,new_lease=second.split(':')
        self.assertEqual(second_job,job)
        self.assertNotEqual(new_lease,old_lease)
        object_key=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.complete_media_export_job('{job}','{old_lease}','{object_key}',512,repeat('d',64),ARRAY['{media}'::uuid],clock_timestamp()+interval '1 hour');",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.queue_media_export_orphan_cleanup('{job}','{object_key}');",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_export_artifacts WHERE job_id='{job}' AND object_key='{object_key}';",self.database),'0')
        cleanup=sql(f"SET ROLE {role}; SELECT job_id::text||':'||object_key::text||':'||cleanup_token::text FROM app_internal.claim_media_export_orphan_cleanup(10);",self.database)
        cleanup_job,cleanup_object,cleanup_token=cleanup.split(':')
        self.assertEqual((cleanup_job,cleanup_object),(job,object_key))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.finish_media_export_orphan_cleanup('{job}','{object_key}','{cleanup_token}');",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_export_orphan_cleanup WHERE job_id='{job}' AND object_key='{object_key}';",self.database),'0')

    def test_m02_media_export_artifact_acl_at_completion_and_delivery(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Artifact fixture','image/png','media','{uuid.uuid4()}',5,repeat('a',64));",self.database)
        recipe=json.dumps({'version':1,'rotate':90,'flipHorizontal':False,'flipVertical':False,'brightness':1,'contrast':1,'saturation':1})
        variant_reservation=json.loads(sql(f"SELECT row_to_json(v) FROM app_internal.begin_media_variant(repeat('a',64),'{uuid.uuid4()}','{media}',1,NULL,'{recipe}'::jsonb) v;",self.database))
        variant=variant_reservation['variant_id']
        self.assertEqual(sql(f"SELECT app_internal.finalize_media_variant(repeat('a',64),'{uuid.uuid4()}','{variant}',4,repeat('e',64));",self.database),variant)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download)
VALUES ('{grant}','{media}','{owner}','{partner}','{space}','viewer',true);
COMMIT;""",self.database)
        variant_choices=json.dumps([{'mediaId':media,'variantId':variant}])
        request_command=str(uuid.uuid4())
        job=sql(f"SELECT app_internal.create_media_export_request(repeat('b',64),'{request_command}','selection',NULL,ARRAY['{media}'::uuid],'{variant_choices}'::jsonb);",self.database)
        self.assertEqual(sql(f"SELECT app_internal.create_media_export_request(repeat('b',64),'{request_command}','selection',NULL,ARRAY['{media}'::uuid],'{variant_choices}'::jsonb);",self.database),job)
        self.assertEqual(sql(f"SELECT variant_id::text FROM app_internal.list_media_export_variant_choices(repeat('b',64),ARRAY['{media}'::uuid]);",self.database),variant)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.create_media_export_request(repeat('b',64),'{request_command}','selection',NULL,ARRAY['{media}'::uuid],'[]'::jsonb);",self.database)
        role='media_export_artifact_probe_'+uuid.uuid4().hex
        functions='app_internal.claim_media_export_job(integer),app_internal.resolve_media_export_source(uuid,uuid,uuid),app_internal.record_media_export_progress(uuid,uuid,bigint,bigint),app_internal.complete_media_export_job(uuid,uuid,uuid,bigint,text,uuid[],timestamptz),app_internal.read_media_export_artifact(text,uuid),app_internal.list_media_export_progress(text)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        claimed=sql(f"SET ROLE {role}; SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(60);",self.database)
        claimed_job,lease=claimed.split(':')
        self.assertEqual(claimed_job,job)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_media_export_source('{job}','{lease}','{media}');",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT source_variant_id::text||':'||mime_type FROM app_internal.resolve_media_export_source('{job}','{lease}','{media}');",self.database),f'{variant}:image/png')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.record_media_export_progress('{job}','{lease}',1,0);",self.database),'t')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT exported_count::text||':'||skipped_count::text FROM app_internal.list_media_export_progress(repeat('b',64)) WHERE id='{job}';",self.database),'1:0')
        lease_after=sql(f"SELECT lease_expires_at>now()+interval '110 seconds' FROM media_library.media_export_jobs WHERE id='{job}';",self.database)
        self.assertEqual(lease_after,'t')
        artifact=str(uuid.uuid4())
        artifact_expires=sql("SELECT (clock_timestamp()+interval '1 hour')::text;",self.database)
        completion=f"SET ROLE {role}; SELECT app_internal.complete_media_export_job('{job}','{lease}','{artifact}',512,repeat('d',64),ARRAY['{media}'::uuid],'{artifact_expires}'::timestamptz);"
        expires=sql(completion,self.database)
        self.assertEqual(expires,'t')
        self.assertEqual(sql(completion,self.database),'t')
        self.assertEqual(sql(f"SELECT status||':'||exported_count||':'||skipped_count FROM media_library.media_export_jobs WHERE id='{job}';",self.database),'completed:1:0')
        delivered=sql(f"SET ROLE {role}; SELECT bucket||':'||object_key::text||':'||byte_size::text FROM app_internal.read_media_export_artifact(repeat('b',64),'{job}');",self.database)
        self.assertEqual(delivered,f'media-exports:{artifact}:512')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_media_export_artifact(repeat('a',64),'{job}');",self.database),'0')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_media_export_artifact(repeat('b',64),'{job}');",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_media_export_progress(repeat('a',64)) WHERE id='{job}';",self.database),'0')
        sql(f"UPDATE media_library.media_export_artifacts SET expires_at=clock_timestamp()-interval '1 second' WHERE job_id='{job}';",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT status||':'||(expires_at<=clock_timestamp())::text FROM app_internal.list_media_export_progress(repeat('b',64)) WHERE id='{job}';",self.database),'expired:true')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_media_export_artifact(repeat('b',64),'{job}');",self.database),'0')
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','media_library.media_export_artifacts','SELECT');",self.database),'f')

    def test_m02_expired_export_artifact_cleanup_is_bounded_and_retryable(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)

        def completed_artifact(expired):
            media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Cleanup source','image/png','media','{uuid.uuid4()}',5,repeat('a',64));",self.database)
            job=sql(f"SELECT app_internal.create_media_export_request(repeat('a',64),'{uuid.uuid4()}','selection',NULL,ARRAY['{media}'::uuid],'[]'::jsonb);",self.database)
            claimed=sql(f"SELECT job_id::text||':'||lease_token::text FROM app_internal.claim_media_export_job(120);",self.database)
            claimed_job,lease=claimed.split(':')
            self.assertEqual(claimed_job,job)
            object_key=str(uuid.uuid4())
            self.assertEqual(sql(f"SELECT app_internal.complete_media_export_job('{job}','{lease}','{object_key}',5,repeat('b',64),ARRAY['{media}'::uuid],clock_timestamp()+interval '1 hour');",self.database),'t')
            if expired:
                sql(f"UPDATE media_library.media_export_artifacts SET expires_at=clock_timestamp()-interval '1 second' WHERE job_id='{job}';",self.database)
            return job,media,object_key

        expired_one=completed_artifact(True)
        expired_two=completed_artifact(True)
        active=completed_artifact(False)
        with self.assertRaises(subprocess.CalledProcessError):
            sql("SELECT count(*) FROM app_internal.claim_expired_media_export_artifacts(0);",self.database)
        probe='media_cleanup_unprivileged_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {probe} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {probe};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {probe};'))
        for signature in (
            'app_internal.claim_expired_media_export_artifacts(integer)',
            'app_internal.finish_expired_media_export_artifact_cleanup(uuid,integer,uuid)',
            'app_internal.release_expired_media_export_artifact_cleanup(uuid,integer,uuid)',
        ):
            self.assertEqual(sql(f"SELECT has_function_privilege('{probe}','{signature}','EXECUTE');",self.database),'f')

        claim_sql="SELECT coalesce(json_agg(row_to_json(c)),'[]'::json)::text FROM app_internal.claim_expired_media_export_artifacts(1) c;"
        with ThreadPoolExecutor(max_workers=2) as pool:
            first_future=pool.submit(sql,claim_sql,self.database)
            second_future=pool.submit(sql,claim_sql,self.database)
            first=json.loads(first_future.result())
            second=json.loads(second_future.result())
        self.assertEqual(len(first),1)
        self.assertEqual(len(second),1)
        self.assertNotEqual(first[0]['object_key'],second[0]['object_key'])

        failed=first[0]
        finished=second[0]
        self.assertEqual(sql(f"SELECT app_internal.release_expired_media_export_artifact_cleanup('{failed['job_id']}',{failed['part_number']},'{failed['cleanup_token']}');",self.database),'t')
        self.assertEqual(sql(f"SELECT app_internal.finish_expired_media_export_artifact_cleanup('{finished['job_id']}',{finished['part_number']},'{finished['cleanup_token']}');",self.database),'t')
        self.assertEqual(sql(f"SELECT app_internal.finish_expired_media_export_artifact_cleanup('{finished['job_id']}',{finished['part_number']},'{finished['cleanup_token']}');",self.database),'f')
        retry=json.loads(sql(claim_sql,self.database))
        self.assertEqual(len(retry),1)
        self.assertEqual(retry[0]['job_id'],failed['job_id'])
        self.assertNotEqual(retry[0]['cleanup_token'],failed['cleanup_token'])
        self.assertEqual(sql(f"SELECT app_internal.finish_expired_media_export_artifact_cleanup('{retry[0]['job_id']}',{retry[0]['part_number']},'{retry[0]['cleanup_token']}');",self.database),'t')

        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_export_artifacts WHERE job_id IN ('{expired_one[0]}','{expired_two[0]}');",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_export_artifacts WHERE job_id='{active[0]}' AND expires_at>clock_timestamp();",self.database),'1')
        for job,media,_ in (expired_one,expired_two,active):
            self.assertEqual(sql(f"SELECT status FROM media_library.media_export_jobs WHERE id='{job}';",self.database),'completed')
            self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')
        self.assertEqual(sql(f"SELECT bucket||':'||object_key::text FROM app_internal.read_media_export_artifact(repeat('a',64),'{active[0]}');",self.database),f'media-exports:{active[2]}')

    def test_m02_media_variant_reservation_finalize_and_acl(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Variant source','image/jpeg','media','{uuid.uuid4()}',128,repeat('a',64));",self.database)
        source=sql(f"SELECT id FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database)
        original=sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE id='{source}';",self.database)
        role='media_variant_'+uuid.uuid4().hex
        functions='app_internal.begin_media_variant(text,uuid,uuid,bigint,uuid,jsonb),app_internal.finalize_media_variant(text,uuid,uuid,bigint,text),app_internal.list_media_variants(text,uuid),app_internal.resolve_media_variant(text,uuid),app_internal.resolve_readable_binary(text,uuid)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        recipe='{"version":1,"rotate":90,"flipHorizontal":false,"flipVertical":false,"brightness":1,"contrast":1,"saturation":1}'
        begin_command=str(uuid.uuid4())
        def begin(command=begin_command,version=1,token='a',recipe_value=recipe):
            return sql(f"SET ROLE {role}; SELECT row_to_json(v) FROM app_internal.begin_media_variant(repeat('{token}',64),'{command}','{media}',{version},NULL,'{recipe_value}'::jsonb) v;",self.database)
        with self.assertRaises(subprocess.CalledProcessError): begin(recipe_value='{"version":1}')
        with self.assertRaises(subprocess.CalledProcessError): begin(version=99,command=str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError): begin(token='b',command=str(uuid.uuid4()))
        reservation=begin()
        self.assertEqual(begin(),reservation)
        reservation_data=json.loads(reservation)
        variant=reservation_data['variant_id']
        self.assertEqual(reservation_data['source_mime_type'],'image/jpeg')
        self.assertEqual(reservation_data['source_byte_size'],128)
        self.assertEqual(reservation_data['source_sha256'],'a'*64)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_readable_binary(repeat('a',64),'{variant}');",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_media_variant(repeat('a',64),'{variant}');",self.database),'0')
        finalize_command=str(uuid.uuid4())
        def finalize(command=finalize_command,token='a',size=64,digest='b'*64):
            return sql(f"SET ROLE {role}; SELECT app_internal.finalize_media_variant(repeat('{token}',64),'{command}','{variant}',{size},'{digest}');",self.database)
        self.assertEqual(finalize(),variant)
        self.assertEqual(finalize(),variant)
        self.assertEqual(begin(),reservation)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_media_variants(repeat('a',64),'{media}');",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT id FROM app_internal.resolve_media_variant(repeat('a',64),'{variant}');",self.database),variant)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_media_variant(repeat('b',64),'{variant}');",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT purpose FROM app_internal.resolve_readable_binary(repeat('a',64),'{variant}');",self.database),'variant')
        self.assertEqual(sql(f"SELECT row_to_json(b) FROM app_internal.binary_objects b WHERE id='{source}';",self.database),original)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{finalize_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{finalize_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): finalize(digest='c'*64)

        pending_command=str(uuid.uuid4())
        pending=json.loads(begin(command=pending_command))['variant_id']
        sql(f"UPDATE media_library.media SET title='Changed while editing' WHERE id='{media}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.finalize_media_variant(repeat('a',64),'{uuid.uuid4()}','{pending}',32,repeat('c',64));",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE id='{pending}';",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.resolve_readable_binary(repeat('a',64),'{pending}');",self.database),'0')

    def test_m02_media_variant_editor_role_and_revocation(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Shared variant','image/jpeg','media','{uuid.uuid4()}',128,repeat('d',64));",self.database)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('e',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{media}','{a}','{b}','{space}','viewer');
COMMIT;""",self.database)
        role='media_variant_acl_'+uuid.uuid4().hex
        functions='app_internal.begin_media_variant(text,uuid,uuid,bigint,uuid,jsonb),app_internal.finalize_media_variant(text,uuid,uuid,bigint,text),app_internal.list_media_variants(text,uuid)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        recipe='{"version":1,"rotate":0,"flipHorizontal":false,"flipVertical":false,"brightness":1,"contrast":1,"saturation":1}'
        def begin(token,command):
            return sql(f"SET ROLE {role}; SELECT variant_id FROM app_internal.begin_media_variant(repeat('{token}',64),'{command}','{media}',1,NULL,'{recipe}'::jsonb);",self.database)
        with self.assertRaises(subprocess.CalledProcessError): begin('b',str(uuid.uuid4()))
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor');",self.database)
        pending=begin('b',str(uuid.uuid4()))
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND grantee_id='{b}' AND revoked_at IS NULL;",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.finalize_media_variant(repeat('b',64),'{uuid.uuid4()}','{pending}',64,repeat('f',64));",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE id='{pending}';",self.database),'0')
        owner_variant=sql(f"SET ROLE {role}; SELECT variant_id FROM app_internal.begin_media_variant(repeat('a',64),'{uuid.uuid4()}','{media}',1,NULL,'{recipe}'::jsonb);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.finalize_media_variant(repeat('a',64),'{uuid.uuid4()}','{owner_variant}',64,repeat('1',64));",self.database),owner_variant)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_media_variants(repeat('b',64),'{media}');",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): begin('b',str(uuid.uuid4()))

    def test_album_library_query(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        ids=[]
        for title in ['Zulu','alpha','Literal % album']:
            ids.append(sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','{title}',NULL);",self.database))
        foreign=sql(f"SELECT app_internal.register_album(repeat('b',64),'{uuid.uuid4()}','Foreign private',NULL);",self.database)
        def query(scope='all',search='',sort='name',token='a',after='NULL,NULL'):
            return sql(f"SELECT coalesce(json_agg(t),'[]') FROM app_internal.list_album_library(repeat('{token}',64),'{scope}','{search}','{sort}',{after}) t;",self.database)
        import json
        rows=json.loads(query())
        self.assertEqual([r['title'] for r in rows],['alpha','Literal % album','Zulu'])
        self.assertEqual(len(json.loads(query(scope='mine'))),3)
        self.assertEqual(json.loads(query(scope='shared')),[])
        self.assertEqual([r['id'] for r in json.loads(query(search='%'))],[ids[2]])
        self.assertEqual([r['id'] for r in json.loads(query(search='ALPHA'))],[ids[1]])
        self.assertEqual([r['id'] for r in json.loads(query(token='b'))],[foreign])
        self.assertEqual([r['id'] for r in json.loads(query(sort='created'))],list(reversed(ids)))
        self.assertEqual(len(json.loads(query(after=f"'alpha','{ids[1]}'"))),2)
        with self.assertRaises(subprocess.CalledProcessError): query(scope='bad')
        with self.assertRaises(subprocess.CalledProcessError): query(sort='bad')
        with self.assertRaises(subprocess.CalledProcessError): query(after="'alpha',NULL")
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('d',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{ids[0]}','{a}','{b}','{space}','viewer');
        COMMIT;""",self.database)
        self.assertEqual([r['id'] for r in json.loads(query(scope='shared',token='b'))],[ids[0]])
        self.assertEqual([r['id'] for r in json.loads(query(scope='mine',token='b'))],[foreign])
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{ids[0]}';",self.database)
        self.assertEqual(json.loads(query(scope='shared',token='b')),[])
        sql(f"UPDATE media_library.albums SET title='Newest update' WHERE id='{ids[1]}';",self.database)
        self.assertEqual(json.loads(query(sort='updated'))[0]['id'],ids[1])
        sql("SELECT app_internal.register_album(repeat('a',64),gen_random_uuid(),'Page '||lpad(n::text,3,'0'),NULL) FROM generate_series(1,60) n;",self.database)
        first=json.loads(query())
        self.assertEqual(len(first),51)
        cursor=first[49]
        second=json.loads(query(after=f"'{cursor['page_key']}','{cursor['id']}'"))
        combined=[r['id'] for r in first[:50]+second]
        self.assertEqual(len(combined),63)
        self.assertEqual(len(set(combined)),63)

    def test_album_cover_authorized_reference(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Cover album',NULL);",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Private cover','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        original=sql(f"SELECT row_to_json(m) FROM media_library.media m WHERE id='{media}';",self.database)
        role='album_cover_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.set_album_cover(text,uuid,uuid,bigint,uuid),app_internal.read_album_cover(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def cover(version=1,target=media,token='a',command=None):
            reference="'"+target+"'" if target else "NULL"
            return sql(f"SET ROLE {role}; SELECT app_internal.set_album_cover(repeat('{token}',64),'{command or uuid.uuid4()}','{album}',{version},{reference});",self.database)
        def read(token='a'):
            return sql(f"SET ROLE {role}; SELECT app_internal.read_album_cover(repeat('{token}',64),'{album}');",self.database)
        self.assertEqual(read(),'')
        with self.assertRaises(subprocess.CalledProcessError): cover(token='b')
        with self.assertRaises(subprocess.CalledProcessError): cover(target=str(uuid.uuid4()))
        command=str(uuid.uuid4())
        self.assertEqual(cover(command=command),album)
        self.assertEqual(cover(command=command),album)
        self.assertEqual(read(),media)
        self.assertEqual(read('b'),'')
        self.assertEqual(sql(f"SELECT version FROM media_library.albums WHERE id='{album}';",self.database),'2')
        for table in ['audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): cover(command=command,target=None)
        with self.assertRaises(subprocess.CalledProcessError): cover()
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('d',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{album}','{a}','{b}','{space}','editor');
        COMMIT;""",self.database)
        self.assertEqual(read('b'),'')
        with self.assertRaises(subprocess.CalledProcessError): cover(version=2,token='b')
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(read('b'),media)
        self.assertEqual(cover(version=2,token='b'),album)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND revoked_at IS NULL;",self.database)
        self.assertEqual(read('b'),'')
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        self.assertEqual(read(),'')
        with self.assertRaises(subprocess.CalledProcessError): cover(version=3)
        self.assertEqual(cover(version=3,target=None),album)
        self.assertEqual(sql(f"SELECT cover_media_id IS NULL FROM media_library.albums WHERE id='{album}';",self.database),'t')
        self.assertEqual(sql(f"SELECT row_to_json(m) FROM media_library.media m WHERE id='{media}';",self.database),original)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album}';",self.database),'0')

    def test_album_metadata_versioned_command(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Before',NULL);",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Original','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        sql(f"INSERT INTO media_library.album_items(media_id,album_id) VALUES ('{media}','{album}');",self.database)
        original=sql(f"SELECT row_to_json(m) FROM media_library.media m WHERE id='{media}';",self.database)
        membership=sql(f"SELECT row_to_json(m) FROM media_library.album_items m WHERE album_id='{album}';",self.database)
        role='album_metadata_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.update_album_metadata(text,uuid,uuid,bigint,text,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def update(version=1,title='After',token='a',command=None):
            return sql(f"SET ROLE {role}; SELECT app_internal.update_album_metadata(repeat('{token}',64),'{command or uuid.uuid4()}','{album}',{version},'{title}','Description');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(token='b')
        with self.assertRaises(subprocess.CalledProcessError): update(title=' ')
        command=str(uuid.uuid4())
        self.assertEqual(update(command=command),album)
        self.assertEqual(update(command=command),album)
        self.assertEqual(sql(f"SELECT title||':'||description||':'||version FROM media_library.albums WHERE id='{album}';",self.database),'After:Description:2')
        for table in ['audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): update(command=command,title='Changed')
        with self.assertRaises(subprocess.CalledProcessError): update()
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('c',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{album}','{a}','{b}','{space}','viewer');
        COMMIT;""",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(version=2,token='b')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{album}' AND revoked_at IS NULL; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{album}','{a}','{b}','{space}','editor');",self.database)
        def race(token):
            try: return update(version=2,title=token,token=token)
            except subprocess.CalledProcessError: return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(race,['a','b'])).count(album),1)
        editor_command=str(uuid.uuid4())
        self.assertEqual(update(version=3,token='b',command=editor_command),album)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{album}' AND revoked_at IS NULL;",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(version=3,token='b',command=editor_command)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{album}','{a}','{b}','{space}','editor'); UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';",self.database)
        for token in ['a','b']:
            with self.assertRaises(subprocess.CalledProcessError): update(version=4,token=token)
        self.assertEqual(sql(f"SELECT version FROM media_library.albums WHERE id='{album}';",self.database),'4')
        self.assertEqual(sql(f"SELECT row_to_json(m) FROM media_library.media m WHERE id='{media}';",self.database),original)
        self.assertEqual(sql(f"SELECT row_to_json(m) FROM media_library.album_items m WHERE album_id='{album}';",self.database),membership)

    def test_album_atomic_sharing_decision(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        space,invitation,media,grant=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{media}','M02','media','{a}');
        INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ('{media}','Synthetic photo','image/png','{a}');
        COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='album_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_album(text,uuid,text,text),app_internal.list_albums(text),app_internal.add_media_to_album(text,uuid,uuid,uuid),app_internal.remove_media_from_album(text,uuid,uuid,uuid) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def register_album(token='a',cmd=str(uuid.uuid4()),title='Synthetic album',desc='An album'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.register_album(repeat('{token}',64),'{cmd}','{title}','{desc}'); COMMIT;",self.database)
        def list_albums(token='b'):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(row_to_json(a)),'[]'::json) FROM app_internal.list_albums(repeat('{token}',64)) a; COMMIT;",self.database))
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.list_editable_album_choices(text,uuid) TO {role};",self.database)
        def editable_albums(token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(a),'[]') FROM app_internal.list_editable_album_choices(repeat('{token}',64)) a;",self.database))
        album_id=register_album()
        self.assertEqual(editable_albums(),[])
        self.assertEqual(editable_albums('a'),[{'id':album_id,'title':'Synthetic album','is_shared':False}])
        sql(f"INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,byte_size,sha256) VALUES (gen_random_uuid(),'{media}','original','ourspace-private',3,repeat('a',64)); GRANT EXECUTE ON FUNCTION app_internal.search_media_album_page(text,text,text,boolean,text,uuid,date,date,date,date,text,uuid,timestamptz,uuid) TO {role};",self.database)

        sql(f"GRANT EXECUTE ON FUNCTION app_internal.add_media_to_album_decision(text,uuid,uuid,uuid,text,bigint,boolean) TO {role}; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{album_id}','{a}','{b}','{space}','editor');",self.database)
        def decide(mode,command=None,confirmed='true',version=1,token='a'):
            command=command or str(uuid.uuid4())
            return sql(f"SET ROLE {role}; SELECT app_internal.add_media_to_album_decision(repeat('{token}',64),'{command}','{album_id}','{media}','{mode}',{version},{confirmed});",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            decide('shared_copy',confirmed='false')
        self.assertEqual(decide('private'),media)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'f')
        copy_command=str(uuid.uuid4())
        copied=decide('shared_copy',copy_command)
        self.assertNotEqual(copied,media)
        self.assertEqual(decide('shared_copy',copy_command),copied)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_copy_sources WHERE source_media_id='{media}';",self.database),'1')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{copied}');",self.database),'t')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'f')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album_id}';",self.database),'2')
        with self.assertRaises(subprocess.CalledProcessError):
            decide('share_existing',copy_command)
        with self.assertRaises(subprocess.CalledProcessError):
            decide('share_existing',version=99)
        before=sql("SELECT count(*) FROM account_platform.resources;",self.database)
        sql("""CREATE FUNCTION media_library.fail_album_insert_probe() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'injected membership failure'; END $$;
        CREATE TRIGGER fail_album_insert_probe BEFORE INSERT ON media_library.album_items FOR EACH ROW EXECUTE FUNCTION media_library.fail_album_insert_probe();""",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            decide('shared_copy')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.resources;",self.database),before)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_copy_sources WHERE source_media_id='{media}';",self.database),'1')
        sql("DROP TRIGGER fail_album_insert_probe ON media_library.album_items; DROP FUNCTION media_library.fail_album_insert_probe();",self.database)
        self.assertEqual(decide('share_existing'),media)
        self.assertEqual(decide('share_existing',version=2),media)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND revoked_at IS NULL; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{media}','{a}','{b}','{space}','editor');",self.database)
        existing=sql(f"SELECT row_to_json(g) FROM account_platform.resource_grants g WHERE resource_id='{media}' AND revoked_at IS NULL;",self.database)
        self.assertEqual(decide('share_existing',version=3),media)
        self.assertEqual(sql(f"SELECT row_to_json(g) FROM account_platform.resource_grants g WHERE resource_id='{media}' AND revoked_at IS NULL;",self.database),existing)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND revoked_at IS NULL;",self.database)
        self.assertEqual(decide('share_existing',version=4),media)
        self.assertEqual(sql(f"SELECT role FROM account_platform.resource_grants WHERE resource_id='{media}' AND revoked_at IS NULL;",self.database),'viewer')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{media}' AND grantee_id='{b}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            decide('shared_copy',token='b')
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            decide('shared_copy',copy_command)

    def test_m02_album_create_list_link_with_acl(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        space,invitation,media,grant=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{media}','M02','media','{a}');
        INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ('{media}','Synthetic photo','image/png','{a}');
        COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='album_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_album(text,uuid,text,text),app_internal.list_albums(text),app_internal.add_media_to_album(text,uuid,uuid,uuid),app_internal.remove_media_from_album(text,uuid,uuid,uuid) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def register_album(token='a',cmd=str(uuid.uuid4()),title='Synthetic album',desc='An album'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.register_album(repeat('{token}',64),'{cmd}','{title}','{desc}'); COMMIT;",self.database)
        def list_albums(token='b'):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(row_to_json(a)),'[]'::json) FROM app_internal.list_albums(repeat('{token}',64)) a; COMMIT;",self.database))
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.list_editable_album_choices(text,uuid) TO {role};",self.database)
        def editable_albums(token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(a),'[]') FROM app_internal.list_editable_album_choices(repeat('{token}',64)) a;",self.database))
        album_id=register_album()
        self.assertEqual(editable_albums(),[])
        self.assertEqual(editable_albums('a'),[{'id':album_id,'title':'Synthetic album','is_shared':False}])
        sql(f"INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,byte_size,sha256) VALUES (gen_random_uuid(),'{media}','original','ourspace-private',3,repeat('a',64)); GRANT EXECUTE ON FUNCTION app_internal.search_media_album_page(text,text,text,boolean,text,uuid,date,date,date,date,text,uuid,timestamptz,uuid) TO {role};",self.database)
        def album_search(token='b'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(m),'[]') FROM app_internal.search_media_album_page(repeat('{token}',64),NULL,NULL,false,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{album_id}') m;",self.database))
        self.assertEqual(album_search('a'),[])
        self.assertEqual(album_search(),[])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.albums WHERE id='{album_id}' AND title='Synthetic album';",self.database),'1')
        self.assertEqual(len(list_albums()),0)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{album_id}','{a}','{b}','{space}','viewer');",self.database)
        visible=list_albums()
        self.assertEqual(len(visible),1)
        self.assertEqual(visible[0]['id'],album_id)
        cmd_add=str(uuid.uuid4())
        self.assertEqual(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.add_media_to_album(repeat('a',64),'{cmd_add}','{album_id}','{media}'); COMMIT;",self.database),'t')
        self.assertEqual([m['id'] for m in album_search('a')],[media])
        self.assertEqual(album_search(),[])
        media_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{media_grant}','{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual([m['id'] for m in album_search()],[media])
        sql(f"SELECT app_internal.remove_media_from_album(repeat('a',64),gen_random_uuid(),'{album_id}','{media}');",self.database)
        self.assertEqual(album_search(),[])
        # Re-add/remove repeatedly through real commands, including exact retries.
        for action in ['add','remove','add']:
            command=str(uuid.uuid4())
            function='add_media_to_album' if action=='add' else 'remove_media_from_album'
            statement=f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.{function}(repeat('a',64),'{command}','{album_id}','{media}'); COMMIT;"
            sql(statement,self.database)
            version=sql(f"SELECT version FROM media_library.albums WHERE id='{album_id}';",self.database)
            sql(statement,self.database)
            self.assertEqual(sql(f"SELECT version FROM media_library.albums WHERE id='{album_id}';",self.database),version)
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(DISTINCT source_revision) FROM app_internal.outbox WHERE source_id='{album_id}' AND event_type IN ('media.added_to_album','media.removed_from_album');",self.database),'5')
        second_album=register_album(cmd=str(uuid.uuid4()),title='Second synthetic album')
        sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.add_media_to_album(repeat('a',64),gen_random_uuid(),'{second_album}','{media}'); COMMIT;",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE media_id='{media}';",self.database),'2')
        command=str(uuid.uuid4())
        def concurrent_retry(_):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.add_media_to_album(repeat('a',64),'{command}','{second_album}','{media}'); COMMIT;",self.database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(concurrent_retry,range(2))),['t','t'])
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT version FROM media_library.albums WHERE id='{second_album}';",self.database),'3')
        self.assertEqual(editable_albums(),[])
        cmd_add_b=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.add_media_to_album(repeat('b',64),'{cmd_add_b}','{album_id}','{media}'); COMMIT;",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(len(list_albums()),0)
        self.assertEqual(album_search(),[])
        self.assertEqual([m['id'] for m in album_search('a')],[media])
        visible_a=list_albums(token='a')
        self.assertEqual({item['id'] for item in visible_a},{album_id,second_album})
        editor_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{editor_grant}','{album_id}','{a}','{b}','{space}','editor');",self.database)
        editor_command=str(uuid.uuid4())
        self.assertEqual(editable_albums(),[{'id':album_id,'title':'Synthetic album','is_shared':True}])
        editor_remove=f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.remove_media_from_album(repeat('b',64),'{editor_command}','{album_id}','{media}'); COMMIT;"
        sql(editor_remove,self.database)
        sql(editor_remove,self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album_id}' AND media_id='{media}';",self.database),'0')
        sql(f"SET ROLE {role}; SELECT app_internal.add_media_to_album(repeat('b',64),gen_random_uuid(),'{album_id}','{media}');",self.database)
        added=[]
        for token in ['a','b']:
            added.append(sql(f"SELECT app_internal.register_media(repeat('{token}',64),gen_random_uuid(),'Synthetic concurrent member','image/png','media',gen_random_uuid(),3,repeat('a',64));",self.database))
        def add_concurrent(pair):
            token,item=pair
            return sql(f"SET ROLE {role}; SELECT app_internal.add_media_to_album(repeat('{token}',64),gen_random_uuid(),'{album_id}','{item}');",self.database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(add_concurrent,zip(['a','b'],added))),['t','t'])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album_id}';",self.database),'3')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.remove_media_from_album(repeat('b',64),gen_random_uuid(),'{album_id}','{added[0]}');",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{editor_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(editor_remove,self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{album_id}','{a}','{b}','{space}','editor'); UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';",self.database)
        for token in ['a','b']:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SET ROLE {role}; SELECT app_internal.add_media_to_album(repeat('{token}',64),gen_random_uuid(),'{album_id}','{media}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(editor_remove,self.database)
        self.assertEqual(editable_albums(),[])
        self.assertEqual([item['id'] for item in editable_albums('a')],[second_album])
        # Private album owner remains writable independently of a frozen shared Space.
        sql(f"SET ROLE {role}; SELECT app_internal.remove_media_from_album(repeat('a',64),gen_random_uuid(),'{second_album}','{media}');",self.database)


    def test_m05_canonical_event_timing_acl_and_idempotency(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='calendar_event_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.list_calendar_events(text,date,date),app_internal.read_calendar_event_detail(text,uuid),app_internal.set_calendar_event_attendance(text,uuid,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def register(token='a',command_id=command,title='Anniversary',all_day='true',start_date='2026-02-28',time_zone='NULL',start_local='NULL',start_at='NULL',offset='NULL'):
            return sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('{token}',64),'{command_id}','{title}','anniversary',NULL,'tentative',{all_day},'{start_date}'::date,NULL,{time_zone},{start_local},{start_at},{offset}::smallint,NULL,NULL,NULL);",self.database)
        event=register()
        self.assertEqual(register(),event)
        with self.assertRaises(subprocess.CalledProcessError): register(token='z',command_id=str(uuid.uuid4()))
        self.assertEqual(sql(f"SELECT is_all_day::text||'|'||start_date::text||'|'||coalesce(time_zone,'NULL')||'|'||coalesce(start_at::text,'NULL') FROM couple_calendar.events WHERE id='{event}';",self.database),'true|2026-02-28|NULL|NULL')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE module='M05' AND command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M05' AND command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): register(title='Changed retry')
        with self.assertRaises(subprocess.CalledProcessError): register(command_id=str(uuid.uuid4()),all_day='false',time_zone="'Asia/Ho_Chi_Minh'",start_local="'2026-01-15 19:30'::timestamp",start_at="'2026-01-15 12:30:00+00'::timestamptz",offset='360',start_date='2026-01-15')
        timed=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Dinner','couple_date',NULL,'confirmed',false,'2026-01-15'::date,NULL,'Asia/Ho_Chi_Minh','2026-01-15 19:30'::timestamp,'2026-01-15 12:30:00+00'::timestamptz,420::smallint,NULL,NULL,NULL);",self.database)
        self.assertEqual(sql(f"SELECT start_at='2026-01-15 12:30:00+00'::timestamptz AND start_local='2026-01-15 19:30'::timestamp AND start_offset_minutes=420 FROM couple_calendar.events WHERE id='{timed}';",self.database),'t')
        def listing(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(e),'[]') FROM app_internal.list_calendar_events(repeat('{token}',64),'2026-01-01'::date,'2026-12-31'::date) e;",self.database))
        self.assertEqual({entry['id'] for entry in listing()},{event,timed})
        self.assertEqual(listing('b'),[])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"DELETE FROM account_platform.resources WHERE id='{event}';",self.database)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{event}','{owner}','{partner}','{space}','viewer');
COMMIT;""",self.database)
        self.assertIn(event,{entry['id'] for entry in listing('b')})
        # Read sharing is not an attendance invitation.
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.invite_calendar_participant(text,uuid,uuid,boolean) TO {role};",self.database)
        for participant in [owner,partner]:
            sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('a',64),'{event}','{participant}',true);",self.database)
        partner_detail=json.loads(sql(f"SET ROLE {role}; SELECT row_to_json(e) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}') e;",self.database))
        self.assertEqual({person['response'] for person in partner_detail['attendees']},{'no_response'})
        self.assertEqual(sum(person['is_self'] for person in partner_detail['attendees']),1)
        self.assertEqual(sum(person['is_owner'] for person in partner_detail['attendees']),1)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database),'going')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','maybe');",self.database),'maybe')
        partner_detail=json.loads(sql(f"SET ROLE {role}; SELECT row_to_json(e) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}') e;",self.database))
        self.assertEqual({person['response'] for person in partner_detail['attendees'] if person['is_self']},{'maybe'})
        self.assertEqual({person['response'] for person in partner_detail['attendees'] if person['is_owner']},{'no_response'})
        sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('a',64),'{event}','{partner}',true);",self.database)
        self.assertEqual(sql(f"SELECT response FROM couple_calendar.event_attendance WHERE event_id='{event}' AND participant_id='{partner}';",self.database),'maybe')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('b',64),'{event}','{owner}',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('a',64),'{event}',NULL);",self.database)
        self.assertEqual(sql(f"SELECT version::text FROM account_platform.resources WHERE id='{event}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM couple_calendar.event_attendance;",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(listing('b'),[])
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)

        # Regranting read access must not resurrect an old invitation or answer.
        renewed_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{renewed_grant}','{event}','{owner}','{partner}','{space}','viewer');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)
        sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('a',64),'{event}','{partner}',true);",self.database)
        self.assertEqual(sql(f"SELECT response FROM couple_calendar.event_attendance WHERE event_id='{event}' AND participant_id='{partner}';",self.database),'no_response')
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';",self.database)
        for token in ['a','b']:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('{token}',64),'{event}','going');",self.database)



    def test_m05_event_cancel_is_versioned_confirmed_and_idempotent(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='calendar_cancel_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.cancel_calendar_event(text,uuid,uuid,bigint,text,boolean),app_internal.list_calendar_event_revisions(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Cancel me','personal',NULL,'confirmed',true,'2026-01-10'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        command=str(uuid.uuid4())
        cancel=f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{command}','{event}',1,'event',true);"
        self.assertEqual(sql(cancel,self.database),'2')
        self.assertEqual(sql(cancel,self.database),'2')
        self.assertEqual(sql(f"SELECT status||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'cancelled|2')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_revisions WHERE event_id='{event}';",self.database),'2')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT string_agg(action,',' ORDER BY revision) FROM app_internal.list_calendar_event_revisions(repeat('a',64),'{event}');",self.database),'created,cancelled')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_revisions(repeat('b',64),'{event}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{uuid.uuid4()}','{event}',1,'event',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{uuid.uuid4()}','{event}',2,'event',false);",self.database)
    def test_m05_event_history_loads_on_open_and_filters_current_access(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
          VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
                 ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour');""",self.database)
        role='calendar_history_probe_'+uuid.uuid4().hex
        sql(f"""CREATE ROLE {role} NOLOGIN;
          GRANT USAGE ON SCHEMA app_internal TO {role};
          GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),
            app_internal.cancel_calendar_event(text,uuid,uuid,bigint,text,boolean),
            app_internal.calendar_event_history(text,uuid) TO {role};""",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','History event','personal',NULL,'confirmed',true,'2028-01-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        history=f"SET ROLE {role}; SELECT kind||'|'||actor_role||'|'||action FROM app_internal.calendar_event_history(repeat('a',64),'{event}') ORDER BY occurred_at;"
        self.assertEqual(sql(history,self.database),'event|self|created')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.calendar_event_history(repeat('b',64),'{event}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.calendar_event_history(repeat('c',64),'{event}');",self.database)
        command=str(uuid.uuid4())
        sql(f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{command}','{event}',1,'event',true);",self.database)
        self.assertEqual(sql(history,self.database),'event|self|created\nevent|self|cancelled')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.calendar_event_history(repeat('b',64),'{event}');",self.database)

    def test_m05_add_to_calendar_atomically_links_each_authorized_source(self):
        migrate(database=self.database)
        seed(self.database)
        def run(statement):
            return sql(statement,self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        run("UPDATE account_platform.accounts SET state='active';")
        for actor,token in [(owner,'a'),(other,'b')]:
            run(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');")
        schedule='[false,"2028-02-29",null,"Asia/Ho_Chi_Minh","2028-02-29T19:00","2028-02-29T12:00Z",420,null,null,null]'
        def add(source,command,token='a',version=1,title='Plan'):
            return f"SELECT app_internal.add_calendar_source_event(repeat('{token}',64),'{command}','{source}',{version},'{title}','personal',NULL,'confirmed','{schedule}',NULL);"
        def counts():
            return run("SELECT (SELECT count(*) FROM couple_calendar.events)||':'||(SELECT count(*) FROM couple_calendar.event_source_links)||':'||(SELECT count(*) FROM app_internal.outbox)||':'||(SELECT count(*) FROM app_internal.command_receipts);")
        for module,kind in [('M03','date_plan'),('M04','activity')]:
            source,command=str(uuid.uuid4()),str(uuid.uuid4())
            run(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{source}','{module}','{kind}','{owner}');")
            before=counts()
            for denied in [add(source,command,'b'),add(source,command,version=2),
                           add(source,command).replace('12:00Z','13:00Z')]:
                with self.assertRaises(subprocess.CalledProcessError):
                    run(denied)
            self.assertEqual(counts(),before)
            statement=add(source,command)
            with ThreadPoolExecutor(max_workers=2) as pool:
                event,replayed=pool.map(run,[statement,statement])
            self.assertEqual(event,replayed)
            link=run(f"SELECT id FROM couple_calendar.event_source_links WHERE event_id='{event}' AND source_resource_id='{source}' AND source_module='{module}' AND purpose='calendar';")
            self.assertTrue(link)
            self.assertEqual(run(f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}');"),'f')
            after=counts()
            for duplicate in [add(source,str(uuid.uuid4())),add(source,command,title='Changed')]:
                with self.assertRaises(subprocess.CalledProcessError):
                    run(duplicate)
            self.assertEqual(counts(),after)
            competing=str(uuid.uuid4())
            run(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{competing}','{module}','{kind}','{owner}');")
            with ThreadPoolExecutor(max_workers=2) as pool:
                requests=[pool.submit(run,add(competing,str(uuid.uuid4()))) for _ in range(2)]
            errors=[future.exception() for future in requests if future.exception()]
            self.assertEqual(len(errors),1)
            self.assertIsInstance(errors[0],subprocess.CalledProcessError)
            self.assertIn('already linked',errors[0].stderr)
            self.assertEqual(run(f"SELECT count(*) FROM couple_calendar.event_source_links WHERE source_resource_id='{competing}';"),'1')
            self.assertEqual(int(counts().split(':')[0]),int(after.split(':')[0])+1)
            run(f"SELECT app_internal.unlink_calendar_source(repeat('a',64),gen_random_uuid(),'{event}','{link}',1);")
            with self.assertRaises(subprocess.CalledProcessError):
                run(statement)
            self.assertEqual(run(f"SELECT count(*) FROM account_platform.resources WHERE id='{source}' AND version=1 AND deleted_at IS NULL;"),'1')

    def test_m05_source_link_requires_both_acls_is_idempotent_and_unlinks_without_deleting(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        outsider='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),('{uuid.uuid4()}','{outsider}',repeat('b',64),now()+interval '1 hour');",self.database)
        role='calendar_source_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),app_internal.unlink_calendar_source(text,uuid,uuid,bigint),app_internal.list_calendar_event_sources(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Linked Event','personal',NULL,'confirmed',true,'2026-01-10'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        source=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ('{source}','M03','date_plan','{owner}','standard');",self.database)
        command=str(uuid.uuid4())
        link=f"SET ROLE {role}; SELECT app_internal.link_calendar_source(repeat('a',64),'{command}','{event}','{source}','calendar','event',NULL,1,1);"
        link_id=sql(link,self.database)
        self.assertEqual(sql(link,self.database),link_id)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT source_module||'|'||scope FROM app_internal.list_calendar_event_sources(repeat('a',64),'{event}');",self.database),'M03|event')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.link_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{source}','calendar','event',NULL,1,1);",self.database)
        unlink_command=str(uuid.uuid4())
        unlink=f"SET ROLE {role}; SELECT app_internal.unlink_calendar_source(repeat('a',64),'{unlink_command}','{link_id}',1);"
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.calendar_search_context(text,uuid[],date,date) TO {role};",self.database)
        def context(token):
            return sql(f"SET ROLE {role}; SELECT shared::int||'|'||jsonb_array_length(links) FROM app_internal.calendar_search_context(repeat('{token}',64),ARRAY['{event}'::uuid], '2026-01-01','2026-01-31');",self.database)
        self.assertEqual(context('a'),'0|1')
        self.assertEqual(context('b'),'')
        self.assertEqual(context('c'),'')
        self.assertEqual(sql(unlink,self.database),'2')
        self.assertEqual(sql(unlink,self.database),'2')
        self.assertEqual(context('a'),'0|0')
        self.assertEqual(sql(f"SELECT ((EXISTS(SELECT FROM couple_calendar.events WHERE id='{event}') AND EXISTS(SELECT FROM account_platform.resources WHERE id='{source}'))::int);",self.database),'1')
        self.assertEqual(sql(f"SELECT state||'|'||version::text FROM couple_calendar.event_source_links WHERE id='{link_id}';",self.database),'unlinked|2')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{event}');",self.database),'0')
    def test_m05_source_schedule_sync_conflicts_pending_permissions_and_replay(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        outsider='10000000-0000-4000-8000-000000000003'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active') ON CONFLICT (id) DO NOTHING;",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
          VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
                 ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour'),
                 ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');""",self.database)
        role='calendar_schedule_probe_'+uuid.uuid4().hex
        edit_signature='text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint,jsonb'
        sql(f"""CREATE ROLE {role} NOLOGIN;
          GRANT USAGE ON SCHEMA app_internal TO {role};
          GRANT EXECUTE ON FUNCTION
            app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),
            app_internal.edit_calendar_event({edit_signature}),
            app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),
            app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint),
            app_internal.list_calendar_event_sources(text,uuid),
            app_internal.calendar_source_review(text,uuid,uuid),
            app_internal.sync_calendar_source_time(text,uuid,uuid,uuid,bigint,bigint,bigint,text,jsonb),
            app_internal.calendar_event_history(text,uuid) TO {role};""",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def run(token,statement):
            return sql(f"SET ROLE {role}; {statement}",self.database)
        event=run('a',f"SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Source schedule Event','personal',NULL,'confirmed',true,'2026-01-10'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);")
        source=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ('{source}','M03','date_plan','{owner}','standard');",self.database)
        link_id=run('a',f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{source}','calendar','event',NULL,1,1);")
        def review(token='a'):
            raw=sql(f"SELECT app_internal.calendar_source_review(repeat('{token}',64),'{event}','{link_id}');",self.database)
            return json.loads(raw) if raw else None
        def sync(token,action,event_version,link_version,source_version,schedule=None,command=None):
            command=command or uuid.uuid4()
            payload='NULL' if schedule is None else f"'{json.dumps(schedule)}'::jsonb"
            raw=sql(f"SET ROLE {role}; SELECT app_internal.sync_calendar_source_time(repeat('{token}',64),'{command}','{event}','{link_id}',{event_version},{link_version},{source_version},'{action}',{payload});",self.database)
            return json.loads(raw)
        def link_state():
            return sql(f"SELECT state||'|'||version||'|'||confirmed_event_version||'|'||confirmed_source_version||'|'||(pending_schedule IS NULL)::text||'|'||coalesce(proposed_source_version::text,'null') FROM couple_calendar.event_source_links WHERE id='{link_id}';",self.database)
        def event_state():
            return sql(f"""SELECT version||'|'||is_all_day::text||'|'||start_date::text||'|'||
              coalesce(time_zone,'-')||'|'||coalesce(to_char(start_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS'),'-')||'|'||
              coalesce(to_char(end_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS'),'-')
              FROM couple_calendar.events WHERE id='{event}';""",self.database)
        def edit_event(expected,title,day,command=None):
            command=command or uuid.uuid4()
            return sql(f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('a',64),'{command}','{event}',{expected},
              '{title}','personal',NULL,true,'{day}'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{{}}'::jsonb);""",self.database)
        def history_count(token,action):
            return sql(f"SELECT count(*) FROM app_internal.calendar_event_history(repeat('{token}',64),'{event}') WHERE action='{action}';",self.database)

        self.assertEqual(link_state(),'linked|1|1|1|true|null')
        initial=review()
        self.assertEqual({key:initial[key] for key in ['state','linkVersion','eventVersion','sourceVersion',
            'lastConfirmedEventVersion','lastConfirmedSourceVersion','proposal','proposalStale','canPropose','canResolve']},
            {'state':'linked','linkVersion':1,'eventVersion':1,'sourceVersion':1,
             'lastConfirmedEventVersion':1,'lastConfirmedSourceVersion':1,'proposal':None,'proposalStale':False,
             'canPropose':True,'canResolve':False})
        self.assertIsNone(review('c'))

        invitation,space,event_grant,source_grant=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
          UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
          INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
            ('{event_grant}','{event}','{owner}','{partner}','{space}','viewer'),
            ('{source_grant}','{source}','{owner}','{partner}','{space}','editor');
          COMMIT;""",self.database)
        partner_view=review('b')
        self.assertEqual((partner_view['canPropose'],partner_view['canResolve']),(True,False))
        self.assertIsNotNone(history_count('b','calendar.source.link'))

        invalid_schedules=[
            '[true,"2026-01-12","2026-01-10",null,null,null,null,null,null,null]',
            '[false,"2026-11-01",null,"Asia/Ho_Chi_Minh","2026-11-01T01:30:00","2026-11-01T05:30:00+00:00",-240,null,null,null]',
            '[false,"2026-11-01",null,"Mars/Olympus","2026-11-01T01:30:00","2026-11-01T05:30:00+00:00",-240,null,null,null]',
            '[true,"2026-01-12"]',
        ]
        for invalid in invalid_schedules:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SET ROLE {role}; SELECT app_internal.sync_calendar_source_time(repeat('a',64),'{uuid.uuid4()}','{event}','{link_id}',1,1,1,'propose','{invalid}'::jsonb);",self.database)
        self.assertEqual(link_state(),'linked|1|1|1|true|null')

        fold_schedule=[False,'2026-11-01',None,'America/New_York','2026-11-01T01:30:00',
            '2026-11-01T05:30:00+00:00',-240,'2026-11-01T02:30:00','2026-11-01T07:30:00+00:00',-300]
        proposal_command=str(uuid.uuid4())
        proposed=sync('b','propose',1,1,1,fold_schedule,proposal_command)
        self.assertEqual(proposed,{'state':'conflict','outcome':'conflict','version':2,'eventVersion':1})
        self.assertEqual(sync('b','propose',1,1,1,fold_schedule,proposal_command),proposed)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','propose',1,1,1,fold_schedule[:-1]+[-240],proposal_command)
        self.assertEqual(link_state(),'conflict|2|1|1|false|1')
        self.assertEqual(event_state(),'1|true|2026-01-10|-|-|-')
        conflict=review('a')
        self.assertEqual((conflict['state'],conflict['proposal'],conflict['proposalStale'],conflict['canResolve']),
            ('conflict',fold_schedule,False,True))
        self.assertEqual(review('b')['canResolve'],False)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{link_id}' AND event_type='calendar.source.schedule.conflict';",self.database),'1')
        self.assertEqual(history_count('a','calendar.source.schedule.conflict'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','apply',1,2,1)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('c','apply',1,2,1)

        applied=sync('a','apply',1,2,1,command=str(uuid.uuid4()))
        self.assertEqual(applied,{'state':'linked','outcome':'applied','version':3,'eventVersion':2})
        self.assertEqual(link_state(),'linked|3|2|1|true|null')
        self.assertEqual(event_state(),'2|false|2026-11-01|America/New_York|2026-11-01T05:30:00|2026-11-01T07:30:00')
        self.assertEqual(sql(f"SELECT version::text||'|'||(deleted_at IS NULL)::text FROM account_platform.resources WHERE id='{source}';",self.database),'1|true')
        self.assertEqual(history_count('a','calendar.source.schedule.applied'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',1,2,1)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',2,3,1)

        all_day=[True,'2026-01-12',None,None,None,None,None,None,None,None]
        applied_fast=sync('a','propose',2,3,1,all_day,command=str(uuid.uuid4()))
        self.assertEqual(applied_fast,{'state':'linked','outcome':'applied','version':4,'eventVersion':3})
        self.assertEqual(event_state(),'3|true|2026-01-12|-|-|-')
        self.assertEqual(link_state(),'linked|4|3|1|true|null')
        self.assertEqual(history_count('a','calendar.source.schedule.applied'),'2')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','propose',2,3,1,all_day,command=str(uuid.uuid4()))

        self.assertEqual(edit_event(3,'Source schedule Event','2026-01-13'),'4')
        self.assertEqual(link_state(),'pending_sync|5|3|1|true|null')
        pending=review('a')
        self.assertEqual((pending['state'],pending['lastConfirmedEventVersion'],pending['lastConfirmedSourceVersion'],
            pending['canResolve']),('pending_sync',3,1,True))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{link_id}' AND event_type='calendar.source.schedule.pending';",self.database),'1')
        self.assertEqual(history_count('a','calendar.source.schedule.pending'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','keep',4,5,1)
        confirmed=sync('b','confirm',4,5,1,command=str(uuid.uuid4()))
        self.assertEqual(confirmed,{'state':'linked','outcome':'confirmed','version':6,'eventVersion':4})
        self.assertEqual(link_state(),'linked|6|4|1|true|null')
        self.assertEqual(history_count('a','calendar.source.schedule.confirmed'),'1')
        self.assertEqual(edit_event(4,'Source schedule Event','2026-01-14'),'5')
        self.assertEqual(link_state(),'pending_sync|7|4|1|true|null')
        next_day=[True,'2026-01-15',None,None,None,None,None,None,None,None]
        conflict_again=sync('b','propose',5,7,1,next_day,command=str(uuid.uuid4()))
        self.assertEqual(conflict_again,{'state':'conflict','outcome':'conflict','version':8,'eventVersion':5})
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','keep',5,8,1)
        kept=sync('a','keep',5,8,1,command=str(uuid.uuid4()))
        self.assertEqual(kept,{'state':'linked','outcome':'kept','version':9,'eventVersion':5})
        self.assertEqual(link_state(),'linked|9|5|1|true|null')
        self.assertEqual(event_state(),'5|true|2026-01-14|-|-|-')
        self.assertEqual(history_count('a','calendar.source.schedule.kept'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',5,8,1)

        sql(f"UPDATE account_platform.resources SET version=2 WHERE id='{source}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','propose',5,9,1,next_day,command=str(uuid.uuid4()))
        stale_ok=sync('b','propose',5,9,2,next_day,command=str(uuid.uuid4()))
        self.assertEqual(stale_ok,{'state':'conflict','outcome':'conflict','version':10,'eventVersion':5})
        sql(f"UPDATE account_platform.resources SET version=3 WHERE id='{source}';",self.database)
        stale=review('a')
        self.assertEqual((stale['state'],stale['proposal'],stale['proposalStale']),('conflict',None,True))
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',5,10,3)
        rejected=sync('a','keep',5,10,3,command=str(uuid.uuid4()))
        self.assertEqual(rejected,{'state':'linked','outcome':'kept','version':11,'eventVersion':5})
        self.assertEqual(link_state(),'linked|11|5|3|true|null')

        self.assertEqual(edit_event(5,'Source schedule Event','2026-01-18'),'6')
        substitute=[True,'2026-01-19',None,None,None,None,None,None,None,None]
        partner_conflict=sync('b','propose',6,12,3,substitute,command=str(uuid.uuid4()))
        self.assertEqual(partner_conflict,{'state':'conflict','outcome':'conflict','version':13,'eventVersion':6})
        applied_again=sync('a','apply',6,13,3,command=str(uuid.uuid4()))
        self.assertEqual(applied_again,{'state':'linked','outcome':'applied','version':14,'eventVersion':7})
        self.assertEqual(event_state(),'7|true|2026-01-19|-|-|-')

        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{source_grant}';",self.database)
        self.assertIsNone(review('b'))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.calendar_event_history(repeat('b',64),'{event}') WHERE action LIKE 'calendar.source.%';",self.database),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        for token in ['b','c']:
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'propose',7,14,3,all_day,command=str(uuid.uuid4()))
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'confirm',7,14,3,command=str(uuid.uuid4()))
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'apply',7,14,3,command=str(uuid.uuid4()))
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'keep',7,14,3,command=str(uuid.uuid4()))

        self.assertEqual(edit_event(7,'Source schedule Event','2026-01-20'),'8')
        self.assertEqual(link_state(),'pending_sync|15|7|3|true|null')
        late=[True,'2026-01-21',None,None,None,None,None,None,None,None]
        late_conflict=sync('a','propose',8,15,3,late,command=str(uuid.uuid4()))
        self.assertEqual(late_conflict,{'state':'conflict','outcome':'conflict','version':16,'eventVersion':8})
        self.assertEqual(link_state(),'conflict|16|7|3|false|3')
        unlinked=run('a',f"SELECT app_internal.unlink_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{link_id}',16);")
        self.assertEqual(unlinked,'17')
        self.assertEqual(link_state(),'unlinked|17|7|3|true|null')
        self.assertIsNone(review('a'))
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',8,16,3)
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{event}');"),'0')
        self.assertEqual(sql(f"SELECT ((EXISTS(SELECT FROM couple_calendar.events WHERE id='{event}') AND EXISTS(SELECT FROM account_platform.resources WHERE id='{source}' AND version=3 AND deleted_at IS NULL))::int);",self.database),'1')
        self.assertEqual(history_count('a','calendar.source.unlink'),'1')
        self.assertEqual(history_count('a','calendar.source.schedule.pending'),'4')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{link_id}' AND event_type='calendar.source.unlinked' AND source_revision=17;",self.database),'1')
    def test_m05_reminder_dispatch_rechecks_acl_isolates_recipients_and_redacts_linked_sources(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        outsider='10000000-0000-4000-8000-000000000003'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active') ON CONFLICT (id) DO NOTHING;",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES
            ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');
          INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ('{owner}','UTC'),('{partner}','UTC')
            ON CONFLICT (user_id) DO UPDATE SET timezone='UTC';""",self.database)

        def register_due_event(title):
            return sql(f"""WITH t AS (SELECT date_trunc('minute',now())+interval '30 minutes' AS a)
              SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','{title}','couple_date',
                'Secret surprise','confirmed',false,(a AT TIME ZONE 'UTC')::date,NULL,'UTC',a AT TIME ZONE 'UTC',a,
                0::smallint,(a+interval '1 hour') AT TIME ZONE 'UTC',a+interval '1 hour',0::smallint) FROM t;""",self.database)

        event=register_due_event('Private dinner')
        plan,activity=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id)
          VALUES ('{plan}','M03','date_plan','{owner}'),('{activity}','M04','activity','{owner}');""",self.database)
        for source in [plan,activity]:
            sql(f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{source}','calendar','event',NULL,1,1);",self.database)
        diary=sql(f"SELECT app_internal.create_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','2028-02-01'::date,'M01 Secret diary title','M01 Secret diary body',NULL,ARRAY[]::text[]);",self.database)
        sql(f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{diary}','calendar','event',NULL,1,1);",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','M02 Secret media title','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        sql(f"SELECT app_internal.register_media_usage_link(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,'M05','{event}','{uuid.uuid4()}','event',true);",self.database)

        invitation,space,event_grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
          UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
          INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES ('{event_grant}','{event}','{owner}','{partner}','{space}','viewer');
          COMMIT;""",self.database)

        day=sql(f"SELECT start_date::text FROM couple_calendar.events WHERE id='{event}';",self.database)
        sql(f"SELECT app_internal.configure_calendar_reminders(repeat('a',64),'{uuid.uuid4()}','{event}','{day}',1,NULL,NULL,NULL,ARRAY[60],true);",self.database)
        sql(f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event}','{day}',1,NULL,NULL,NULL,ARRAY[60],true);",self.database)
        def process(token):
            return sql(f"SELECT app_internal.process_due_calendar_reminders(repeat('{token}',64));",self.database)
        self.assertEqual(process('b'),'1')
        self.assertEqual(process('b'),'0')
        self.assertEqual(process('c'),'0')
        self.assertEqual(process('a'),'1')
        self.assertEqual(process('a'),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE notification_type='calendar_reminder' AND source_module='M05' AND source_id='{event}';",self.database),'2')
        for actor in [owner,partner]:
            self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE notification_type='calendar_reminder' AND recipient_id='{actor}' AND source_id='{event}' AND title_key='calendar.reminder.title' AND body_key='calendar.reminder.body' AND link_href='/calendar/events/{event}' AND dedup_key LIKE 'm05:%';",self.database),'1')
        self.assertEqual(sql(f"""SELECT count(*) FROM account_platform.notifications n
          JOIN couple_calendar.event_reminder_configs c ON n.dedup_key='m05:'||c.id::text AND n.recipient_id=c.recipient_id
          WHERE n.notification_type='calendar_reminder' AND n.source_id='{event}';""",self.database),'2')
        secrets=['Private dinner','Secret surprise','M01 Secret diary title','M01 Secret diary body','M02 Secret media title',plan,activity,diary,media]
        leaked=sql(f"""SELECT count(*) FROM account_platform.notifications n
          WHERE n.notification_type='calendar_reminder' AND n.source_id='{event}'
            AND ({' OR '.join(["position('"+s+"' in row_to_json(n)::text)>0" for s in secrets])});""",self.database)
        self.assertEqual(leaked,'0')
        partner_feed=sql("SELECT coalesce(json_agg(row_to_json(n)),'[]'::json)::text FROM app_internal.read_notifications(repeat('b',64)) n;",self.database)
        self.assertEqual(len(json.loads(partner_feed)),1)
        for secret in secrets:
            self.assertNotIn(secret,partner_feed)
        self.assertEqual(sql("SELECT count(*) FROM app_internal.read_notifications(repeat('c',64));",self.database),'0')
        self.assertEqual(sql(f"SELECT (app_internal.can_read_resource(repeat('b',64),'{event}') AND NOT app_internal.can_read_resource(repeat('b',64),'{plan}'))::int;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_media(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_diary_links(repeat('b',64),'{event}');",self.database),'0')

        plan_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{plan_grant}','{plan}','{owner}','{partner}','{space}','viewer');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'1')
        self.assertEqual(process('b'),'0')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{plan_grant}';",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('b',64)) WHERE source_id='{event}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE notification_type='calendar_reminder' AND source_id='{event}';",self.database),'2')

        event2=register_due_event('Second dinner')
        grant2=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant2}','{event2}','{owner}','{partner}','{space}','viewer');",self.database)
        day2=sql(f"SELECT start_date::text FROM couple_calendar.events WHERE id='{event2}';",self.database)
        sql(f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[60],true);",self.database)
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'scheduled')
        sql(f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{grant2}',1,true);",self.database)
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'cancelled')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[120],true);",self.database)
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event2}';",self.database),'0')
        sql(f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{space}','{partner}','viewer',2,true);",self.database)
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'cancelled')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event2}';",self.database),'0')

        sql(f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{event_grant}',1,true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('b',64)) WHERE source_id='{event}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event}' AND hidden_at IS NOT NULL;",self.database),'1')
        sql(f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space}','{partner}','viewer',2,true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('b',64)) WHERE source_id='{event}';",self.database),'0')
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'processed')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('a',64)) WHERE source_id='{event}';",self.database),'1')
        self.assertEqual(sql("SELECT count(*) FROM couple_calendar.event_source_links WHERE source_module NOT IN ('M01','M03','M04');",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema='special_moments' AND table_name='secret_surprises';",self.database),'1')
        self.assertEqual(sql("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='special_moments';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.notifications WHERE row_to_json(notifications)::text ~* 'M08|reveal|capsule';",self.database),'0')

    def test_m05_anniversary_reminders_respect_zone_access_quiet_hours_and_replay(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        command=str(uuid.uuid4())
        created=sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Together','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{other}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{other}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{created}','{owner}','{other}','{space}','viewer');
COMMIT;""",self.database)
        def run(statement):
            return sql(statement,self.database)

        for day,policy,expected in [('2027-02-28','feb_28','t'),('2027-03-01','mar_1','t'),
                                    ('2028-02-28','feb_28','f'),('2028-02-29','mar_1','t'),
                                    ('2023-03-01','mar_1','f')]:
            self.assertEqual(run(f"SELECT app_internal.anniversary_matches('2024-02-29',true,'{policy}','{day}');"),expected)
        run(f"UPDATE couple_calendar.anniversaries SET original_date=(now() AT TIME ZONE reference_timezone)::date+1 WHERE id='{created}';")
        def configure(token,days):
            return f"SELECT app_internal.set_anniversary_reminders(repeat('{token}',64),'{uuid.uuid4()}','{created}',0,ARRAY[{days}]);"
        save=configure('b','0,1')
        self.assertEqual(run(save),'t')
        self.assertEqual(run(save),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            run(configure('b','7'))
        self.assertEqual(run(configure('a','0')),'t')
        process="SELECT app_internal.process_anniversary_reminders(repeat('b',64));"
        self.assertEqual(run(process.replace("'b'","'a'")),'0')
        run(f"""INSERT INTO account_platform.notification_preferences(account_id,quiet_hours_enabled,
            quiet_start_minutes,quiet_end_minutes,type_preferences)
            SELECT '{other}',true,(m+1430)%1440,(m+10)%1440,'{{"calendar_defer":true}}'::jsonb
            FROM (SELECT floor(extract(epoch FROM (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::time)/60)::int AS m) t;""")
        self.assertEqual(run(process),'0')
        run(f"UPDATE account_platform.notification_preferences SET quiet_hours_enabled=false WHERE account_id='{other}';")
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(run,[process,process])),['0','1'])
        notifications="SELECT count(*) FROM app_internal.read_notifications(repeat('b',64));"
        self.assertEqual(run(notifications),'1')
        # A revocation holding the owner lock must serialize with the partner save.
        with ThreadPoolExecutor(max_workers=2) as pool:
            revoke=pool.submit(run,f"""BEGIN;
                SELECT id FROM account_platform.accounts WHERE id='{owner}' FOR UPDATE;
                SELECT pg_sleep(1);
                SELECT app_internal.revoke_resource_grant(repeat('a',64),gen_random_uuid(),
                    '{created}','{grant}',1,true);
                COMMIT;""")
            time.sleep(0.2)
            concurrent=pool.submit(run,configure('b','7').replace(",0,ARRAY",",1,ARRAY"))
            revoke.result()
            try:
                self.assertEqual(concurrent.result(),'t')
            except subprocess.CalledProcessError as error:
                self.assertIn('denied',error.stderr)
        self.assertEqual(run(notifications),'0')
        self.assertEqual(run(process),'0')
        self.assertEqual(run("SELECT count(*) FROM app_internal.my_anniversary_reminders(repeat('b',64));"),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            run(save)
        self.assertEqual(run("SELECT days_before FROM app_internal.my_anniversary_reminders(repeat('a',64));"),'{0}')

    def test_m05_sealed_capsule_recipient_clock_cancel_revoke_and_replay(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        command=str(uuid.uuid4())
        created=sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Together','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{other}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{other}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{created}','{owner}','{other}','{space}','viewer');
COMMIT;""",self.database)
        def run(statement):
            return sql(statement,self.database)

        outsider=uuid.uuid4()
        run(f"""INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active');
          INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
          VALUES (gen_random_uuid(),'{outsider}',repeat('d',64),now()+interval '1 hour');""")
        def seal(cmd,at,recipient=other,zone='America/New_York'):
            return f"""SELECT app_internal.register_time_capsule(repeat('a',64),'{cmd}',
              '{recipient}','{created}','Private title','Sealed body','{at}','{zone}');"""

        def act(key,action,token='b'):
            return f"SELECT app_internal.act_on_time_capsule(repeat('{token}',64),'{key}','{action}');"

        for invalid in [seal(uuid.uuid4(),'infinity'),seal(uuid.uuid4(),'2000-01-01T00:00Z'),
                        seal(uuid.uuid4(),'2099-01-01T00:00Z',zone='No/Zone'),
                        seal(uuid.uuid4(),'2099-01-01T00:00Z',recipient=outsider)]:
            with self.assertRaises(subprocess.CalledProcessError):
                run(invalid)
        self.assertEqual(run("SELECT count(*) FROM special_moments.time_capsules;"),'0')
        due=run("SELECT clock_timestamp()+interval '6 seconds';")
        request=seal(uuid.uuid4(),due)
        key=run(request)
        cancelled=run(seal(uuid.uuid4(),due))
        revoked=run(seal(uuid.uuid4(),due))
        self.assertEqual(run(act(key,'cancel')),'')
        self.assertEqual(run(act(key,'open')),'')
        self.assertEqual(run(act(revoked,'revoke','a')),'{"revoked": true}')
        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes=list(pool.map(run,[act(cancelled,'cancel','a'),act(cancelled,'open')]))
        self.assertEqual(outcomes,['{"cancelled": true}',''])
        with self.assertRaises(subprocess.CalledProcessError):
            run(f"UPDATE special_moments.time_capsules SET unlock_at=now(),content='edited' WHERE id='{key}';")
        with self.assertRaises(subprocess.CalledProcessError):
            run(request.replace('Sealed body','Changed'))
        run(f"SELECT pg_sleep(greatest(0,extract(epoch FROM '{due}'::timestamptz-clock_timestamp())));")
        self.assertEqual(run(request),key)
        self.assertEqual(run(act(cancelled,'open')),'')
        self.assertEqual(run(act(revoked,'open')),'')
        self.assertEqual(run(act(key,'open','a')),'')
        self.assertEqual(run(act(key,'open','d')),'')
        self.assertEqual(run(act(key,'cancel','a')),'')
        listing="SELECT anniversary_id||':'||opened::text FROM app_internal.available_time_capsules(repeat('b',64));"
        self.assertEqual(run(listing),created+':false')
        with ThreadPoolExecutor(max_workers=2) as pool:
            for result in pool.map(run,[act(key,'open')]*2):
                self.assertEqual(json.loads(result),dict(opened=True,title='Private title',content='Sealed body'))
        self.assertEqual(run(listing),created+':true')
        self.assertEqual(run(f"SELECT count(*) FROM app_internal.audit_events WHERE action='capsule.open' AND resource_id='{key}';"),'1')
        self.assertEqual(run(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{key}';"),'0')
        run(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';")
        self.assertEqual(run("SELECT anniversary_id IS NULL FROM app_internal.available_time_capsules(repeat('b',64));"),'t')
        self.assertEqual(run(act(key,'revoke','a')),'{"revoked": true}')
        self.assertEqual(run(act(key,'open')),'')
        self.assertEqual(run(listing),'')

    def test_m05_cross_module_contracts_ownership_roles_and_disconnect(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        outsider='10000000-0000-4000-8000-000000000003'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active') ON CONFLICT (id) DO NOTHING;",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES
            ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');""",self.database)
        role='calendar_contract_probe_'+uuid.uuid4().hex
        sql(f"""CREATE ROLE {role} NOLOGIN;
          GRANT USAGE ON SCHEMA app_internal TO {role};
          GRANT EXECUTE ON FUNCTION
            app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),
            app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),
            app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint),
            app_internal.list_calendar_event_sources(text,uuid),
            app_internal.can_read_resource(text,uuid),
            app_internal.read_calendar_event_detail(text,uuid),
            app_internal.issue_resource_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean),
            app_internal.revoke_resource_grant(text,uuid,uuid,uuid,bigint,boolean),
            app_internal.resource_sharing_options(text,uuid),
            app_internal.process_due_calendar_reminders(text),
            app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean)
          TO {role};""",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def run(token,statement):
            return sql(f"SET ROLE {role}; {statement}",self.database)

        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema IN ('bucket_list','couple_interaction') OR (table_schema='special_moments' AND table_name NOT IN ('secret_surprises','time_capsules'));",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema='special_moments' AND table_name='secret_surprises';",self.database),'1')
        self.assertEqual(sql("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('bucket_list','special_moments','couple_interaction');",self.database),'0')
        self.assertEqual(sql("SELECT string_agg(role,',' ORDER BY role) FROM app_internal.resource_role_policies WHERE module='M05' AND kind='event';",self.database),'editor,viewer')
        self.assertEqual(sql("SELECT string_agg(role,',' ORDER BY role) FROM app_internal.resource_role_policies WHERE module='M05' AND kind='anniversary';",self.database),'editor,viewer')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.resource_role_policies WHERE module='M05' AND role NOT IN ('viewer','editor');",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.resources WHERE module='M10';",self.database),'0')
        for table in ['couple_calendar.events','couple_calendar.event_source_links','couple_calendar.event_reminder_configs']:
            self.assertEqual(sql(f"SELECT (has_table_privilege('ourspace_runtime','{table}','INSERT') OR has_table_privilege('ourspace_runtime','{table}','UPDATE') OR has_table_privilege('ourspace_runtime','{table}','DELETE') OR has_table_privilege('ourspace_runtime','{table}','TRUNCATE'))::text;",self.database),'false')

        event=run('a',f"SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Contract Event','personal',NULL,'confirmed',true,'2028-04-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);")
        resources={key:str(uuid.uuid4()) for key in ['m06','m08','m09','m02','m03wrong']}
        sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES
            ('{resources['m06']}','M06','wish','{owner}'),
            ('{resources['m08']}','M08','capsule','{owner}'),
            ('{resources['m09']}','M09','comment','{owner}'),
            ('{resources['m02']}','M02','media','{owner}'),
            ('{resources['m03wrong']}','M03','wish','{owner}');""",self.database)
        for key in ['m06','m08','m09','m02','m03wrong']:
            with self.assertRaises(subprocess.CalledProcessError):
                run('a',f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{resources[key]}','calendar','event',NULL,1,1);")
        self.assertEqual(sql("SELECT count(*) FROM couple_calendar.event_source_links;",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.command_receipts WHERE action='calendar.source.link';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.audit_events WHERE action='calendar.source.link';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.outbox WHERE event_type LIKE 'calendar.source.%';",self.database),'0')
        source_ids=','.join(f"'{value}'" for value in resources.values())
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resources WHERE id IN ({source_ids}) AND deleted_at IS NULL AND version=1;",self.database),'5')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{uuid.uuid4()}','M10','account','{owner}');",self.database)

        def make_space(invitation,space,token):
            sql(f"""BEGIN;
              INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('{token}',64));
              UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
              UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
              INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
              INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
              COMMIT;""",self.database)
        invitation1,space1=[str(uuid.uuid4()) for _ in range(2)]
        make_space(invitation1,space1,'d')
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}');"),'2')
        self.assertEqual(run('a',f"SELECT string_agg(DISTINCT role,',' ORDER BY role) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}');"),'editor,viewer')
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}') o WHERE o.recipient_id='{outsider}';"),'0')
        self.assertEqual(run('a',f"SELECT recipient_name FROM app_internal.resource_sharing_options(repeat('a',64),'{event}') LIMIT 1;"),'Test Account B')

        commenter_command=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{commenter_command}','{event}','{space1}','{partner}','commenter',1,true);")
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{event}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{commenter_command}';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.outbox WHERE event_type='permission.granted';",self.database),'0')

        viewer_command=str(uuid.uuid4())
        grant_viewer=run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{viewer_command}','{event}','{space1}','{partner}','viewer',1,true);")
        self.assertEqual(run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{viewer_command}','{event}','{space1}','{partner}','viewer',1,true);"),grant_viewer)
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{event}' AND role='viewer' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE event_type='permission.granted' AND source_id='{event}';",self.database),'1')
        self.assertEqual(sql(f"SELECT version FROM account_platform.resources WHERE id='{event}';",self.database),'2')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'1')
        self.assertEqual(run('c',f"SELECT app_internal.can_read_resource(repeat('c',64),'{event}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');"),'1')
        self.assertEqual(run('c',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('c',64),'{event}');"),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','viewer',1,true);")
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{event}' AND revoked_at IS NULL;",self.database),'1')

        revoke_command=str(uuid.uuid4())
        self.assertEqual(run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{revoke_command}','{event}','{grant_viewer}',2,true);"),grant_viewer)
        self.assertEqual(run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{revoke_command}','{event}','{grant_viewer}',2,true);"),grant_viewer)
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');"),'0')
        self.assertEqual(sql(f"SELECT version FROM account_platform.resources WHERE id='{event}';",self.database),'3')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE event_type='permission.revoked' AND source_id='{event}';",self.database),'1')
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}');"),'2')
        viewer_grant2=run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','viewer',3,true);")
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'1')

        plan,activity,activity2=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES
            ('{plan}','M03','date_plan','{owner}'),('{activity}','M04','activity','{owner}'),('{activity2}','M04','activity','{owner}');""",self.database)
        link1=run('a',f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{plan}','calendar','event',NULL,1,1);")
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        plan_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{plan_grant}','{plan}','{owner}','{partner}','{space1}','viewer');",self.database)
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'1')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;"),'1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{plan_grant}';",self.database)
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');"),'1')

        run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{viewer_grant2}',4,true);")
        event_editor_grant=run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','editor',5,true);")
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
            ('{uuid.uuid4()}','{plan}','{owner}','{partner}','{space1}','editor'),
            ('{uuid.uuid4()}','{activity}','{owner}','{partner}','{space1}','editor'),
            ('{uuid.uuid4()}','{activity2}','{owner}','{partner}','{space1}','editor');""",self.database)
        link2=run('b',f"SELECT app_internal.link_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{activity}','calendar','event',NULL,1,1);")
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'2')
        self.assertEqual(run('b',f"SELECT app_internal.unlink_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{link1}',1);"),'2')
        self.assertEqual(sql(f"SELECT state||'|'||version FROM couple_calendar.event_source_links WHERE id='{link1}';",self.database),'unlinked|2')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{activity}' AND grantee_id='{partner}' AND role='editor' AND revoked_at IS NULL;",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            run('b',f"SELECT app_internal.unlink_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{link2}',1);")
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_source_links WHERE id='{link2}';",self.database),'linked')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{event_editor_grant}',6,true);")
        run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','viewer',7,true);")
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            run('b',f"SELECT app_internal.link_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{activity2}','calendar','event',NULL,1,1);")
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_source_links WHERE event_id='{event}';",self.database),'2')

        def register_due(token,title):
            return sql(f"""SET ROLE {role}; WITH t AS (SELECT date_trunc('minute',now())+interval '30 minutes' AS a)
              SELECT app_internal.register_calendar_event(repeat('{token}',64),'{uuid.uuid4()}','{title}','personal',NULL,'confirmed',
                false,(a AT TIME ZONE 'UTC')::date,NULL,'UTC',a AT TIME ZONE 'UTC',a,0::smallint,
                (a+interval '1 hour') AT TIME ZONE 'UTC',a+interval '1 hour',0::smallint) FROM t;""",self.database)
        event2=register_due('a','Frozen reminder')
        run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{space1}','{partner}','viewer',1,true);")
        day2=sql(f"SELECT start_date::text FROM couple_calendar.events WHERE id='{event2}';",self.database)
        run('b',f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[60],true);")
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'scheduled')
        sql(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space1}','{owner}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space1}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space1}';
          COMMIT;""",self.database)
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'cancelled')
        self.assertEqual(run('b',"SELECT app_internal.process_due_calendar_reminders(repeat('b',64));"),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event2}';",self.database),'0')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event2}')::int;"),'1')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event2}');"),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            run('b',f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[120],true);")
        with self.assertRaises(subprocess.CalledProcessError):
            run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{space1}','{partner}','editor',2,true);")
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event2}');"),'0')

        invitation2,space2=[str(uuid.uuid4()) for _ in range(2)]
        make_space(invitation2,space2,'e')
        event3=register_due('a','Expired grace reminder')
        run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event3}','{space2}','{partner}','viewer',1,true);")
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event3}')::int;"),'1')
        sql(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
            VALUES ('{space2}','{owner}',now()-interval '31 days');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space2}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space2}';
          COMMIT;""",self.database)
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event3}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event3}');"),'0')
        self.assertEqual(sql("SELECT count(*) FROM couple_calendar.event_source_links WHERE source_module NOT IN ('M01','M03','M04');",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema IN ('bucket_list','couple_interaction') OR (table_schema='special_moments' AND table_name NOT IN ('secret_surprises','time_capsules'));",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema='special_moments' AND table_name='secret_surprises';",self.database),'1')

    def test_m05_event_media_reference_rechecks_media_acl_and_never_copies_source(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        outsider='10000000-0000-4000-8000-000000000003'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active') ON CONFLICT (id) DO NOTHING;",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
                   ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour'),
                   ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');""",self.database)
        event=sql(f"SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Media reference','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Private photo','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        usage=sql(f"SELECT app_internal.register_media_usage_link(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,'M05','{event}','{uuid.uuid4()}','event',true);",self.database)
        listing=lambda token: sql(f"SELECT count(*) FROM app_internal.list_calendar_event_media(repeat('{token}',64),'{event}');",self.database)
        self.assertEqual(listing('a'),'1')
        self.assertEqual(listing('c'),'0')
        invitation,space,event_grant,media_grant=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{event_grant}','{event}','{owner}','{partner}','{space}','viewer');
COMMIT;""",self.database)
        self.assertEqual(listing('b'),'0')
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{media_grant}','{media}','{owner}','{partner}','{space}','viewer');",self.database)
        self.assertEqual(sql(f"SELECT title FROM app_internal.list_calendar_event_media(repeat('b',64),'{event}');",self.database),'Private photo')
        sql(f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{media}','{media_grant}',1,true);",self.database)
        self.assertEqual(listing('b'),'0')
        self.assertEqual(sql(f"SELECT app_internal.revoke_media_usage_link(repeat('a',64),'{uuid.uuid4()}','{usage}',true);",self.database),usage)
        self.assertEqual(sql(f"SELECT ((EXISTS(SELECT FROM couple_calendar.events WHERE id='{event}') AND EXISTS(SELECT FROM media_library.media WHERE id='{media}'))::int);",self.database),'1')

    def test_m05_diary_reference_rechecks_m01_projection_and_never_copies_source(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour');",self.database)
        role='calendar_diary_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.create_diary_entry_with_metadata(text,uuid,date,text,text,text,text[]),app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),app_internal.unlink_calendar_source(text,uuid,uuid,bigint),app_internal.list_calendar_event_sources(text,uuid),app_internal.list_calendar_event_diary_links(text,uuid),app_internal.list_calendar_linkable_diary_entries(text,uuid),app_internal.calendar_search_context(text,uuid[],date,date) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Diary reference','personal',NULL,'confirmed',true,'2028-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','2028-02-01'::date,'Private entry','body must not leak',NULL,ARRAY[]::text[]);",self.database)
        listing=lambda token: sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_diary_links(repeat('{token}',64),'{event}');",self.database)
        choices=lambda token: sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_linkable_diary_entries(repeat('{token}',64),'{event}');",self.database)
        search_links=lambda token: sql(f"SET ROLE {role}; SELECT coalesce((SELECT jsonb_array_length(links) FROM app_internal.calendar_search_context(repeat('{token}',64),ARRAY['{event}'::uuid],'2028-02-01'::date,'2028-02-01'::date)),0);",self.database)
        self.assertEqual(choices('a'),'1')
        self.assertEqual(choices('b'),'0')
        link=sql(f"SET ROLE {role}; SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{entry}','calendar','event',NULL,1,1);",self.database)
        self.assertEqual(listing('a'),'1')
        self.assertEqual(search_links('a'),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_diary_links(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(search_links('b'),'0')
        invitation,space,event_grant,diary_grant=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
 ('{event_grant}','{event}','{owner}','{partner}','{space}','viewer');
UPDATE photobooks.diary_entries SET status='published',published_at=clock_timestamp(),version=version+1 WHERE id='{entry}';
UPDATE account_platform.resources SET version=version+1 WHERE id='{entry}';
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
 ('{diary_grant}','{entry}','{owner}','{partner}','{space}','viewer');
COMMIT;""",self.database)
        self.assertEqual(listing('b'),'1')
        self.assertEqual(search_links('b'),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT title||'|'||event_date::text FROM app_internal.list_calendar_event_diary_links(repeat('b',64),'{event}');",self.database),'Private entry|2028-02-01')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{diary_grant}';",self.database)
        self.assertEqual(listing('b'),'0')
        self.assertEqual(search_links('b'),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.unlink_calendar_source(repeat('a',64),'{uuid.uuid4()}','{link}',1);",self.database),'2')
        self.assertEqual(sql(f"SELECT ((EXISTS(SELECT FROM couple_calendar.events WHERE id='{event}') AND EXISTS(SELECT FROM photobooks.diary_entries WHERE id='{entry}'))::int);",self.database),'1')

    def test_m05_link_original_recurrence_keys(self):
        migrate(database=self.database)
        for anchor, rule, days in [
            ('2027-01-04', '{"frequency":"weekly","interval":1,"count":2}', ['2027-01-04', '2027-01-11']),
            ('2027-01-04', '{"frequency":"custom","unit":"week","weekdays":[0,2],"interval":2,"count":3}',
             ['2027-01-05', '2027-01-17', '2027-01-19']),
            ('2027-01-01', '{"frequency":"monthly","interval":1,"weekdays":[1],"weekOfMonth":5,"count":2}',
             ['2027-03-29', '2027-05-31']),
            ('2028-02-29', '{"frequency":"yearly","interval":1,"count":2}', ['2028-02-29', '2029-02-28']),
        ]:
            self.assertEqual(sql(f"""SELECT d::date FROM generate_series('{anchor}'::date,
                '{anchor}'::date+800,interval '1 day') d
                WHERE app_internal.calendar_root_matches('{anchor}','{rule}',d::date);""", self.database).splitlines(), days)

    def test_m05_return_to_previous_reminder_date(self):
        migrate(database=self.database)
        seed(self.database)
        owner = '10000000-0000-4000-8000-000000000001'
        sql(f"""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES(gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour');""", self.database)
        for processed in [False, True]:
            event = sql("""SELECT app_internal.register_calendar_event(repeat('a',64),gen_random_uuid(),
                'Dinner','personal',NULL,'confirmed',true,'2031-04-01',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);""", self.database)
            for version, day, target in [(1, 1, 2), (2, 2, 1)]:
                sql(f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
                    '{event}','2031-04-0{day}',{version},NULL,'2031-04-0{day} 00:00Z','2031-04-0{day+1} 00:00Z',ARRAY[10],true);""", self.database)
                if version == 1:
                    status = "state='processed',processed_at=now()" if processed else "state='cancelled'"
                    sql(f"UPDATE couple_calendar.event_reminder_configs SET enabled=false,{status} WHERE event_id='{event}';", self.database)
                sql(f"""SELECT app_internal.edit_calendar_event(repeat('a',64),gen_random_uuid(),'{event}',{version},
                    'Dinner','personal',NULL,true,'2031-04-0{target}',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{{}}'::jsonb);""", self.database)
            self.assertEqual(sql(f"""SELECT occurrence_date,state,enabled FROM couple_calendar.event_reminder_configs
                WHERE event_id='{event}' AND (enabled OR processed_at IS NOT NULL);""", self.database),
                '2031-04-01|processed|f' if processed else '2031-04-01|scheduled|t')

    def test_m05_event_edit_is_versioned_and_preserves_reminders(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
                   ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour');""", self.database)
        role='calendar_edit_probe_'+uuid.uuid4().hex
        signature='text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.edit_calendar_event({signature}),app_internal.edit_calendar_event({signature},jsonb),app_internal.calendar_event_attributes(text,uuid),app_internal.register_calendar_event_with_recurrence(text,uuid,text,text,text,text,boolean,date,date,text,timestamp,timestamptz,smallint,timestamp,timestamptz,smallint,jsonb,text),app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean),app_internal.list_calendar_event_revisions(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"""SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}',
            'Dinner','personal',NULL,'confirmed',false,'2028-02-29'::date,NULL,'Europe/Paris',
            '2028-02-29 18:30'::timestamp,'2028-02-29 17:30Z'::timestamptz,60::smallint,
            '2028-02-29 19:30'::timestamp,'2028-02-29 18:30Z'::timestamptz,60::smallint);""",self.database)
        sql(f"""SET ROLE {role}; SELECT app_internal.configure_calendar_reminders(repeat('a',64),'{uuid.uuid4()}',
            '{event}','2028-02-29'::date,1,NULL,'2028-02-29 17:30Z'::timestamptz,'2028-02-29 18:30Z'::timestamptz,ARRAY[60],true);""",self.database)
        command=str(uuid.uuid4())
        edit=f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('a',64),'{command}','{event}',1,
            'Dinner moved','personal','Updated plan',false,'2028-03-01'::date,NULL,'Europe/Paris',
            '2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,
            '2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);"""
        self.assertEqual(sql(edit,self.database),'2')
        self.assertEqual(sql(edit,self.database),'2')
        self.assertEqual(sql(f"SELECT title||'|'||version::text||'|'||start_at::text FROM couple_calendar.events WHERE id='{event}';",self.database),'Dinner moved|2|2028-03-01 18:00:00+00')
        self.assertEqual(sql(f"SELECT state||'|'||enabled::text||'|'||occurrence_date::text||'|'||starts_at::text FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'scheduled|true|2028-03-01|2028-03-01 18:00:00+00')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT string_agg(action,',' ORDER BY revision) FROM app_internal.list_calendar_event_revisions(repeat('a',64),'{event}');",self.database),'created,updated')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(edit.replace(f"'{command}'", f"'{uuid.uuid4()}'"),self.database)

        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{event}','{owner}','{partner}','{space}','editor');
COMMIT;""",self.database)
        editor_command=str(uuid.uuid4())
        editor_edit=f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{editor_command}','{event}',2,
            'Partner edit','personal','Updated by editor',false,'2028-03-01'::date,NULL,'Europe/Paris',
            '2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,
            '2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);"""
        with self.assertRaises(subprocess.CalledProcessError):
            sql(editor_edit[:-2] + """,'{"status":"completed"}'::jsonb);""",self.database)
        editor_edit = editor_edit[:-2] + """,'{"location":"Gallery","status":"tentative"}'::jsonb);"""
        self.assertEqual(sql(editor_edit,self.database),'3')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT location||'|'||shared::text FROM app_internal.calendar_event_attributes(repeat('b',64),'{event}');",self.database),'Gallery|true')
        self.assertEqual(sql(f"SELECT title||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'Partner edit|3')
        self.assertEqual(sql(f"SELECT actor_id::text FROM couple_calendar.event_revisions WHERE event_id='{event}' AND revision=3;",self.database),partner)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{uuid.uuid4()}','{event}',2,
                'Stale edit','personal',NULL,false,'2028-03-01'::date,NULL,'Europe/Paris',
                '2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,
                '2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);""",self.database)
        # Owner and editor opened revision 2. The editor changed details at v3.
        # The owner's date change must preserve every editor field and move reminders.
        moved = edit.replace(command, str(uuid.uuid4())).replace(f"'{event}',1,", f"'{event}',2,").replace("2028-03-01", "2028-03-02")
        moved = moved[:-2] + """,'{"status":"confirmed","location":null}'::jsonb);"""
        self.assertEqual(sql(moved,self.database),'4')
        self.assertEqual(sql(f"SELECT title||'|'||description||'|'||location||'|'||status||'|'||start_date FROM couple_calendar.events WHERE id='{event}';",self.database),'Partner edit|Updated by editor|Gallery|tentative|2028-03-02')
        self.assertEqual(sql(f"SELECT starts_at FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'2028-03-02 18:00:00+00')
        # Same stale time, different proposed date: reject instead of overwriting.
        with self.assertRaises(subprocess.CalledProcessError):
            sql(moved.replace("2028-03-02", "2028-03-03").replace("repeat('a',64)", "repeat('b',64)"),self.database)
        rename = editor_edit.replace(editor_command,str(uuid.uuid4())).replace(f"'{event}',2,", f"'{event}',3,").replace("Partner edit","Latest title")
        self.assertEqual(sql(rename,self.database),'5')
        self.assertEqual(sql(moved,self.database),'4')
        self.assertEqual(sql(f"SELECT title||'|'||version||'|'||start_date FROM couple_calendar.events WHERE id='{event}';",self.database),'Latest title|5|2028-03-02')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{event}' AND event_type='calendar.event.edited';",self.database),'4')
        viewer_grant=str(uuid.uuid4())
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{viewer_grant}','{event}','{owner}','{partner}','{space}','viewer');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{uuid.uuid4()}','{event}',3,'Denied','personal',NULL,false,'2028-03-01'::date,NULL,'Europe/Paris','2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,'2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{viewer_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(editor_edit,self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{uuid.uuid4()}','{event}',3,'Revoked','personal',NULL,false,'2028-03-01'::date,NULL,'Europe/Paris','2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,'2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.calendar_event_attributes(repeat('b',64),'{event}');",self.database),'0')
        complete = editor_edit.replace("repeat('b',64)", "repeat('a',64)").replace(editor_command,str(uuid.uuid4())).replace(f"'{event}',2,",f"'{event}',5,").replace('tentative','completed').replace('Partner edit','Latest title').replace('2028-03-01','2028-03-02')
        self.assertEqual(sql(complete,self.database),'6')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_reminder_configs WHERE event_id='{event}' AND enabled;",self.database),'0')
        create = f"""SET ROLE {role}; SELECT app_internal.register_calendar_event_with_recurrence(repeat('a',64),'{uuid.uuid4()}',
            'Test place','personal',NULL,'confirmed',true,'2029-02-01',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'Park');"""
        place = sql(create,self.database)
        self.assertEqual(sql(create,self.database),place)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(create.replace("'Park'", "'Cafe'"),self.database)
        self.assertEqual(sql(f"SELECT snapshot->>'location' FROM couple_calendar.event_revisions WHERE event_id='{place}' AND revision=1;",self.database),'Park')
        item = sql(f"SELECT app_internal.trash_calendar_event(repeat('a',64),'{uuid.uuid4()}','{place}',1,'event',true);",self.database)
        sql(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{uuid.uuid4()}','{item}');",self.database)

        def change_place(version, title, day, location):
            details = json.dumps({"location": location, "status": "confirmed"})
            return sql(f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(
                repeat('a',64),'{uuid.uuid4()}','{place}',{version},'{title}','personal',NULL,true,
                '{day}'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{details}'::jsonb);""",self.database)

        with self.assertRaises(subprocess.CalledProcessError):
            change_place(1, 'Before Trash', '2029-02-01', 'Park')
        self.assertEqual(change_place(3, 'Restored', '2029-02-01', 'Cafe'), '4')
        self.assertEqual(change_place(3, 'Test place', '2029-02-02', 'Park'), '5')
        self.assertEqual(sql(f"SELECT title||'|'||location||'|'||start_date FROM couple_calendar.events WHERE id='{place}';",self.database),'Restored|Cafe|2029-02-02')

    def test_m05_calendar_preferences_are_private_versioned_and_idempotent(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='calendar_preferences_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_calendar_preferences(text),app_internal.update_calendar_preferences(text,uuid,bigint,text,text,boolean,boolean,boolean,integer[]) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        read=f"SET ROLE {role}; SELECT week_start||'|'||default_view||'|'||show_personal::text||'|'||show_shared::text||'|'||version::text FROM app_internal.read_calendar_preferences(repeat('a',64));"
        self.assertEqual(sql(read,self.database),'monday|month|true|true|0')
        command=str(uuid.uuid4())
        update=f"SET ROLE {role}; SELECT app_internal.update_calendar_preferences(repeat('a',64),'{command}',0,'sunday','agenda',false,true,false,ARRAY[10,60]);"
        self.assertEqual(sql(update,self.database),'1')
        self.assertEqual(sql(update,self.database),'1')
        self.assertEqual(sql(read,self.database),'sunday|agenda|false|true|1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(update.replace("'agenda'","'day'"),self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_calendar_preferences(repeat('b',64));",self.database),'0')

    def test_m05_purge_releases_sources_only_once_even_during_unlink(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        def query(statement):
            return sql(statement,self.database)
        query(f"""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');""")
        def call(name,args):
            return f"SELECT app_internal.{name}(repeat('a',64),'{uuid.uuid4()}',{args});"
        def event():
            return query(call('register_calendar_event',"'Reference','personal',NULL,'confirmed',true,'2028-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL"))
        first,second,third=event(),event(),event()
        entry=query(call('create_diary_entry_with_metadata',"'2028-02-01'::date,'Private entry','Original',NULL,ARRAY[]::text[]"))
        media=query(call('register_media',f"'Private photo','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64)"))
        query(call('register_media_usage_link',f"'{media}',NULL,'M05','{first}','{uuid.uuid4()}','event',true"))
        def attach(target,source):
            return query(call('link_calendar_source',f"'{target}','{source}','calendar','event',NULL,1,1"))
        def choices():
            return query(f"SELECT count(*) FROM app_internal.list_calendar_linkable_diary_entries(repeat('a',64),'{third}') WHERE entry_id='{entry}';")
        diary_link=attach(first,entry)
        plan,activity=uuid.uuid4(),uuid.uuid4()
        query(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id)
            VALUES ('{plan}','M03','date_plan','{owner}'),('{activity}','M04','activity','{owner}');""")
        plan_link=attach(first,plan)
        activity_link=attach(first,activity)
        query(f"UPDATE couple_calendar.event_source_links SET state=CASE WHEN id='{plan_link}' THEN 'pending_sync' ELSE 'conflict' END WHERE id IN ('{plan_link}','{activity_link}');")
        trashed=query(call('trash_calendar_event',f"'{first}',1,'event',true"))
        self.assertEqual(choices(),'0')
        query(call('restore_trashed_item',f"'{trashed}'"))
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{first}');"),'3')
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.list_calendar_event_media(repeat('a',64),'{first}');"),'1')
        item=query(call('trash_calendar_event',f"'{first}',3,'event',true"))
        purge=call('purge_trashed_item',f"'{item}'")
        def race(statement):
            gate.wait(timeout=10)
            return query(statement)
        for target,link,statement in [(first,plan_link,purge),(second,None,"SELECT app_internal.purge_expired_trashed_items(repeat('a',64));")]:
            if target==second:
                link=attach(second,entry)
                expired=query(call('trash_calendar_event',f"'{second}',1,'event',true"))
                query(f"UPDATE account_platform.trashed_items SET expires_at=clock_timestamp()-interval '1 second' WHERE id='{expired}';")
            gate=Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                cleanup=pool.submit(race,statement)
                unlink=pool.submit(race,call('unlink_calendar_source',f"'{link}',1"))
                self.assertEqual(cleanup.result(),item if target==first else '1')
                try:
                    self.assertEqual(unlink.result(),'2')
                except subprocess.CalledProcessError as error:
                    self.assertIn('calendar unlink conflict',str(error.stderr))
            self.assertEqual(query(statement),item if target==first else '0')
            self.assertEqual(choices(),'1')
            self.assertEqual(query(f"""SELECT count(*) FROM couple_calendar.event_source_links l
                JOIN app_internal.outbox o ON o.source_id=l.id AND o.source_revision=l.version
                JOIN app_internal.audit_events a ON a.command_id=o.command_id AND a.resource_id=l.event_id
                WHERE l.event_id='{target}' AND l.state='unlinked' AND l.version=2
                AND o.event_type='calendar.source.unlinked';"""),'3' if target==first else '1')
        self.assertEqual(query(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{first}' AND revoked_by='{owner}' AND revoked_at IS NOT NULL;"),'1')
        self.assertEqual(query(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{entry}','{media}','{plan}','{activity}') AND deleted_at IS NULL AND version=1;"),'4')
        self.assertNotEqual(attach(third,entry),diary_link)
        self.assertNotEqual(attach(third,plan),plan_link)
        active_link=attach(third,activity)
        self.assertNotEqual(active_link,activity_link)
        self.assertEqual(query(call('cancel_calendar_event',f"'{third}',1,'event',true")),'2')
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{third}');"),'3')
        self.assertEqual(query(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{plan}','{activity}') AND deleted_at IS NULL AND version=1;"),'2')
        final_item=query(call('trash_calendar_event',f"'{third}',2,'event',true"))
        runtime_unlink="SET ROLE ourspace_runtime; "+call('unlink_calendar_source',f"'{third}','{active_link}',1")
        gate=Barrier(2)
        with ThreadPoolExecutor(max_workers=2) as pool:
            cleanup=pool.submit(race,call('purge_trashed_item',f"'{final_item}'"))
            denied=pool.submit(race,runtime_unlink)
            self.assertEqual(cleanup.result(),final_item)
            with self.assertRaises(subprocess.CalledProcessError) as rejection:
                denied.result()
            self.assertIn('calendar unlink denied',str(rejection.exception.stderr))
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{active_link}' AND event_type='calendar.source.unlinked' AND source_revision=2;"),'1')

    def test_m05_event_trash_restore_preserves_identity_and_future_reminders(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='calendar_trash_probe_'+uuid.uuid4().hex
        signature='text,uuid,uuid,bigint,text,boolean'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean),app_internal.trash_calendar_event({signature}),app_internal.restore_trashed_item(text,uuid,uuid),app_internal.purge_trashed_item(text,uuid,uuid),app_internal.purge_expired_trashed_items(text),app_internal.list_trashed_items(text) TO {role};",self.database)
        event=sql(f"""SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Trash me','appointment',NULL,'confirmed',false,'2028-06-01'::date,NULL,'UTC','2028-06-01 10:00'::timestamp,'2028-06-01 10:00Z'::timestamptz,0::smallint,'2028-06-01 11:00'::timestamp,'2028-06-01 11:00Z'::timestamptz,0::smallint);""",self.database)
        sql(f"SET ROLE {role}; SELECT app_internal.configure_calendar_reminders(repeat('a',64),'{uuid.uuid4()}','{event}','2028-06-01'::date,1,NULL,'2028-06-01 10:00Z'::timestamptz,'2028-06-01 11:00Z'::timestamptz,ARRAY[60],true);",self.database)
        command=str(uuid.uuid4())
        trash=f"SET ROLE {role}; SELECT app_internal.trash_calendar_event(repeat('a',64),'{command}','{event}',1,'event',true);"
        item=sql(trash,self.database)
        self.assertEqual(sql(trash,self.database),item)
        self.assertEqual(sql(f"SELECT source_module||':'||source_type||':'||state FROM account_platform.trashed_items WHERE id='{item}';",self.database),'M05:event:trashed')
        self.assertEqual(sql(f"SELECT expires_at-trashed_at=interval '30 days' FROM account_platform.trashed_items WHERE id='{item}';",self.database),'t')
        self.assertEqual(sql(f"SELECT status||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'confirmed|2')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{event}';",self.database),'t')
        self.assertEqual(sql(f"SELECT state||'|'||enabled::text FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'cancelled|false')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_trashed_items(repeat('a',64)) WHERE id='{item}';",self.database),'1')
        restore_command=str(uuid.uuid4())
        restore=f"SET ROLE {role}; SELECT app_internal.restore_trashed_item(repeat('a',64),'{restore_command}','{item}');"
        self.assertEqual(sql(restore,self.database),item)
        self.assertEqual(sql(restore,self.database),item)
        self.assertEqual(sql(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{event}';",self.database),'t')
        self.assertEqual(sql(f"SELECT status||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'confirmed|3')
        self.assertEqual(sql(f"SELECT state||'|'||enabled::text FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'scheduled|true')
        self.assertEqual(sql(f"SELECT string_agg(action,',' ORDER BY revision) FROM couple_calendar.event_revisions WHERE event_id='{event}';",self.database),'created,trashed,restored')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.events WHERE id='{event}';",self.database),'1')
        manual_event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Purge me manually','appointment',NULL,'confirmed',true,'2028-06-02'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        manual_item=sql(f"SET ROLE {role}; SELECT app_internal.trash_calendar_event(repeat('a',64),'{uuid.uuid4()}','{manual_event}',1,'event',true);",self.database)
        manual_purge=f"SET ROLE {role}; SELECT app_internal.purge_trashed_item(repeat('a',64),'{uuid.uuid4()}','{manual_item}');"
        self.assertEqual(sql(manual_purge,self.database),manual_item)
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{manual_item}';",self.database),'purged')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{manual_event}';",self.database),'t')
        expired_event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Purge me after expiry','appointment',NULL,'confirmed',true,'2028-06-03'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        expired_item=sql(f"SET ROLE {role}; SELECT app_internal.trash_calendar_event(repeat('a',64),'{uuid.uuid4()}','{expired_event}',1,'event',true);",self.database)
        sql(f"UPDATE account_platform.trashed_items SET expires_at=clock_timestamp()-interval '1 second' WHERE id='{expired_item}';",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.purge_expired_trashed_items(repeat('a',64));",self.database),'1')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{expired_item}';",self.database),'purged')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{expired_event}';",self.database),'t')
        sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)
    def test_m05_reminder_due_now_stale_quiet_and_series_fences(self):
        migrate(database=self.database)
        seed(self.database)
        def query(statement):
            return sql(statement, self.database)

        query("""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            SELECT gen_random_uuid(),id,repeat(CASE WHEN right(id::text,1)='1' THEN 'a' ELSE 'b' END,64),
              now()+interval '1 hour' FROM account_platform.accounts;
            INSERT INTO account_platform.personal_preferences(user_id,timezone)
            SELECT id,'UTC' FROM account_platform.accounts;""")
        event = query("""SELECT app_internal.register_calendar_event(repeat('a',64),gen_random_uuid(),
            'Private','personal',NULL,'confirmed',true,(now() AT TIME ZONE 'UTC')::date,
            NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);""")
        configure = f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
            '{event}',(now() AT TIME ZONE 'UTC')::date,1,NULL,NULL,NULL,ARRAY[0,60],true);"""
        query(configure)
        with self.assertRaises(subprocess.CalledProcessError):
            query(configure.replace("repeat('a',64)", "repeat('b',64)"))
        process = "SELECT app_internal.process_due_calendar_reminders(repeat('a',64));"
        self.assertEqual(query(process), '1')
        self.assertEqual(query(process), '0')
        self.assertEqual(query(f"SELECT string_agg(state,',' ORDER BY offset_minutes) FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';"), 'processed,skipped')
        self.assertEqual(query("SELECT count(*) FROM app_internal.read_notifications(repeat('b',64));"), '0')
        query(f"UPDATE couple_calendar.events SET start_date=start_date+1,version=version+1 WHERE id='{event}';")
        self.assertEqual(query("SELECT count(*) FROM app_internal.read_notifications(repeat('a',64));"), '0')
        series = query("""SELECT app_internal.register_calendar_event_with_recurrence(repeat('a',64),gen_random_uuid(),
            'Weekly','personal',NULL,'confirmed',true,current_date+1,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
            jsonb_build_object('frequency','weekly','interval',1,'count',5));""")
        query(f"""INSERT INTO account_platform.notification_preferences(account_id,quiet_hours_enabled,quiet_start_minutes,quiet_end_minutes)
            SELECT owner_id,true,(floor(extract(epoch FROM (now() AT TIME ZONE 'UTC')::time)/60)::int+1430)%1440,
              (floor(extract(epoch FROM (now() AT TIME ZONE 'UTC')::time)/60)::int+10)%1440
            FROM couple_calendar.events WHERE id='{series}';
            SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),'{series}',
              current_date+d,1,1,NULL,NULL,ARRAY[0,1440],true) FROM unnest(ARRAY[1,8,15]) d;""")
        self.assertEqual(query(process), '0')
        self.assertEqual(query(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{series}' AND occurrence_date=current_date+1 AND offset_minutes=1440;"), 'skipped')
        query(f"""SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),gen_random_uuid(),
            '{series}',current_date+8,'this_occurrence',current_date+9,false);
            SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),gen_random_uuid(),
            '{series}',current_date+15,'this_and_following',NULL,true);""")
        self.assertEqual(query(f"SELECT count(*) FROM couple_calendar.event_reminder_configs WHERE event_id='{series}' AND state='cancelled';"), '4')
        query(f"UPDATE couple_calendar.events SET status='cancelled' WHERE id='{series}';")
        self.assertEqual(query(f"SELECT count(*) FROM couple_calendar.event_reminder_configs WHERE event_id='{series}' AND enabled;"), '0')

    def test_m05_recurrence_pattern_acl_history_and_month_end(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        query("""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            SELECT gen_random_uuid(),id,repeat(CASE WHEN right(id::text,1)='1' THEN 'a' ELSE 'b' END,64),
              now()+interval '1 hour' FROM account_platform.accounts;""")
        event = query("""SELECT app_internal.register_calendar_event_with_recurrence(
            repeat('a',64),gen_random_uuid(),'Month-end','personal',NULL,'confirmed',true,'2032-01-30',NULL,
            NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{"frequency":"daily","interval":1,"count":150}');""")
        query(f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
            '{event}',d,1,1,NULL,NULL,ARRAY[30],true)
            FROM unnest(ARRAY['2032-01-30','2032-02-28','2032-02-29','2032-03-31','2032-04-30']::date[]) AS d;""")
        def save(scope, pattern, day='2032-01-31'):
            return f"""SET ROLE ourspace_runtime;
                SELECT app_internal.apply_calendar_occurrence_change(repeat('a',64),'{uuid.uuid4()}',
                  '{event}','{day}','{scope}',
                  app_internal.calendar_occurrence_impact(repeat('a',64),'{event}','{day}')->'{scope}',
                  jsonb_build_object('pattern','{json.dumps(pattern)}'::jsonb),NULL,NULL);"""
        pattern = {'frequency': 'monthly', 'interval': 1, 'count': 3}
        command = save('this_and_following', pattern)
        for denied in [command.replace("repeat('a',64)", "repeat('b',64)"),
                       save('this_occurrence', pattern), save('entire_series', dict(pattern, interval=0))]:
            with self.assertRaises(subprocess.CalledProcessError):
                query(denied)
        self.assertEqual(query(command), 't')
        self.assertEqual(query(command), 't')
        segments = f"""SET ROLE ourspace_runtime;
            SELECT app_internal.calendar_rule_segments(repeat('a',64),'{event}');"""
        self.assertEqual(json.loads(query(segments)), [{'from': '2032-01-31', 'rule': pattern}])
        self.assertEqual(query(segments.replace("repeat('a',64)", "repeat('b',64)")), '[]')
        self.assertEqual(query(f"""SELECT string_agg(occurrence_date::text,',' ORDER BY occurrence_date)
            FROM couple_calendar.event_reminder_configs WHERE event_id='{event}' AND enabled;"""),
            '2032-01-30,2032-02-29,2032-03-31')
        with self.assertRaises(subprocess.CalledProcessError) as stale:
            query(save('this_and_following', pattern, '2032-02-28'))
        self.assertIn('calendar preview changed', stale.exception.stderr)
        with self.assertRaises(subprocess.CalledProcessError) as stale_reminder:
            query(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
                '{event}','2032-02-28',1,2,NULL,NULL,ARRAY[30],true);""")
        self.assertIn('invalid reminder day', stale_reminder.exception.stderr)
        later = {'frequency': 'weekly', 'interval': 2}
        self.assertEqual(query(save('this_and_following', later, '2032-03-31')), 't')
        self.assertEqual(len(json.loads(query(segments))), 2)
        self.assertEqual(query(save('entire_series', later)), 't')
        self.assertEqual(json.loads(query(segments)), [{'from': '2032-01-30', 'rule': later}])
        self.assertEqual(query(f"""SELECT count(*) FROM couple_calendar.event_occurrence_edits
            WHERE series_event_id='{event}';"""), '3')

        gap = query("""SELECT app_internal.register_calendar_event_with_recurrence(
            repeat('a',64),gen_random_uuid(),'Gap','personal',NULL,'confirmed',false,'2026-03-07',NULL,
            'America/New_York','2026-03-07 02:30','2026-03-07 07:30Z',-300::smallint,
            '2026-03-07 03:30','2026-03-07 08:30Z',-300::smallint,
            '{"frequency":"daily","interval":1,"count":3,"dstGapPolicy":"skip","dstFoldPolicy":"earlier"}');""")
        query(f"""SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),gen_random_uuid(),
            '{gap}','2026-03-07','this_occurrence',NULL,true);""")
        last = save('entire_series', {'frequency': 'daily', 'interval': 1, 'count': 2}, '2026-03-09').replace(event,gap)
        with self.assertRaises(subprocess.CalledProcessError) as empty:
            query(last)
        self.assertIn('no remaining occurrences', empty.exception.stderr)
        self.assertEqual(query(segments.replace(event, gap)), '[]')
        self.assertEqual(query(last.replace('"count": 2', '"count": 3')), 't')

    def test_m05_occurrence_clock_keeps_fold_and_pending_reminders_only(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        query("""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            SELECT gen_random_uuid(),id,repeat(CASE WHEN right(id::text,1)='1' THEN 'a' ELSE 'b' END,64),
              now()+interval '1 hour' FROM account_platform.accounts;""")
        series = query("""SELECT app_internal.register_calendar_event_with_recurrence(
            repeat('a',64),gen_random_uuid(),'Fold','personal',NULL,'confirmed',false,'2032-11-07',NULL,
            'America/New_York','2032-11-07 01:30','2032-11-07 06:30Z',-300::smallint,
            '2032-11-07 02:30','2032-11-07 07:30Z',-300::smallint,
            '{"frequency":"weekly","interval":1,"count":3,"dstGapPolicy":"skip","dstFoldPolicy":"earlier"}');""")
        query(f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
              '{series}','2032-11-07',1,1,'2032-11-07 06:30Z','2032-11-07 07:30Z',ARRAY[0,15,60],true);
            UPDATE couple_calendar.event_reminder_configs SET state='processed',processed_at=now()
              WHERE event_id='{series}' AND offset_minutes=15;
            UPDATE couple_calendar.event_reminder_configs SET enabled=false,state='cancelled'
              WHERE event_id='{series}' AND offset_minutes=60;""")
        command = str(uuid.uuid4())
        edit = f"""SET ROLE ourspace_runtime;
            SELECT app_internal.apply_calendar_occurrence_change(repeat('a',64),'{command}',
              '{series}','2032-11-07','this_occurrence',
              app_internal.calendar_occurrence_impact(repeat('a',64),'{series}','2032-11-07')->'this_occurrence',
              jsonb_build_object('timing',jsonb_build_object('start','01:30','end','03:00')),NULL,NULL);"""
        with self.assertRaises(subprocess.CalledProcessError):
            query(edit.replace("repeat('a',64)", "repeat('b',64)"))
        self.assertEqual(query(edit), 't')
        self.assertEqual(query(edit), 't')
        self.assertEqual(query(f"""SELECT count(*) FROM couple_calendar.event_occurrence_edits
            WHERE series_event_id='{series}' AND command_id='{command}';"""), '1')
        self.assertEqual(query(f"""SELECT string_agg(state||'/'||enabled::text||'/'||
            to_char(starts_at AT TIME ZONE 'UTC','HH24:MI')||'/'||
            to_char(ends_at AT TIME ZONE 'UTC','HH24:MI'),',' ORDER BY offset_minutes)
            FROM couple_calendar.event_reminder_configs WHERE event_id='{series}';"""),
            'scheduled/true/06:30/08:00,processed/false/06:30/07:30,cancelled/false/06:30/07:30')

    def test_m05_recurrence_series_exception_acl_and_retry(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='calendar_recurrence_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event_with_recurrence(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint,jsonb),app_internal.list_calendar_event_recurrence(text,date,date),app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean),app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        rule="'{\"frequency\":\"weekly\",\"interval\":1,\"weekdays\":[6],\"count\":4,\"dstGapPolicy\":\"skip\",\"dstFoldPolicy\":\"earlier\"}'::jsonb"
        statement=f"SET ROLE {role}; SELECT app_internal.register_calendar_event_with_recurrence(repeat('a',64),'{command}','Saturday walk','personal',NULL,'tentative',true,'2026-06-06'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,{rule});"
        event=sql(statement,self.database)
        self.assertEqual(sql(statement,self.database),event)
        changed_rule="'{\"frequency\":\"weekly\",\"interval\":2,\"weekdays\":[6],\"count\":4,\"dstGapPolicy\":\"skip\",\"dstFoldPolicy\":\"earlier\"}'::jsonb"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace(rule,changed_rule),self.database)
        for ending in ('2026-06-05', '2026-02-30'):
            invalid = json.dumps({"frequency":"weekly","interval":1,"endDate":ending})
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement.replace(command,str(uuid.uuid4())).replace(rule,"'"+invalid+"'::jsonb"),self.database)
        rows=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(s)),'[]') FROM app_internal.list_calendar_event_recurrence(repeat('a',64),'2026-06-01'::date,'2026-06-30'::date) s;",self.database))
        self.assertEqual(len(rows),1)
        self.assertEqual(rows[0]['recurrence_rule']['frequency'],'weekly')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        exception_command=str(uuid.uuid4())
        exception=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_exception(repeat('a',64),'{exception_command}','{event}','2026-06-13'::date,'2026-06-14'::date,false);"
        self.assertEqual(sql(exception,self.database),'t')
        self.assertEqual(sql(exception,self.database),'t')
        rows=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(s)),'[]') FROM app_internal.list_calendar_event_recurrence(repeat('a',64),'2026-06-01'::date,'2026-06-30'::date) s;",self.database))
        self.assertEqual(rows[0]['exceptions']['2026-06-13']['startDate'],'2026-06-14')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{exception_command}';",self.database),'1')
        cancelled_date_command=str(uuid.uuid4())
        cancelled_date=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{cancelled_date_command}','{event}','2026-06-20'::date,'this_occurrence',NULL,true);"
        self.assertEqual(sql(cancelled_date,self.database),'t')
        sql(f"SET ROLE {role}; DO $assert$ BEGIN PERFORM app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{uuid.uuid4()}','{event}','2026-06-20'::date,'this_occurrence','2026-06-21'::date,false); RAISE EXCEPTION 'scoped cancellation fence did not reject resurrection' USING ERRCODE='P0001'; EXCEPTION WHEN serialization_failure THEN NULL; END $assert$;",self.database)
        sql(f"SET ROLE {role}; DO $assert$ BEGIN PERFORM app_internal.set_calendar_event_exception(repeat('a',64),'{uuid.uuid4()}','{event}','2026-06-20'::date,'2026-06-21'::date,false); RAISE EXCEPTION 'legacy cancellation fence did not reject resurrection' USING ERRCODE='P0001'; EXCEPTION WHEN serialization_failure THEN NULL; END $assert$;",self.database)
        self.assertEqual(sql(f"SELECT is_cancelled::text FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id='{event}' AND original_date='2026-06-20';",self.database),'true')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_recurrence(repeat('b',64),'2026-06-01'::date,'2026-06-30'::date);",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_exception(repeat('b',64),gen_random_uuid(),'{event}','2026-06-20'::date,NULL,true);",self.database)
        def impact(token):
            return sql(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.calendar_occurrence_impact(repeat('{token}',64),'{event}','2026-06-13');""",self.database)
        self.assertEqual(impact('b'),'')
        preview=json.loads(impact('a'))
        self.assertEqual(preview['this_occurrence']['moved'],1)
        self.assertEqual(preview['this_occurrence']['cancelled'],0)
        self.assertEqual(preview['this_and_following']['cancelled'],1)
        self.assertEqual(preview['entire_series']['cancelled'],1)
        expected=json.dumps(preview['this_occurrence'])
        edit_id=str(uuid.uuid4())
        reviewed=f"""SET ROLE ourspace_runtime;
            SELECT app_internal.apply_calendar_occurrence_change(repeat('a',64),'{edit_id}',
            '{event}','2026-06-13','this_occurrence','{expected}'::jsonb,
            jsonb_build_object('title','Reviewed'),NULL,NULL);"""
        self.assertEqual(sql(reviewed,self.database),'t')
        self.assertEqual(sql(reviewed,self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError) as stale:
            sql(reviewed.replace(edit_id,str(uuid.uuid4())),self.database)
        self.assertIn('calendar preview changed',stale.exception.stderr)
        self.assertEqual(json.loads(impact('a'))['this_occurrence']['edited'],1)
        following_command=str(uuid.uuid4())
        following=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{following_command}','{event}','2026-06-20'::date,'this_and_following',NULL,true);"
        self.assertEqual(sql(following,self.database),'t')
        self.assertEqual(sql(following,self.database),'t')
        recurrence=json.loads(sql(f"SELECT recurrence_rule FROM couple_calendar.event_series WHERE event_id='{event}';",self.database))
        self.assertEqual(recurrence['endDate'],'2026-06-19')
        self.assertNotIn('count',recurrence)
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id='{event}';",self.database),'2')
        whole_command=str(uuid.uuid4())
        whole=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{whole_command}','{event}','2026-06-13'::date,'entire_series',NULL,true);"
        self.assertEqual(sql(whole,self.database),'t')
        self.assertEqual(sql(whole,self.database),'t')
        self.assertEqual(sql(f"SELECT status FROM couple_calendar.events WHERE id='{event}';",self.database),'cancelled')
        # A single cancellation and an entire-series cancellation share the same
        # outbox event type, even when the Event itself is still at version 1.
        fresh = sql(statement.replace(command, str(uuid.uuid4())),self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.cancel_calendar_event(repeat('a',64),gen_random_uuid(),'{fresh}',1,'event',true);",self.database)
        first = whole.replace(event,fresh).replace(whole_command,str(uuid.uuid4())).replace('entire_series','this_occurrence')
        last = whole.replace(event,fresh).replace(whole_command,str(uuid.uuid4())).replace('2026-06-13','2026-06-20')
        self.assertEqual(sql(first,self.database),'t')
        self.assertEqual(sql(last,self.database),'t')
        self.assertEqual(sql(last,self.database),'t')
        self.assertEqual(sql(f"SELECT array_agg(source_revision ORDER BY source_revision) FROM app_internal.outbox WHERE source_id='{fresh}' AND event_type='calendar.event.occurrence_scope';",self.database),'{2,3}')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(following.replace(following_command,str(uuid.uuid4())),self.database)

    def test_m01_diary_timeline_sharing_history_and_lifecycle(self):
        migrate(database=self.database)
        sql(r"""
DO $test$
DECLARE
  uid uuid:=gen_random_uuid();
  partner uuid:=gen_random_uuid();
  invitation uuid:=gen_random_uuid();
  space_id_value uuid:=gen_random_uuid();
  a text:=md5(uid::text)||md5(uid::text);
  b text:=md5(partner::text)||md5(uid::text);
  entry uuid;
  cmd uuid:=gen_random_uuid();
  target jsonb;
  item uuid;
  media_id_value uuid;
  page_one jsonb;
  page_two jsonb;
BEGIN
  INSERT INTO account_platform.accounts(id,state) VALUES(uid,'active');
  INSERT INTO account_platform.accounts(id,state) VALUES(partner,'active');
  INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
    VALUES(invitation,uid,md5(partner::text)||md5(partner::text));
  UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=partner,accepted_at=clock_timestamp() WHERE id=invitation;
  UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=invitation;
  INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES(space_id_value,invitation);
  INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES(space_id_value,uid,1),(space_id_value,partner,2);
  INSERT INTO account_platform.sessions(id,account_id,token_hash,created_at,expires_at)
    VALUES(gen_random_uuid(),uid,a,statement_timestamp(),clock_timestamp()+interval '1 hour'),
      (gen_random_uuid(),partner,b,statement_timestamp(),clock_timestamp()+interval '1 hour');
  entry:=app_internal.create_diary_entry_with_metadata(a,gen_random_uuid(),'2021-01-12','Private text','First version','Happy',ARRAY['trip']);
  target:=jsonb_build_object('entryId',entry);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,target)) THEN RAISE EXCEPTION 'Draft leaked'; END IF;
  BEGIN
    PERFORM app_internal.change_diary_access(a,cmd,entry,1,'share',space_id_value,NULL,true);
    RAISE EXCEPTION 'Shared an unpublished draft';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  PERFORM app_internal.publish_diary_entry(a,gen_random_uuid(),entry,1);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,'{"query":"Private text"}')) THEN RAISE EXCEPTION 'Private result leaked'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,2,'place',NULL,'Da Lat',true);
  PERFORM app_internal.change_diary_access(a,cmd,entry,3,'share',space_id_value,NULL,true);
  PERFORM app_internal.change_diary_access(a,cmd,entry,3,'share',space_id_value,NULL,true);
  IF (SELECT count(*) FROM app_internal.browse_diary(b,
    '{"from":"2021-01-01","to":"2021-01-31","tag":"TRIP","mood":"happy","place":"lat","author":"partner","query":"first","access":"shared"}'))<>1
    OR (SELECT result->>'version' FROM app_internal.browse_diary(b,target) result) IS DISTINCT FROM '4'
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,'{"from":"2022-01-01"}')) THEN RAISE EXCEPTION 'Diary filters failed'; END IF;
  BEGIN
    PERFORM app_internal.change_diary_access(b,gen_random_uuid(),entry,4,'archive',NULL,NULL,true);
    RAISE EXCEPTION 'Viewer archived entry';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM app_internal.update_diary_entry_with_metadata(a,gen_random_uuid(),entry,4,'2021-01-12','Updated','New text','Happy',ARRAY['trip']);
  IF EXISTS(SELECT FROM app_internal.read_diary_history(b,entry,NULL))
    OR NOT EXISTS(SELECT FROM app_internal.read_diary_history(a,entry,NULL) h WHERE h->>'body'='First version')
    THEN RAISE EXCEPTION 'History boundary failed'; END IF;
  BEGIN
    PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,4,'revoke',NULL,NULL,true);
    RAISE EXCEPTION 'Stale write accepted';
  EXCEPTION WHEN serialization_failure THEN NULL; END;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,5,'revoke',NULL,NULL,true);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,target)) THEN RAISE EXCEPTION 'Revoked entry leaked'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,6,'share',space_id_value,NULL,true);
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,7,'archive',NULL,NULL,true);
  IF EXISTS(SELECT FROM app_internal.list_diary_entries_editor_page(a,NULL,NULL,100))
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,target)) OR EXISTS(SELECT FROM app_internal.browse_diary(a,'{}'))
    THEN RAISE EXCEPTION 'Archive visible on active Timeline'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,8,'unarchive',NULL,NULL,true);
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,9,'trash',NULL,NULL,true);
  SELECT id INTO item FROM app_internal.list_trashed_items(a) WHERE source_id=entry;
  IF item IS NULL OR EXISTS(SELECT FROM app_internal.browse_diary(a,target))
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,'{"status":"trashed"}'))
    THEN RAISE EXCEPTION 'Trash visibility error'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,10,'restore',NULL,NULL,true);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,target)) OR EXISTS(SELECT FROM app_internal.list_trashed_items(a) WHERE source_id=entry)
    OR (SELECT e.status FROM photobooks.diary_entries e WHERE e.id=entry AND e.version=11) IS DISTINCT FROM 'published'
    THEN RAISE EXCEPTION 'Restore state error'; END IF;
  media_id_value:=app_internal.register_media(a,gen_random_uuid(),'Hidden photo','image/png','media',gen_random_uuid(),3,repeat('a',64));
  PERFORM app_internal.attach_diary_media(a,gen_random_uuid(),entry,11,media_id_value,NULL);
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,12,'share',space_id_value,NULL,true);
  IF (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(b,target) data) IS DISTINCT FROM 0
    OR (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(a,target) data) IS DISTINCT FROM 1
    THEN RAISE EXCEPTION 'Private attachment leaked or missing for owner'; END IF;
  INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),media_id_value,uid,partner,space_id_value,'viewer');
  IF (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(b,target) data) IS DISTINCT FROM 1
    THEN RAISE EXCEPTION 'Authorized attachment missing'; END IF;
  UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=media_id_value;
  IF (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(b,target) data) IS DISTINCT FROM 0
    THEN RAISE EXCEPTION 'Revoked attachment leaked'; END IF;
  FOR n IN 1..28 LOOP
    PERFORM app_internal.create_diary_entry_with_metadata(a,gen_random_uuid(),'2020-04-02','Batch '||n,'body',NULL,'{}');
  END LOOP;
  SELECT jsonb_agg(data) INTO page_one FROM app_internal.browse_diary(a,'{"query":"batch","sort":"created"}') data;
  SELECT jsonb_agg(data) INTO page_two FROM app_internal.browse_diary(a,jsonb_build_object(
    'query','batch','sort','created','before',page_one#>>'{24,sortKey}','beforeId',page_one#>>'{24,id}')) data;
  IF jsonb_array_length(page_one) IS DISTINCT FROM 26 OR jsonb_array_length(page_two) IS DISTINCT FROM 3
    OR page_one#>>'{25,id}' IS DISTINCT FROM page_two#>>'{0,id}'
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,'{"query":"batch"}'))
    THEN RAISE EXCEPTION 'Cursor continuity or private search failed'; END IF;
  IF has_table_privilege('ourspace_runtime','photobooks.diary_entry_history','SELECT') THEN
    RAISE EXCEPTION 'Runtime history table access'; END IF;
  -- Exercise the existing platform retention boundary using fixture timestamps.
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,13,'trash',NULL,NULL,true);
  SELECT id INTO item FROM app_internal.list_trashed_items(a) WHERE source_id=entry;
  BEGIN
    PERFORM app_internal.purge_trashed_item(a,gen_random_uuid(),item);
    RAISE EXCEPTION 'Early removal should not succeed';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  UPDATE account_platform.trashed_items SET trashed_at=clock_timestamp()-interval '32 days',
    expires_at=clock_timestamp()-interval '1 hour' WHERE id=item;
  PERFORM app_internal.purge_expired_trashed_items(a);
  IF EXISTS(SELECT FROM photobooks.diary_entries WHERE id=entry)
    OR EXISTS(SELECT FROM photobooks.diary_entry_history WHERE entry_id=entry)
    OR NOT EXISTS(SELECT FROM media_library.media_usage_links WHERE consumer_resource_id=entry
      AND media_id=media_id_value AND revoked_at IS NOT NULL AND revoked_by=uid)
    OR NOT EXISTS(SELECT FROM media_library.media WHERE id=media_id_value)
    OR NOT EXISTS(SELECT FROM app_internal.binary_objects WHERE resource_id=media_id_value AND purpose='original')
    THEN RAISE EXCEPTION 'Expired Diary release affected source media or kept old history'; END IF;
END;
$test$;
""", self.database)

    def test_m01_diary_private_owner_event_date_and_version_conflicts(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.list_diary_entries(text),app_internal.read_diary_entry(text,uuid),app_internal.update_diary_entry(text,uuid,uuid,bigint,date,text,text),app_internal.publish_diary_entry(text,uuid,uuid,bigint) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        create=f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{command}','2026-06-18'::date,'Anniversary','A private memory');"
        entry=sql(create,self.database)
        self.assertEqual(sql(create,self.database),entry)
        self.assertEqual(sql(f"SELECT event_date::text||'|'||status||'|'||version::text FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'2026-06-18|draft|1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE module='M01' AND command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M01' AND command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_diary_entries(repeat('a',64));",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_diary_entries(repeat('b',64));",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_diary_entry(repeat('b',64),'{entry}');",self.database),'0')
        update_command=str(uuid.uuid4())
        update=f"SET ROLE {role}; SELECT app_internal.update_diary_entry(repeat('a',64),'{update_command}','{entry}',1,'2026-06-19'::date,'Anniversary','Updated memory');"
        self.assertEqual(sql(update,self.database),'2')
        self.assertEqual(sql(update,self.database),'2')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry(repeat('a',64),'{uuid.uuid4()}','{entry}',1,'2026-06-20'::date,'Stale','Should not overwrite');",self.database)
        blank=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2026-06-18'::date,NULL,'');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.publish_diary_entry(repeat('a',64),'{uuid.uuid4()}','{blank}',1);",self.database)
        self.assertEqual(sql(f"SELECT status FROM photobooks.diary_entries WHERE id='{blank}';",self.database),'draft')
        publish_command=str(uuid.uuid4())
        published=sql(f"SET ROLE {role}; SELECT app_internal.publish_diary_entry(repeat('a',64),'{publish_command}','{entry}',2);",self.database)
        self.assertEqual(published,'3')
        self.assertEqual(sql(f"SELECT status='published' AND published_at IS NOT NULL FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry(repeat('b',64),'{uuid.uuid4()}','{entry}',3,'2026-06-20'::date,'Unauthorized','No');",self.database)
    def test_m01_diary_authoring_metadata_is_owner_scoped_versioned_and_retryable(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_authoring_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry_with_metadata(text,uuid,date,text,text,text,text[]),app_internal.update_diary_entry_with_metadata(text,uuid,uuid,bigint,date,text,text,text,text[]),app_internal.read_diary_entry_editor(text,uuid),app_internal.list_diary_entries_editor_page(text,date,uuid,integer) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        create=f"SET ROLE {role}; SELECT app_internal.create_diary_entry_with_metadata(repeat('a',64),'{command}','2020-02-14'::date,'Anniversary','**A memory**','Joyful',ARRAY['anniversary','trip']);"
        entry=sql(create,self.database)
        self.assertEqual(sql(create,self.database),entry)
        self.assertEqual(sql(f"SELECT mood||'|'||array_to_string(tags,',')||'|'||version::text FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'Joyful|anniversary,trip|1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT mood||'|'||array_to_string(tags,',') FROM app_internal.read_diary_entry_editor(repeat('a',64),'{entry}');",self.database),'Joyful|anniversary,trip')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_diary_entry_editor(repeat('b',64),'{entry}');",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT mood||'|'||array_to_string(tags,',') FROM app_internal.list_diary_entries_editor_page(repeat('a',64),NULL,NULL,100) WHERE id='{entry}';",self.database),'Joyful|anniversary,trip')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_diary_entries_editor_page(repeat('b',64),NULL,NULL,100) WHERE id='{entry}';",self.database),'0')
        update_command=str(uuid.uuid4())
        update=f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{update_command}','{entry}',1,'2020-02-15'::date,'Anniversary','Edited story','Peaceful',ARRAY['home','family']);"
        self.assertEqual(sql(update,self.database),'2')
        self.assertEqual(sql(update,self.database),'2')
        self.assertEqual(sql(f"SELECT event_date::text||'|'||mood||'|'||array_to_string(tags,',')||'|'||version::text FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'2020-02-15|Peaceful|home,family|2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE actor_id='{owner}' AND command_id='{update_command}' AND action='diary.entry.update';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE actor_id='{owner}' AND command_id='{update_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE actor_id='{owner}' AND command_id='{update_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',1,'2020-02-16'::date,'Stale','Overwrite','Sad',ARRAY['stale']);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',NULL,'2020-02-16'::date,'Missing version','Overwrite','Sad',ARRAY['missing']);",self.database)
        self.assertEqual(sql(f"SELECT version::text||'|'||body FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'2|Edited story')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('b',64),'{uuid.uuid4()}','{entry}',2,'2020-02-16'::date,'Denied','No','Sad',ARRAY['denied']);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',2,'2020-02-16'::date,'Invalid','No','Sad',ARRAY['trip',' Trip ']);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',2,'2020-02-16'::date,'Invalid','No',repeat('x',201),ARRAY[]::text[]);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM photobooks.diary_entries;",self.database)
    def test_m01_diary_cursor_pagination_reaches_all_entries_without_gaps(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='diary_cursor_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.list_diary_entries_page(text,date,uuid,integer) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        sql(f"SET ROLE {role}; DO $entries$ DECLARE item integer; BEGIN FOR item IN 1..205 LOOP PERFORM app_internal.create_diary_entry(repeat('a',64),gen_random_uuid(),'2026-06-18'::date,item::text,'History item'); END LOOP; END $entries$;",self.database)
        def page(before_date=None,before_id=None):
            date_sql='NULL' if before_date is None else f"'{before_date}'::date"
            id_sql='NULL' if before_id is None else f"'{before_id}'::uuid"
            result=sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(items)),'[]'::json) FROM app_internal.list_diary_entries_page(repeat('a',64),{date_sql},{id_sql},100) items;",self.database)
            return json.loads(result)
        first=page()
        self.assertEqual(len(first),101)
        first_cursor=first[99]
        second=page(first_cursor['event_date'],first_cursor['id'])
        self.assertEqual(len(second),101)
        second_cursor=second[99]
        third=page(second_cursor['event_date'],second_cursor['id'])
        self.assertEqual(len(third),5)
        visible=[*first[:100],*second[:100],*third]
        identifiers=[item['id'] for item in visible]
        self.assertEqual(len(identifiers),205)
        self.assertEqual(len(set(identifiers)),205)
        self.assertTrue(all(visible[index]['id']>visible[index+1]['id'] for index in range(len(visible)-1)))

    def test_m01_diary_media_links_publish_and_unlink(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Diary source','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        role='diary_media_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.publish_diary_entry(text,uuid,uuid,bigint),app_internal.attach_diary_media(text,uuid,uuid,bigint,uuid,uuid),app_internal.unlink_diary_media(text,uuid,uuid,bigint,uuid),app_internal.read_diary_media_usage_links(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def create(body=''):
            return sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2026-06-18'::date,NULL,'{body}');",self.database)
        def attach(token,entry,version,command,media_id=media):
            return sql(f"SET ROLE {role}; SELECT usage_id::text||'|'||version::text FROM app_internal.attach_diary_media(repeat('{token}',64),'{command}','{entry}',{version},'{media_id}',NULL);",self.database)
        def links(token,entry):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(x),'[]'::json) FROM app_internal.read_diary_media_usage_links(repeat('{token}',64),'{entry}') x;",self.database))
        draft=create()
        attach_command=str(uuid.uuid4())
        attached=attach('a',draft,1,attach_command)
        usage,version=attached.split('|')
        self.assertEqual((usage,version),tuple(attach('a',draft,1,attach_command).split('|')))
        self.assertEqual(links('a',draft)[0]['media_id'],media)
        self.assertEqual(links('b',draft),[])
        with self.assertRaises(subprocess.CalledProcessError): attach('b',draft,2,str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError): attach('a',draft,1,attach_command,uuid.uuid4())
        unlink_command=str(uuid.uuid4())
        unlink=f"SET ROLE {role}; SELECT app_internal.unlink_diary_media(repeat('a',64),'{unlink_command}','{draft}',2,'{usage}');"
        self.assertEqual(sql(unlink,self.database),'3')
        self.assertEqual(sql(unlink,self.database),'3')
        self.assertEqual(links('a',draft),[])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database),'1')
        media_only=create()
        attach('a',media_only,1,str(uuid.uuid4()))
        published=sql(f"SET ROLE {role}; SELECT app_internal.publish_diary_entry(repeat('a',64),'{uuid.uuid4()}','{media_only}',2);",self.database)
        self.assertEqual(published,'3')
        self.assertEqual(sql(f"SELECT status='published' AND length(btrim(body))=0 FROM photobooks.diary_entries WHERE id='{media_only}';",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.unlink_diary_media(repeat('a',64),'{uuid.uuid4()}','{media_only}',3,'{links('a',media_only)[0]['id']}');",self.database)
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        self.assertEqual(links('a',media_only),[])

    def test_m01_photobook_sticker_library_command_and_snapshot(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        outsider='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(outsider,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='photobook_sticker_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.add_photobook_page_sticker(text,uuid,uuid,uuid,bigint,uuid,text,boolean),app_internal.add_photobook_page_text_element(text,uuid,uuid,uuid,bigint,uuid,text,boolean),app_internal.add_photobook_canvas_shape(text,uuid,uuid,uuid,bigint,uuid,text,text,text,integer,double precision,boolean),app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean,text),app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.release_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean),app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean),app_internal.update_photobook_page_element_layout(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean),app_internal.update_photobook_page_element_transform(text,uuid,uuid,uuid,bigint,uuid,numeric,text,boolean),app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean),app_internal.publish_photobook(text,uuid,uuid,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Sticker book',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        image_id=str(uuid.uuid4())
        media_id=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{image_id}','type','image','mediaId','{media_id}','variantId',NULL))) WHERE id='{page}';",self.database)
        command=str(uuid.uuid4())
        sticker=str(uuid.uuid4())
        add=f"SET ROLE {role}; SELECT app_internal.add_photobook_page_sticker(repeat('a',64),'{command}','{book}','{page}',1,'{sticker}','❤️',true);"
        self.assertEqual(sql(add,self.database),page)
        self.assertEqual(sql(add,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_page_sticker(repeat('a',64),'{command}','{book}','{page}',1,'{sticker}','✨',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_page_sticker(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',2,'{uuid.uuid4()}','⭐',true);",self.database)
        self.assertEqual(sql(f"SELECT version::text||':'||jsonb_array_length(content->'elements')::text||':'||(content->'elements'->0->>'mediaId') FROM photobooks.pages WHERE id='{page}';",self.database),f"2:2:{media_id}")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',2,'{sticker}','{{\"x\":0.3,\"y\":0.4,\"width\":0.2,\"height\":0.2}}'::jsonb,true);",self.database),page)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',3,'{sticker}',30,'front',true);",self.database),page)
        set_layer_command=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform(repeat('a',64),'{set_layer_command}','{book}','{page}',4,'{sticker}',30,'set:0',true);",self.database),page)
        self.assertEqual(sql(f"SELECT content->'elements'->0->>'id' FROM photobooks.pages WHERE id='{page}';",self.database),sticker,f"expected sticker {sticker} first, image is {image_id}")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{set_layer_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',5,'{sticker}',30,'set:99',true);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',5,'{sticker}',false,true,true);",self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',6,'{sticker}','{{\"x\":0.31,\"y\":0.4,\"width\":0.2,\"height\":0.2}}'::jsonb,true);",self.database)
        text_element=str(uuid.uuid4())
        text_command=str(uuid.uuid4())
        text_add=f"SET ROLE {role}; SELECT app_internal.add_photobook_page_text_element(repeat('a',64),'{text_command}','{book}','{page}',6,'{text_element}','Our first trip',true);"
        self.assertEqual(sql(text_add,self.database),page)
        self.assertEqual(sql(text_add,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_page_text_element(repeat('a',64),'{text_command}','{book}','{page}',6,'{text_element}','Changed retry',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_page_text_element(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',7,'{uuid.uuid4()}','Outsider text',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_page_text_element(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',1,'{uuid.uuid4()}','Stale text',true);",self.database)
        edit_command=str(uuid.uuid4())
        edit_text=f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text(repeat('a',64),'{edit_command}','{book}','{page}',7,'{text_element}','Our first journey',true);"
        self.assertEqual(sql(edit_text,self.database),page)
        self.assertEqual(sql(edit_text,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text(repeat('a',64),'{edit_command}','{book}','{page}',7,'{text_element}','Altered retry',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',7,'{text_element}','Stale text',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',8,'{text_element}','Outsider edit',true);",self.database)
        typography_command=str(uuid.uuid4())
        typography_sql=f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_typography(repeat('a',64),'{typography_command}','{book}','{page}',8,'{text_element}','Georgia',24,'#aabbcc','center',true);"
        self.assertEqual(sql(typography_sql,self.database),page)
        self.assertEqual(sql(typography_sql,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_typography(repeat('a',64),'{typography_command}','{book}','{page}',8,'{text_element}','Georgia',24,'#112233','center',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_typography(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',8,'{text_element}','Georgia',24,'#AABBCC','center',true);",self.database)
        shape=str(uuid.uuid4())
        shape_command=str(uuid.uuid4())
        shape_add=f"SET ROLE {role}; SELECT app_internal.add_photobook_canvas_shape(repeat('a',64),'{shape_command}','{book}','{page}',9,'{shape}','rectangle','#cc3344','#112233',4,0.7,true);"
        self.assertEqual(sql(shape_add,self.database),page)
        self.assertEqual(sql(shape_add,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_canvas_shape(repeat('a',64),'{shape_command}','{book}','{page}',9,'{shape}','ellipse','#cc3344','#112233',4,0.7,true);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',10,'{shape}','{{\"x\":0.4,\"y\":0.34,\"width\":0.36,\"height\":0.24}}'::jsonb,true);",self.database),page)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',11,'{shape}',15,'backward',true);",self.database),page)
        shape_style_hash='c'*64
        self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease(repeat('a',64),'{book}','{page}','{shape}','{shape_style_hash}');",self.database),'true')
        shape_style_command=str(uuid.uuid4())
        shape_style=f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_shape_style(repeat('a',64),'{shape_style_command}','{book}','{page}',12,'{shape}','#CC3344','#112233',4,0.7,true,'{shape_style_hash}');"
        self.assertEqual(sql(shape_style,self.database),page)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease(repeat('a',64),'{book}','{page}','{shape}','{shape_style_hash}')::text;",self.database),'true')
        self.assertEqual(sql(shape_style,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_shape_style(repeat('a',64),'{shape_style_command}','{book}','{page}',12,'{shape}','#aabbcc','#112233',4,0.7,true,'{shape_style_hash}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_shape_style(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',13,'{shape}','#aabbcc','#112233',4,0.7,true,'{shape_style_hash}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_shape_style(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',11,'{shape}','#aabbcc','#112233',4,0.7,true,'{shape_style_hash}');",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{shape_style_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{shape_style_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{shape_style_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT value->>'fillColor' FROM photobooks.pages CROSS JOIN LATERAL jsonb_array_elements(content->'elements') item(value) WHERE photobooks.pages.id='{page}' AND value->>'id'='{shape}';",self.database),'#CC3344')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{shape_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{shape_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{shape_command}';",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',13,'{shape}',false,true,true);",self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_shape_style(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',14,'{shape}','#cc3344','#112233',4,0.7,true,'{shape_style_hash}');",self.database)
        self.assertEqual(sql(f"SELECT version::text||':'||jsonb_array_length(content->'elements')::text||':'||(SELECT value->>'mediaId' FROM jsonb_array_elements(content->'elements') AS value WHERE value->>'id'='{image_id}')||':'||(SELECT value->>'text' FROM jsonb_array_elements(content->'elements') AS value WHERE value->>'id'='{text_element}')||':'||(SELECT value->'typography'->>'fontFamily' FROM jsonb_array_elements(content->'elements') AS value WHERE value->>'id'='{text_element}') FROM photobooks.pages WHERE id='{page}';",self.database),f"14:4:{media_id}:Our first journey:Georgia")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{typography_command}' AND action='photobook.canvas_typography.edit';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{typography_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{typography_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{edit_command}' AND action='photobook.canvas_text.edit';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{edit_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{edit_command}';",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',14,'{text_element}',false,true,true);",self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_typography(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',15,'{text_element}','Georgia',30,'#FFFFFF','right',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',15,'{text_element}','Locked edit',true);",self.database)
        self.assertEqual(sql(f"SELECT value->>'text' FROM photobooks.pages CROSS JOIN LATERAL jsonb_array_elements(content->'elements') AS item(value) WHERE photobooks.pages.id='{page}' AND value->>'id'='{text_element}';",self.database),'Our first journey')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{text_command}' AND action='photobook.page.text_element_add';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{text_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{text_command}';",self.database),'1')
        current_book_version=sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database)
        publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',{current_book_version},true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications publication CROSS JOIN LATERAL jsonb_array_elements(publication.pages->0->'content'->'elements') element(value) WHERE publication.id='{publication}' AND value->>'id'='{sticker}' AND value->>'emoji'='❤️' AND value->>'rotation'='30';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications publication CROSS JOIN LATERAL jsonb_array_elements(publication.pages->0->'content'->'elements') element(value) WHERE publication.id='{publication}' AND value->>'id'='{text_element}' AND value->>'text'='Our first journey';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications publication CROSS JOIN LATERAL jsonb_array_elements(publication.pages->0->'content'->'elements') element(value) WHERE publication.id='{publication}' AND value->>'id'='{text_element}' AND value->'typography'->>'fontFamily'='Georgia' AND value->'typography'->>'fontSize'='24' AND value->'typography'->>'color'='#AABBCC' AND value->'typography'->>'textAlign'='center';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications publication CROSS JOIN LATERAL jsonb_array_elements(publication.pages->0->'content'->'elements') element(value) WHERE publication.id='{publication}' AND value->>'id'='{shape}' AND value->>'shape'='rectangle' AND value->>'fillColor'='#CC3344';",self.database),'1')

    def test_m01_photobook_element_layer_state_lock_and_hidden_snapshot(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='photobook_layer_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean),app_internal.update_photobook_page_element_layout(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean),app_internal.edit_photobook_page_text(text,uuid,uuid,uuid,bigint,uuid,text,text,boolean),app_internal.publish_photobook(text,uuid,uuid,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Layer states',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        element=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{element}','type','text','text','Protected text'))) WHERE id='{page}';",self.database)
        command=str(uuid.uuid4())
        lock_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{command}','{book}','{page}',1,'{element}',true,true,true);"
        self.assertEqual(sql(lock_sql,self.database),page)
        self.assertEqual(sql(lock_sql,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{command}','{book}','{page}',1,'{element}',false,true,true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT version::text||':'||(content->'elements'->0->>'locked')||':'||(content->'elements'->0->>'hidden') FROM photobooks.pages WHERE id='{page}';",self.database),"2:true:true")
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',2,'{element}','{{\"x\":0.2,\"y\":0.2,\"width\":0.4,\"height\":0.3}}'::jsonb,true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_page_text(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',2,'{element}','Title','Changed while locked',true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),'2')
        unlock=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{unlock}','{book}','{page}',2,'{element}',true,false,true);",self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',2,'{element}',false,false,true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),'3')
        current_book_version=sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database)
        publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',{current_book_version},true);",self.database)
        self.assertTrue(publication)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',3,'{element}',false,false,true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),'3')
        self.assertEqual(sql(f"SELECT jsonb_array_length(pages->0->'content'->'elements') FROM photobooks.photobook_publications WHERE id='{publication}';",self.database),'0')
        self.assertEqual(sql(f"SELECT content->'elements'->0->>'text' FROM photobooks.pages WHERE id='{page}';",self.database),'Protected text')
    def test_m01_photobook_page_background_command_is_versioned_and_private(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        outsider='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(outsider,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='photobook_background_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.set_photobook_page_background_choice(text,uuid,uuid,uuid,bigint,jsonb,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Background book',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        media=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{media}','type','sticker','emoji','❤️'))) WHERE id='{page}';",self.database)
        command=str(uuid.uuid4())
        set_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('a',64),'{command}','{book}','{page}',1,'{{\"type\":\"background\",\"color\":\"#fefaf2\"}}'::jsonb,true);"
        self.assertEqual(sql(set_sql,self.database),page)
        self.assertEqual(sql(set_sql,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('a',64),'{command}','{book}','{page}',1,'{{\"type\":\"background\",\"color\":\"#fff000\"}}'::jsonb,true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',2,'{{\"type\":\"background\",\"color\":\"#fff000\"}}'::jsonb,true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',1,'{{\"type\":\"background\",\"color\":\"#fff000\"}}'::jsonb,true);",self.database)
        self.assertEqual(sql(f"SELECT version::text||':'||(content->'background'->>'color')||':'||(content->'elements'->0->>'emoji') FROM photobooks.pages WHERE id='{page}';",self.database),'2:#FEFAF2:❤️')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}' AND action='photobook.page.background';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        reset=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('a',64),'{reset}','{book}','{page}',2,NULL,true);",self.database),page)
        self.assertEqual(sql(f"SELECT version::text||':'||(content ? 'background')||':'||(content->'elements'->0->>'emoji') FROM photobooks.pages WHERE id='{page}';",self.database),'3:false:❤️')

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

    def test_m01_photobook_create_persists_supported_theme_idempotently(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        partner='10000000-0000-4000-8000-000000000002'
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
            INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
            UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
            UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
            INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
            INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
            COMMIT;""",self.database)
        role='photobook_theme_'+uuid.uuid4().hex
        signature='text,uuid,text,text,text,text,text,text,jsonb'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook_with_presentation({signature}) TO {role};",self.database)
        command=str(uuid.uuid4())
        elements=json.dumps([
            {"type":"shape","role":"canvas","shape":"rectangle","fillColor":"#F3EEE8","borderColor":"#C8BFB2","borderWidth":1,"opacity":1,"layout":{"x":0.08,"y":0.1,"width":0.48,"height":0.78}},
            {"type":"text","role":"canvas","text":"Một câu chuyện ngắn","layout":{"x":0.58,"y":0.18,"width":0.34,"height":0.12},"typography":{"fontFamily":"Georgia","fontSize":22,"color":"#292520","textAlign":"left"}},
        ],ensure_ascii=False,separators=(',',':'))
        create=f"SET ROLE {role}; SELECT app_internal.register_photobook_with_presentation(repeat('a',64),'{command}','Theme book','Description','landscape','warm','minimal-magazine','private','{elements}'::jsonb);"
        book=sql(create,self.database)
        self.assertEqual(sql(create,self.database),book)
        self.assertEqual(sql(f"SELECT theme||':'||orientation FROM photobooks.photobooks WHERE id='{book}';",self.database),'warm:landscape')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE book_id='{book}';",self.database),'1')
        self.assertEqual(sql(f"SELECT content->>'templateId'||':'||jsonb_array_length(content->'elements')::text||':'||(content->'elements'->0 ? 'id')::text FROM photobooks.pages WHERE book_id='{book}';",self.database),'minimal-magazine:2:true')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{book}' AND revoked_at IS NULL;",self.database),'0')
        shared_command=str(uuid.uuid4())
        shared=f"SET ROLE {role}; SELECT app_internal.register_photobook_with_presentation(repeat('a',64),'{shared_command}','Shared book',NULL,'portrait','classic','blank-canvas','editor','[]'::jsonb);"
        shared_book=sql(shared,self.database)
        self.assertEqual(sql(f"SELECT g.role||':'||g.grantee_id::text FROM account_platform.resource_grants g WHERE g.resource_id='{shared_book}' AND g.revoked_at IS NULL;",self.database),f'editor:{partner}')
        self.assertEqual(sql(shared,self.database),shared_book)
        self.check_photobook_cover_and_overview(owner, partner, space)
        self.check_creation_permission_history(owner, partner, space, shared_book, shared)
        outsider='10000000-0000-4000-8000-000000000003'
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active');",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{outsider}',repeat('b',64),now()+interval '1 hour');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.register_photobook_with_presentation(repeat('b',64),'{uuid.uuid4()}','Denied share',NULL,'portrait','classic','blank-canvas','viewer','[]'::jsonb);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.register_photobook_with_presentation(repeat('a',64),'{command}','Theme book','Description','landscape','minimal','minimal-magazine','private','{elements}'::jsonb);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.register_photobook_with_presentation(repeat('a',64),'{uuid.uuid4()}','Invalid theme',NULL,'portrait','not-supported','blank-canvas','private','[]'::jsonb);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.register_photobook_with_presentation(repeat('a',64),'{uuid.uuid4()}','Invalid template',NULL,'portrait','classic','unknown-template','private','[]'::jsonb);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.register_photobook_with_presentation(repeat('a',64),'{uuid.uuid4()}','Wrong orientation',NULL,'landscape','classic','one-hero-photo','private','{elements}'::jsonb);",self.database)

    def test_m01_photobook_image_pattern_backgrounds_and_sticker_replacement_are_authorized(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        outsider='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(outsider,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
            INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
            UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{outsider}',accepted_at=clock_timestamp() WHERE id='{invitation}';
            UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
            INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
            INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{outsider}',2);
            COMMIT;""",self.database)
        role='photobook_bg_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),app_internal.set_photobook_page_background_choice(text,uuid,uuid,uuid,bigint,jsonb,boolean),app_internal.replace_photobook_page_sticker(text,uuid,uuid,uuid,bigint,uuid,text,boolean),app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),app_internal.restore_photobook_publication(text,uuid,uuid,uuid,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Background choices',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{book}','{owner}','{outsider}','{space}','editor');",self.database)
        sticker=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{sticker}','type','sticker','emoji','❤️','layout',jsonb_build_object('x',0.2,'y',0.3,'width',0.2,'height',0.2)))) WHERE id='{page}';",self.database)
        pattern_command=str(uuid.uuid4())
        pattern=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('a',64),'{pattern_command}','{book}','{page}',1,'{{\"type\":\"pattern\",\"pattern\":\"dots\",\"color\":\"#112233\",\"backgroundColor\":\"#FEFAF2\"}}'::jsonb,true);"
        self.assertEqual(sql(pattern,self.database),page)
        self.assertEqual(sql(pattern,self.database),page)
        self.assertEqual(sql(f"SELECT content->'background'->>'pattern' FROM photobooks.pages WHERE id='{page}';",self.database),'dots')
        media=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Authorized background','image/png','media','{uuid.uuid4()}',3,repeat('c',64));",self.database)
        image_command=str(uuid.uuid4())
        image=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('a',64),'{image_command}','{book}','{page}',2,'{{\"type\":\"image\",\"mediaId\":\"{media}\"}}'::jsonb,true);"
        self.assertEqual(sql(image,self.database),page)
        self.assertEqual(sql(f"SELECT content->'background'->>'mediaId' FROM photobooks.pages WHERE id='{page}';",self.database),media)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND consumer_resource_id='{page}' AND placement_id='{page}' AND usage_type='photobook_page' AND revoked_at IS NULL;",self.database),'1')
        # A reader without source-media access cannot receive the background,
        # and the same committed command remains replayable after revocation.
        self.assertEqual(sql(f"SET ROLE ourspace_runtime; SELECT pages->0->'content'->'background' FROM app_internal.read_photobook_source(repeat('b',64),'{book}','draft');",self.database),'null')
        self.assertEqual(sql(image,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_background_choice(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',3,'{{\"type\":\"image\",\"mediaId\":\"{media}\"}}'::jsonb,true);",self.database)
        replacement=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.replace_photobook_page_sticker(repeat('a',64),'{replacement}','{book}','{page}',3,'{sticker}','🌸',true);",self.database),page)
        self.assertEqual(sql(f"SELECT version::text||':'||(content->'elements'->0->>'emoji')||':'||(content->'elements'->0->'layout'->>'x') FROM photobooks.pages WHERE id='{page}';",self.database),'4:🌸:0.2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{replacement}' AND action='photobook.page.sticker_replace';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.replace_photobook_page_sticker(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',4,'{uuid.uuid4()}','⭐',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            book_version=sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database)
            sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',{book_version},true);",self.database)
        media_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{media_grant}','{media}','{owner}','{outsider}','{space}','viewer');",self.database)
        book_version=sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database)
        publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',{book_version},true);",self.database)
        self.assertEqual(sql(f"SET ROLE ourspace_runtime; SELECT pages->0->'content'->'background'->>'mediaId' FROM app_internal.read_photobook_source(repeat('b',64),'{book}','published');",self.database),media)
        self.assertEqual(sql(f"SET ROLE ourspace_runtime; SELECT pages->0->'content'->'background'->>'mediaId' FROM app_internal.read_owned_photobook_publication(repeat('a',64),'{book}','{publication}');",self.database),media)
        book_version=sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database)
        sql(f"SET ROLE {role}; SELECT app_internal.restore_photobook_publication(repeat('a',64),'{uuid.uuid4()}','{book}','{publication}',{book_version},true);",self.database)
        self.assertEqual(sql(f"SELECT content->'background'->>'mediaId' FROM photobooks.pages WHERE id='{page}';",self.database),media)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND consumer_resource_id='{page}' AND placement_id='{page}' AND usage_type='photobook_page' AND revoked_at IS NULL;",self.database),'1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{media_grant}';",self.database)
        self.assertEqual(sql(f"SET ROLE ourspace_runtime; SELECT pages->0->'content'->'background' FROM app_internal.read_photobook_source(repeat('b',64),'{book}','published');",self.database),'null')
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('a',64),'{media}');",self.database),'f')
        self.assertEqual(sql(f"SET ROLE ourspace_runtime; SELECT pages->0->'content'->'background' FROM app_internal.read_owned_photobook_publication(repeat('a',64),'{book}','{publication}');",self.database),'null')
        self.assertEqual(sql(image,self.database),page)

    def test_m01_photobook_orientation_change_is_versioned_recoverable_and_non_destructive(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        editor='10000000-0000-4000-8000-000000000002'
        outsider=str(uuid.uuid4())
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active');",self.database)
        for actor,token in [(owner,'a'),(editor,'b'),(outsider,'c')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        sql(f"""BEGIN;
            INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
            UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{editor}',accepted_at=clock_timestamp() WHERE id='{invitation}';
            UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
            INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
            INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{editor}',2);
            COMMIT;""",self.database)
        role='photobook_orientation_'+uuid.uuid4().hex
        functions=(
            "app_internal.register_photobook(text,uuid,text,text,text),"
            "app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),"
            "app_internal.set_photobook_orientation(text,uuid,uuid,bigint,text,boolean),"
            "app_internal.restore_photobook_orientation(text,uuid,uuid,bigint,uuid,boolean),"
            "app_internal.list_photobook_orientation_recoveries(text,uuid)"
        )
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Orientation book',NULL,'portrait');",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{book}','{owner}','{editor}','{space}','editor');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        text_id,image_id=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(
            jsonb_build_object('id','{text_id}','type','text','text','Keep this text','x',17,'y',29,'width',280,'height',60),
            jsonb_build_object('id','{image_id}','type','image','mediaId','media-fixture','variantId','variant-fixture','x',41,'y',53,'width',120,'height',90)
        )) WHERE id='{page}';""",self.database)
        page_before=sql(f"SELECT row_to_json(p)::text FROM photobooks.pages p WHERE id='{page}';",self.database)
        publish_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',{publish_version},true);",self.database)
        published_before=sql(f"SELECT row_to_json(p)::text FROM photobooks.photobook_publications p WHERE id='{publication}';",self.database)
        version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        change_command=str(uuid.uuid4())
        change=f"SET ROLE {role}; SELECT * FROM app_internal.set_photobook_orientation(repeat('b',64),'{change_command}','{book}',{version},'landscape',true);"
        change_result=sql(change,self.database)
        self.assertEqual(sql(change,self.database),change_result)
        orientation,recovery_id=change_result.split('|')[0],change_result.split('|')[2]
        self.assertEqual(orientation,'landscape')
        current_version=int(change_result.split('|')[1])
        self.assertEqual(sql(f"SELECT orientation||':'||status FROM photobooks.photobooks WHERE id='{book}';",self.database),'landscape:draft')
        self.assertEqual(sql(f"SELECT row_to_json(p)::text FROM photobooks.pages p WHERE id='{page}';",self.database),page_before)
        self.assertEqual(sql(f"SELECT row_to_json(p)::text FROM photobooks.photobook_publications p WHERE id='{publication}';",self.database),published_before)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_photobook_orientation_recoveries(repeat('b',64),'{book}');",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.set_photobook_orientation(repeat('a',64),'{uuid.uuid4()}','{book}',{version},'portrait',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.set_photobook_orientation(repeat('a',64),'{uuid.uuid4()}','{book}',{current_version},'portrait',false);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_photobook_orientation_recoveries(repeat('c',64),'{book}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.set_photobook_orientation(repeat('c',64),'{uuid.uuid4()}','{book}',{current_version},'portrait',true);",self.database)
        restore_command=str(uuid.uuid4())
        restore=f"SET ROLE {role}; SELECT * FROM app_internal.restore_photobook_orientation(repeat('a',64),'{restore_command}','{book}',{current_version},'{recovery_id}',true);"
        restored=sql(restore,self.database)
        self.assertEqual(sql(restore,self.database),restored)
        self.assertEqual(restored.split('|')[0],'portrait')
        current_version=int(restored.split('|')[1])
        self.assertEqual(sql(f"SELECT orientation||':'||status FROM photobooks.photobooks WHERE id='{book}';",self.database),'portrait:draft')
        self.assertEqual(sql(f"SELECT row_to_json(p)::text FROM photobooks.pages p WHERE id='{page}';",self.database),page_before)
        self.assertEqual(sql(f"SELECT row_to_json(p)::text FROM photobooks.photobook_publications p WHERE id='{publication}';",self.database),published_before)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.orientation_recoveries WHERE id='{recovery_id}' AND restored_at IS NOT NULL;",self.database),'1')

        second_change_command=str(uuid.uuid4())
        second_change=f"SET ROLE {role}; SELECT * FROM app_internal.set_photobook_orientation(repeat('b',64),'{second_change_command}','{book}',{current_version},'landscape',true);"
        second_change_result=sql(second_change,self.database)
        second_recovery_id=second_change_result.split('|')[2]
        second_version=int(second_change_result.split('|')[1])
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';",self.database)
        self.assertEqual(sql(f"SELECT state||':'||(SELECT space_state FROM account_platform.couple_memberships WHERE space_id='{space}' AND account_id='{editor}') FROM account_platform.couple_spaces WHERE id='{space}';",self.database),'disconnecting:disconnecting')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.set_photobook_orientation(repeat('b',64),'{uuid.uuid4()}','{book}',{second_version},'portrait',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_photobook_orientation_recoveries(repeat('b',64),'{book}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.restore_photobook_orientation(repeat('b',64),'{uuid.uuid4()}','{book}',{second_version},'{second_recovery_id}',true);",self.database)
        self.assertEqual(sql(f"SELECT orientation FROM photobooks.photobooks WHERE id='{book}';",self.database),'landscape')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.orientation_recoveries WHERE id='{second_recovery_id}' AND restored_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id IN ('{change_command}','{restore_command}','{second_change_command}');",self.database),'3')
    def test_m01_canvas_layer_delete_and_restore_preserves_protected_elements(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        outsider='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),('{uuid.uuid4()}','{outsider}',repeat('b',64),now()+interval '1 hour');",self.database)
        role='photobook_layer_delete_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean),app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Canvas deletion',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        body_id=str(uuid.uuid4()); image_id=str(uuid.uuid4()); text_id=str(uuid.uuid4()); sticker_id=str(uuid.uuid4()); shape_id=str(uuid.uuid4()); locked_id=str(uuid.uuid4())
        content=json.dumps({'elements':[
            {'id':body_id,'type':'text','role':'body','text':'Protected story'},
            {'id':image_id,'type':'image','mediaId':str(uuid.uuid4()),'layout':{'x':0.1,'y':0.1,'width':0.4,'height':0.4}},
            {'id':text_id,'type':'text','role':'canvas','text':'Canvas title','layout':{'x':0.1,'y':0.1,'width':0.4,'height':0.2}},
            {'id':sticker_id,'type':'sticker','emoji':'❤️','layout':{'x':0.2,'y':0.2,'width':0.1,'height':0.1}},
            {'id':shape_id,'type':'shape','role':'canvas','shape':'ellipse','fillColor':'#ffffff','borderColor':'#000000','borderWidth':1,'opacity':1,'layout':{'x':0.3,'y':0.3,'width':0.2,'height':0.2}},
            {'id':locked_id,'type':'shape','role':'canvas','shape':'rectangle','fillColor':'#ffffff','borderColor':'#000000','borderWidth':1,'opacity':1,'locked':True,'layout':{'x':0.3,'y':0.3,'width':0.2,'height':0.2}},
        ]},separators=(',',':'))
        sql(f"UPDATE photobooks.pages SET content='{content}'::jsonb,version=1 WHERE id='{page}';",self.database)
        command=str(uuid.uuid4())
        delete=f"SET ROLE {role}; SELECT app_internal.delete_photobook_canvas_element(repeat('a',64),'{command}','{book}','{page}',1,'{text_id}',true);"
        self.assertEqual(sql(delete,self.database),page)
        self.assertEqual(sql(delete,self.database),page)
        self.assertEqual(sql(f"SELECT jsonb_array_length(content->'elements') FROM photobooks.pages WHERE id='{page}';",self.database),'5')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') e WHERE p.id='{page}' AND e->>'id' IN ('{body_id}','{image_id}');",self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_canvas_element(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',2,'{body_id}',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_canvas_element(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',2,'{locked_id}',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_canvas_element(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',2,'{sticker_id}',true);",self.database)
        restore=str(uuid.uuid4())
        restore_sql=f"SET ROLE {role}; SELECT app_internal.restore_photobook_canvas_element(repeat('a',64),'{restore}','{book}','{page}',2,'{command}',true);"
        self.assertEqual(sql(restore_sql,self.database),page)
        self.assertEqual(sql(restore_sql,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.restore_photobook_canvas_element(repeat('a',64),'{restore}','{book}','{page}',3,'{command}',true);",self.database)
        self.assertEqual(sql(f"SELECT version::text||':'||(content->'elements'->2->>'id')||':'||(content->'elements'->2->>'text') FROM photobooks.pages WHERE id='{page}';",self.database),f'3:{text_id}:Canvas title')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.restore_photobook_canvas_element(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',3,'{command}',true);",self.database)
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','app_internal.photobook_canvas_element_recovery','SELECT');",self.database),'f')

    def test_m01_template_slot_changes_are_atomic_and_recheck_access(self):
        migrate(database=self.database)
        sql(r"""
DO $test$
DECLARE
  partner uuid:=gen_random_uuid();
  invitation uuid:=gen_random_uuid();
  space_id_value uuid:=gen_random_uuid();
  copy_book uuid;
  copy_page uuid;
  copied_slot uuid;
  variant_two uuid:=gen_random_uuid();
  copied photobooks.pages%ROWTYPE;
  copies integer:=0;
  uid uuid := gen_random_uuid();
  session_hash text:=md5(uid::text)||md5(uid::text);
  book uuid;
  page uuid;
  slot uuid;
  photo uuid;
  variant uuid:=gen_random_uuid();
  v_binary uuid;
  version_no bigint;
  original jsonb;
  first_cmd uuid:=gen_random_uuid();
  second_cmd uuid:=gen_random_uuid();
  first_result jsonb;
  lease text:=repeat('f',64);
BEGIN
  INSERT INTO account_platform.accounts(id,state) VALUES(uid,'active');
  INSERT INTO account_platform.sessions(id,account_id,token_hash,created_at,expires_at) VALUES(gen_random_uuid(),uid,session_hash,statement_timestamp(),clock_timestamp()+interval '1 hour');
  book:=app_internal.register_photobook_with_presentation(session_hash,gen_random_uuid(),'Slots',NULL,'portrait','classic','one-hero-photo','private',
    '[{"type":"shape","role":"canvas","shape":"rectangle","fillColor":"#E9E3D9","borderColor":"#C8BFB2","borderWidth":1,"opacity":1,"layout":{"x":0.08,"y":0.08,"width":0.84,"height":0.66}},{"type":"text","role":"canvas","text":"Caption","layout":{"x":0.1,"y":0.79,"width":0.8,"height":0.08}}]'::jsonb,NULL::uuid);
  SELECT id,content,version INTO page,original,version_no FROM photobooks.pages WHERE book_id=book;
  slot:=(original->'templateSlotIds'->>0)::uuid;
  IF slot IS NULL THEN RAISE EXCEPTION 'No slot'; END IF;
  IF (SELECT pages#>'{0,content,templateSlotIds}' FROM app_internal.read_photobook_source(session_hash,book,'draft'))
    IS DISTINCT FROM original->'templateSlotIds' THEN RAISE EXCEPTION 'Missing Draft slots'; END IF;
  photo:=app_internal.register_media(session_hash,gen_random_uuid(),'Photo','image/png','media',gen_random_uuid(),3,repeat('a',64));
  SELECT id INTO v_binary FROM app_internal.binary_objects WHERE resource_id=photo AND purpose='original';
  INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
    VALUES(variant,photo,v_binary,uid,gen_random_uuid(),1,'{}','image/png','ready',68,repeat('a',64),clock_timestamp());
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no,slot,photo,variant,NULL,true,lease);
    RAISE EXCEPTION 'Unexpected success: missing lease';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM app_internal.acquire_photobook_element_edit_lease(session_hash,book,page,slot,lease);
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no,slot,photo,gen_random_uuid(),NULL,true,lease);
    RAISE EXCEPTION 'Unexpected success: unrelated variant';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no,slot,photo,variant,NULL,false,lease);
    RAISE EXCEPTION 'Unexpected success: missing confirmation';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  UPDATE photobooks.pages SET content=jsonb_set(content,'{elements,0,locked}','true') WHERE id=page;
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no,slot,photo,variant,NULL,true,lease);
    RAISE EXCEPTION 'Unexpected success: locked layer';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  UPDATE photobooks.pages SET content=original-'templateSlotIds' WHERE id=page;
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no,slot,photo,variant,NULL,true,lease);
    RAISE EXCEPTION 'Unexpected success: unmarked layer';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  UPDATE photobooks.pages SET content=original WHERE id=page;
  PERFORM app_internal.replace_photobook_slot_photo(session_hash,first_cmd,book,page,version_no,slot,photo,variant,NULL,true,lease);
  PERFORM app_internal.replace_photobook_slot_photo(session_hash,first_cmd,book,page,version_no,slot,photo,variant,NULL,true,lease);
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no,slot,photo,variant,NULL,true,lease);
    RAISE EXCEPTION 'Unexpected success: stale Page';
  EXCEPTION WHEN serialization_failure THEN NULL;
  END;
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,first_cmd,book,page,version_no,slot,photo,gen_random_uuid(),NULL,true,lease);
    RAISE EXCEPTION 'Unexpected success: retargeted command';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  SELECT content INTO first_result FROM photobooks.pages WHERE id=page AND version=version_no+1;
  IF first_result->'elements'->0->>'mediaId' IS DISTINCT FROM photo::text OR first_result->'elements'->1 IS DISTINCT FROM original->'elements'->1 THEN
    RAISE EXCEPTION 'Photo assignment mismatch';
  END IF;
  PERFORM app_internal.replace_photobook_slot_photo(session_hash,second_cmd,book,page,version_no+1,slot,NULL,NULL,first_cmd,true,lease);
  IF (SELECT content FROM photobooks.pages WHERE id=page) IS DISTINCT FROM original THEN RAISE EXCEPTION 'Undo mismatch'; END IF;
  INSERT INTO account_platform.accounts(id,state) VALUES(partner,'active');
  INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
    VALUES(invitation,uid,md5(partner::text)||md5(partner::text));
  UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=partner,accepted_at=clock_timestamp() WHERE id=invitation;
  UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=invitation;
  INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES(space_id_value,invitation);
  INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES(space_id_value,uid,1),(space_id_value,partner,2);
  INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),book,uid,partner,space_id_value,'viewer');
  BEGIN
    PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no+2,slot,NULL,NULL,second_cmd,true,lease);
    RAISE EXCEPTION 'Unexpected success: unshared media on redo';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF (SELECT content FROM photobooks.pages WHERE id=page) IS DISTINCT FROM original
    OR EXISTS(SELECT 1 FROM media_library.media_usage_links WHERE placement_id=slot AND revoked_at IS NULL)
    OR EXISTS(SELECT 1 FROM account_platform.resource_grants WHERE resource_id=photo)
    THEN RAISE EXCEPTION 'Denied command changed state'; END IF;
  INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),photo,uid,partner,space_id_value,'viewer');
  PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,page,version_no+2,slot,NULL,NULL,second_cmd,true,lease);
  IF (SELECT content FROM photobooks.pages WHERE id=page) IS DISTINCT FROM first_result THEN RAISE EXCEPTION 'Redo mismatch'; END IF;
  IF (SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id=page AND placement_id=slot AND revoked_at IS NULL)<>1 THEN RAISE EXCEPTION 'Usage mismatch'; END IF;
  -- Advanced reordering must not promote the first element to a photo slot.
  UPDATE photobooks.pages SET content=jsonb_set(content,'{elements}',
    jsonb_build_array(content#>'{elements,1}',content#>'{elements,0}')) WHERE id=page;
  copy_book:=app_internal.duplicate_photobook(session_hash,gen_random_uuid(),book,
    (SELECT version FROM photobooks.photobooks WHERE id=book));
  copy_page:=app_internal.create_photobook_page(session_hash,gen_random_uuid(),book,
    (SELECT version FROM photobooks.photobooks WHERE id=book),page,version_no+3);
  FOR copied IN SELECT * FROM photobooks.pages WHERE id=copy_page OR book_id=copy_book
  LOOP
    copied_slot:=(copied.content#>>'{templateSlotIds,0}')::uuid;
    IF copied_slot IS NULL OR copied_slot=slot
      OR copied.content#>'{templateSlotIds,0}' IS DISTINCT FROM copied.content#>'{elements,1,id}'
      OR copied.content#>'{templateSlotIds,1}' IS DISTINCT FROM copied.content#>'{elements,0,id}'
      OR (SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id=copied.id
          AND placement_id=copied_slot AND media_id=photo AND variant_id=variant AND revoked_at IS NULL)<>1
      THEN RAISE EXCEPTION 'Wrong duplicate slot binding'; END IF;
    copies:=copies+1;
  END LOOP;
  IF copies<>2 THEN RAISE EXCEPTION 'Incomplete copies'; END IF;
  SELECT (content#>>'{templateSlotIds,0}')::uuid INTO copied_slot FROM photobooks.pages WHERE id=copy_page;
  INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
    VALUES(variant_two,photo,v_binary,uid,gen_random_uuid(),1,'{}','image/png','ready',68,repeat('b',64),clock_timestamp());
  PERFORM app_internal.acquire_photobook_element_edit_lease(session_hash,book,copy_page,copied_slot,lease);
  PERFORM app_internal.replace_photobook_slot_photo(session_hash,gen_random_uuid(),book,copy_page,
    (SELECT version FROM photobooks.pages WHERE id=copy_page),copied_slot,photo,variant_two,NULL,true,lease);
  IF (SELECT content#>>'{elements,1,variantId}' FROM photobooks.pages WHERE id=page) IS DISTINCT FROM variant::text
    OR (SELECT content#>>'{elements,1,variantId}' FROM photobooks.pages WHERE id=copy_page) IS DISTINCT FROM variant_two::text
    OR (SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id=page AND placement_id=slot AND revoked_at IS NULL)<>1
    THEN RAISE EXCEPTION 'Copy replacement affected original'; END IF;
  UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=photo;
  IF (SELECT pages#>'{0,content,templateSlotIds}' FROM app_internal.read_photobook_source(session_hash,book,'draft'))
    IS DISTINCT FROM jsonb_build_array(NULL,original#>'{templateSlotIds,1}') THEN
    RAISE EXCEPTION 'Unreadable photo slot leaked or changed adjacent slot numbering';
  END IF;
END;
$test$;
""", self.database)

    def test_m01_photobook_templates_create_real_pages_atomically(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        editor='10000000-0000-4000-8000-000000000002'
        space,invitation=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{editor}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{editor}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(editor,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='photobook_template_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.create_photobook_page_from_template(text,uuid,uuid,bigint,text,jsonb),app_internal.apply_photobook_template_to_page(text,uuid,uuid,uuid,bigint,bigint,text,jsonb,boolean),app_internal.restore_photobook_page_template(text,uuid,uuid,uuid,uuid,bigint,bigint,boolean),app_internal.publish_photobook(text,uuid,uuid,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Template book',NULL,'portrait');",self.database)
        opening_page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        before_opening=sql(f"SELECT content::text FROM photobooks.pages WHERE id='{opening_page}';",self.database)
        book_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{book_grant}','{book}','{owner}','{editor}','{space}','editor');",self.database)
        elements=[
            {'type':'shape','role':'canvas','shape':'rectangle','fillColor':'#E9E3D9','borderColor':'#C8BFB2','borderWidth':1,'opacity':1,'layout':{'x':0.08,'y':0.08,'width':0.84,'height':0.66}},
            {'type':'text','role':'canvas','text':'A moment to remember','layout':{'x':0.1,'y':0.79,'width':0.8,'height':0.08},'typography':{'fontFamily':'Georgia','fontSize':25,'color':'#292520','textAlign':'center'}},
        ]
        elements_json=json.dumps(elements,separators=(',',':'))
        def create(token,command,version,template_id='one-hero-photo',payload=elements_json):
            return sql(f"SET ROLE {role}; SELECT app_internal.create_photobook_page_from_template(repeat('{token}',64),'{command}','{book}',{version},'{template_id}','{payload}'::jsonb);",self.database)
        version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        owner_command=str(uuid.uuid4())
        try:
            owner_page=create('a',owner_command,version)
        except subprocess.CalledProcessError as error:
            self.fail(error.stderr or str(error))
        self.assertEqual(create('a',owner_command,version),owner_page)
        with self.assertRaises(subprocess.CalledProcessError):
            create('a',owner_command,version,'letter-to-you')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE book_id='{book}';",self.database),'2')
        self.assertEqual(sql(f"SELECT content->>'templateId' FROM photobooks.pages WHERE id='{owner_page}';",self.database),'one-hero-photo')
        saved_elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{owner_page}';",self.database))
        self.assertEqual(len(saved_elements),2)
        self.assertTrue(all(uuid.UUID(element['id']) for element in saved_elements))
        self.assertFalse(any('mediaId' in element or 'variantId' in element for element in saved_elements))
        self.assertEqual(sql(f"SELECT content::text FROM photobooks.pages WHERE id='{opening_page}';",self.database),before_opening)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{owner_command}' AND action='photobook.page.template_add';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{owner_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{owner_command}';",self.database),'1')
        original_opening_content=sql(f"SELECT content::text FROM photobooks.pages WHERE id='{opening_page}';",self.database)
        replace_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        replace_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{opening_page}';",self.database))
        replace_command=str(uuid.uuid4())
        replace_call=f"SET ROLE {role}; SELECT recovery_id::text||':'||page_version::text FROM app_internal.apply_photobook_template_to_page(repeat('a',64),'{replace_command}','{book}','{opening_page}',{replace_book_version},{replace_page_version},'one-hero-photo','{elements_json}'::jsonb,true);"
        try:
            recovery_id,applied_page_version=sql(replace_call,self.database).split(':')
        except subprocess.CalledProcessError as error:
            self.fail(error.stderr or str(error))
        self.assertEqual(int(applied_page_version),replace_page_version+1)
        self.assertEqual(sql(f"SELECT content->>'templateId' FROM photobooks.pages WHERE id='{opening_page}';",self.database),'one-hero-photo')
        self.assertEqual(sql(replace_call,self.database),f'{recovery_id}:{applied_page_version}')
        restore_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        restore_command=str(uuid.uuid4())
        restore_call=f"SET ROLE {role}; SELECT recovery_id::text||':'||page_version::text FROM app_internal.restore_photobook_page_template(repeat('a',64),'{restore_command}','{book}','{opening_page}','{recovery_id}',{restore_book_version},{applied_page_version},true);"
        restored_recovery_id,restored_page_version=sql(restore_call,self.database).split(':')
        self.assertEqual(restored_recovery_id,recovery_id)
        self.assertEqual(int(restored_page_version),int(applied_page_version)+1)
        self.assertEqual(sql(f"SELECT content::text FROM photobooks.pages WHERE id='{opening_page}';",self.database),original_opening_content)
        self.assertEqual(sql(restore_call,self.database),f'{recovery_id}:{restored_page_version}')
        invalid_elements=json.dumps([{'type':'image','role':'canvas','mediaId':str(uuid.uuid4()),'layout':{'x':0,'y':0,'width':1,'height':1}}],separators=(',',':'))
        with self.assertRaises(subprocess.CalledProcessError):
            create('a',str(uuid.uuid4()),int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database)),'one-hero-photo',invalid_elements)
        with self.assertRaises(subprocess.CalledProcessError):
            create('a',str(uuid.uuid4()),version)

        editor_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        editor_command=str(uuid.uuid4())
        editor_page=create('b',editor_command,editor_version,'four-photo-grid',elements_json)
        self.assertNotEqual(editor_page,owner_page)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{book_grant}';",self.database)
        viewer_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{viewer_grant}','{book}','{owner}','{editor}','{space}','viewer');",self.database)
        viewer_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            create('b',str(uuid.uuid4()),viewer_version)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{viewer_grant}';",self.database)
        revocation_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            create('b',str(uuid.uuid4()),revocation_version)

        publish_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',{publish_version},true);",self.database)
        published_page_count=sql(f"SELECT jsonb_array_length(pages) FROM photobooks.photobook_publications WHERE id='{publication}';",self.database)
        revision_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        revision_page=create('a',str(uuid.uuid4()),revision_version,'letter-to-you',elements_json)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'draft')
        self.assertEqual(sql(f"SELECT jsonb_array_length(pages) FROM photobooks.photobook_publications WHERE id='{publication}';",self.database),published_page_count)
        self.assertEqual(sql(f"SELECT count(*) FROM jsonb_array_elements((SELECT pages FROM photobooks.photobook_publications WHERE id='{publication}')) page(value) WHERE page.value->>'id'='{revision_page}';",self.database),'0')
    def test_m01_collaboration_generation_fence(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        query("""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES(gen_random_uuid(),'10000000-0000-4000-8000-000000000001',
                repeat('a',64),now()+interval '1 hour');
            GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;""")
        book = query("""SELECT app_internal.register_photobook(
            repeat('a',64),gen_random_uuid(),'Generation fence',NULL,'portrait')""")
        page = query(f"SELECT id FROM photobooks.pages WHERE book_id='{book}'")
        query(f"""SELECT app_internal.read_photobook_collaboration_document(
            repeat('a',64),'{book}','{page}')""")
        query(f"""SELECT app_internal.issue_photobook_collaboration_ticket(
            repeat('a',64),'{book}','{page}',repeat('b',64))""")

        def ticket():
            return query(f"""SET ROLE ourspace_runtime;
                SELECT generation FROM app_internal.resolve_photobook_ticket_generation(
                    repeat('b',64),'{book}','{page}')""")

        def apply(generation, digest='c', text='Accepted'):
            return query(f"""SET ROLE ourspace_runtime;
                SELECT inserted FROM app_internal.apply_photobook_collaboration_generation(
                    repeat('a',64),'{book}','{page}',repeat('{digest}',64),
                    decode('01','hex'),'Page','{text}',{generation})""")

        for signature in [
            'app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text)',
            'app_internal.store_photobook_collaboration_update(text,uuid,uuid,text,bytea)',
        ]:
            self.assertEqual(query(f"SELECT has_function_privilege('ourspace_runtime','{signature}','EXECUTE')"), 'f')
        self.assertEqual(ticket(), '1')
        with self.assertRaises(subprocess.CalledProcessError):
            apply(2)
        self.assertEqual(apply(1), 't')
        self.assertEqual(apply(1), 'f')
        query(f"UPDATE photobooks.pages SET collaboration_generation=2 WHERE id='{page}'")
        self.assertEqual(ticket(), '')
        with self.assertRaises(subprocess.CalledProcessError):
            apply(1, 'd', 'Stale text')
        self.assertEqual(query(f"SELECT content->'elements'->0->>'text' FROM photobooks.pages WHERE id='{page}'"), 'Accepted')
        query(f"""SELECT app_internal.issue_photobook_collaboration_ticket(
            repeat('a',64),'{book}','{page}',repeat('e',64))""")
        self.assertEqual(query(f"""SELECT generation FROM app_internal.resolve_photobook_ticket_generation(
            repeat('e',64),'{book}','{page}')"""), '2')
        query(f"""SELECT app_internal.read_photobook_collaboration_document(
            repeat('a',64),'{book}','{page}')""")
        self.assertEqual(apply(2, 'd', 'New generation'), 't')

    def test_m01_book_presence_tickets_and_private_projection(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        editor='10000000-0000-4000-8000-000000000002'
        outsider=str(uuid.uuid4())
        invitation,space,grant,name_grant=[str(uuid.uuid4()) for _ in range(4)]
        owner_hash='a'*64
        editor_hash='b'*64
        outsider_hash='c'*64
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active');",self.database)
        sql(f"INSERT INTO account_platform.profiles(user_id,display_name) VALUES ('{owner}','Owner presence name'),('{editor}','Editor presence name'),('{outsider}','Outsider presence name') ON CONFLICT(user_id) DO UPDATE SET display_name=excluded.display_name;",self.database)
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{editor}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{editor}',2);
        COMMIT;""",self.database)
        for account,token_hash in [(owner,owner_hash),(editor,editor_hash),(outsider,outsider_hash)]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}','{token_hash}',now()+interval '1 hour');",self.database)

        book=sql(f"SELECT app_internal.register_photobook('{owner_hash}','{uuid.uuid4()}','Presence fixture',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        selection_element=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(coalesce(content,'{{}}'::jsonb),'{{elements}}',coalesce(content->'elements','[]'::jsonb)||jsonb_build_array(jsonb_build_object('id','{selection_element}','type','text','role','canvas','text','Synthetic visible selection')),true) WHERE id='{page}';",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{book}','{owner}','{editor}','{space}','editor'); UPDATE photobooks.pages SET access_mode='private' WHERE id='{page}';",self.database)

        owner_ticket='1'*64
        editor_ticket='2'*64
        self.assertEqual(sql(f"SELECT app_internal.issue_photobook_presence_ticket('{owner_hash}','{book}','{owner_ticket}') > clock_timestamp();",self.database),'t')
        self.assertEqual(sql(f"SELECT app_internal.issue_photobook_presence_ticket('{editor_hash}','{book}','{editor_ticket}') > clock_timestamp();",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.issue_photobook_presence_ticket('{outsider_hash}','{book}','{'3'*64}');",self.database)
        self.assertEqual(sql(f"SELECT session_hash||':'||actor_id::text FROM app_internal.resolve_photobook_presence_ticket('{owner_ticket}','{book}');",self.database),f"{owner_hash}:{owner}")
        self.assertEqual(sql(f"SELECT session_hash||':'||actor_id::text FROM app_internal.resolve_photobook_presence_ticket('{editor_ticket}','{book}');",self.database),f"{editor_hash}:{editor}")

        projection=f"'{editor_hash}','{owner_hash}','{book}','{page}'"
        hidden=sql(f"SELECT coalesce(display_name,'<null>')||':'||(page_order IS NOT NULL)::text||':'||(page_title IS NOT NULL)::text FROM app_internal.read_photobook_presence_projection({projection});",self.database)
        self.assertEqual(hidden,'<null>:false:false')
        owner_private_selection=sql(f"SELECT element_type||':'||element_position::text FROM app_internal.read_photobook_presence_selection('{owner_hash}','{book}','{page}','{selection_element}');",self.database)
        self.assertEqual(owner_private_selection,'text:1')
        editor_private_selection=sql(f"SELECT count(*) FROM app_internal.read_photobook_presence_selection('{editor_hash}','{book}','{page}','{selection_element}');",self.database)
        self.assertEqual(editor_private_selection,'0')
        sql(f"INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{name_grant}','{owner}','display_name','{editor}','{space}'); UPDATE photobooks.pages SET access_mode='inherited' WHERE id='{page}';",self.database)
        visible=sql(f"SELECT coalesce(display_name,'<null>')||':'||(page_order IS NOT NULL)::text||':'||(page_title IS NOT NULL)::text FROM app_internal.read_photobook_presence_projection({projection});",self.database)
        self.assertEqual(visible,'Owner presence name:true:true')
        editor_shared_selection=sql(f"SELECT element_type||':'||element_position::text FROM app_internal.read_photobook_presence_selection('{editor_hash}','{book}','{page}','{selection_element}');",self.database)
        self.assertEqual(editor_shared_selection,'text:1')
        sql(f"UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp() WHERE id='{name_grant}';",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.profile_field_grants WHERE id='{name_grant}' AND revoked_at IS NULL;",self.database),'0')
        revoked_name=sql(f"SELECT coalesce(display_name,'<null>') FROM app_internal.read_photobook_presence_projection({projection});",self.database)
        self.assertEqual(revoked_name,'<null>')
        sql(f"UPDATE photobooks.pages SET access_mode='private' WHERE id='{page}';",self.database)
        hidden_page=sql(f"SELECT (page_order IS NULL)::text||':'||(page_title IS NULL)::text FROM app_internal.read_photobook_presence_projection({projection});",self.database)
        self.assertEqual(hidden_page,'true:true')

        expired_ticket='4'*64
        sql(f"SELECT app_internal.issue_photobook_presence_ticket('{owner_hash}','{book}','{expired_ticket}'); UPDATE photobooks.photobook_presence_tickets SET created_at=clock_timestamp()-interval '2 seconds',expires_at=clock_timestamp()-interval '1 second' WHERE token_hash='{expired_ticket}';",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.resolve_photobook_presence_ticket('{expired_ticket}','{book}');",self.database),'0')
        revoked_ticket='5'*64
        sql(f"SELECT app_internal.issue_photobook_presence_ticket('{editor_hash}','{book}','{revoked_ticket}'); UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.resolve_photobook_presence_ticket('{revoked_ticket}','{book}');",self.database),'0')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.issue_photobook_presence_ticket(text,uuid,text)','EXECUTE')::text||':'||has_function_privilege('ourspace_runtime','app_internal.resolve_photobook_presence_ticket(text,uuid)','EXECUTE')::text||':'||has_function_privilege('ourspace_runtime','app_internal.read_photobook_presence_projection(text,text,uuid,uuid)','EXECUTE')::text;",self.database),'true:true:true')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.read_photobook_presence_selection(text,uuid,uuid,uuid)','EXECUTE')::text||':'||has_table_privilege('ourspace_runtime','photobooks.pages','SELECT')::text;",self.database),'true:false')

        # Exercise the read-only ephemeral room with real owner/editor sessions and two owner tabs.
        presence_grant=str(uuid.uuid4())
        presence_name_grant=str(uuid.uuid4())
        presence_editor_name_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{presence_grant}','{book}','{owner}','{editor}','{space}','editor'); INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{presence_name_grant}','{owner}','display_name','{editor}','{space}'),('{presence_editor_name_grant}','{editor}','display_name','{owner}','{space}'); UPDATE photobooks.pages SET access_mode='inherited' WHERE id='{page}';",self.database)
        book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        page_two=sql(f"SELECT app_internal.create_photobook_page('{owner_hash}','{uuid.uuid4()}','{book}',{book_version},NULL,NULL);",self.database)
        sql(f"UPDATE photobooks.pages SET title='Page 2',access_mode='inherited' WHERE id='{page_two}';",self.database)
        owner_presence_ticket=base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip('=')
        owner_presence_ticket_2=base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip('=')
        editor_presence_ticket=base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip('=')
        sql(f"SELECT app_internal.issue_photobook_presence_ticket('{owner_hash}','{book}','{hashlib.sha256(owner_presence_ticket.encode()).hexdigest()}'); SELECT app_internal.issue_photobook_presence_ticket('{owner_hash}','{book}','{hashlib.sha256(owner_presence_ticket_2.encode()).hexdigest()}'); SELECT app_internal.issue_photobook_presence_ticket('{editor_hash}','{book}','{hashlib.sha256(editor_presence_ticket.encode()).hexdigest()}');",self.database)
        password=(ROOT/'.local/db-password').read_text(encoding='utf-8').strip()
        from urllib.parse import quote
        database_url=f"postgresql://ourspace_owner:{quote(password,safe='')}@127.0.0.1:55432/{self.database}"
        env={**__import__('os').environ,'DATABASE_URL':database_url,'BOOK_ID':book,'PAGE_ID':page,'PAGE2_ID':page_two,'OWNER_PRESENCE_TICKET':owner_presence_ticket,'OWNER_PRESENCE_TICKET_2':owner_presence_ticket_2,'EDITOR_PRESENCE_TICKET':editor_presence_ticket,'OWNER_ID':owner,'EDITOR_ID':editor,'GRANT_ID':presence_grant,'DISPLAY_NAME_GRANT_ID':presence_name_grant}
        try:
            result=subprocess.run(['node',str(ROOT/'scripts/photobook_presence_probe.mjs')],cwd=ROOT,env=env,text=True,capture_output=True,timeout=45)
        except subprocess.TimeoutExpired as error:
            self.fail('The Photobook presence WebSocket probe exceeded 45 seconds. stdout='+str(error.stdout)+' stderr='+str(error.stderr))
        self.assertEqual(result.returncode,0,'The real multi-tab Book-presence WebSocket probe failed: '+result.stderr[-5000:])
        measured=json.loads(result.stdout.strip().splitlines()[-1])
        self.assertEqual(measured['result'],'passed')
        self.assertTrue(measured['twoTabs'])
        self.assertTrue(measured['crossPage'])
        self.assertTrue(measured['privatePageHidden'])
        self.assertTrue(measured['revokedProfileHidden'])
        self.assertTrue(measured['revokedBookClosed'])
        self.assertTrue(measured['cleanDisconnectRemainsSaved'])
        self.assertTrue(measured['disconnectSelectionClears'])
        self.assertTrue(measured['revokeSelectionClears'])
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_collaboration_updates WHERE book_id='{book}';",self.database),'0')
        print('M01 Book-presence WebSocket:',json.dumps(measured,sort_keys=True))
    def test_m01_owner_publication_preview(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        owner = '10000000-0000-4000-8000-000000000001'
        partner = '10000000-0000-4000-8000-000000000002'
        space, invitation = uuid.uuid4(), uuid.uuid4()
        query(f"""BEGIN;
            UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
                VALUES ('{invitation}','{owner}',repeat('a',64));
            UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',
                accepted_at=now() WHERE id='{invitation}';
            UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=now(),ended_at=now()
                WHERE id='{invitation}';
            INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
            INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
                VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES
                (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour'),
                (gen_random_uuid(),'{partner}',repeat('b',64),now()+interval '1 hour');
            COMMIT;""")
        book = query("""SELECT app_internal.register_photobook(
            repeat('a',64),gen_random_uuid(),'Historical book',NULL,'portrait')""")
        media = query("""SELECT app_internal.register_media(repeat('b',64),gen_random_uuid(),
            'Partner image','image/jpeg','media',gen_random_uuid(),3,repeat('c',64))""")
        query(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES (gen_random_uuid(),'{media}','{partner}','{owner}','{space}','viewer'),
                   (gen_random_uuid(),'{book}','{owner}','{partner}','{space}','editor')""")
        content = {'elements': [
            {'id': str(uuid.uuid4()), 'type': 'text', 'text': 'Published text'},
            {'id': str(uuid.uuid4()), 'type': 'image', 'mediaId': media, 'variantId': None},
            {'id': str(uuid.uuid4()), 'type': 'image', 'mediaId': media, 'variantId': str(uuid.uuid4())},
        ]}
        query(f"""UPDATE photobooks.pages SET content='{json.dumps(content)}'::jsonb WHERE book_id='{book}'""")
        first_page = query(f"SELECT id FROM photobooks.pages WHERE book_id='{book}'")
        second_page = query(f"""SELECT app_internal.create_photobook_page(
            repeat('a',64),gen_random_uuid(),'{book}',1,NULL,NULL)""")
        publication = query(f"""SELECT app_internal.publish_photobook(
            repeat('a',64),gen_random_uuid(),'{book}',2,true)""")
        query(f"""UPDATE photobooks.pages SET content='{{"elements":[]}}' WHERE book_id='{book}';
            UPDATE photobooks.photobooks SET title='Changed draft' WHERE id='{book}'""")

        def preview(token='a', book_id=book, publication_id=publication):
            result = query(f"""SET ROLE ourspace_runtime;
                SELECT row_to_json(p) FROM app_internal.read_owned_photobook_publication(
                    repeat('{token}',64),'{book_id}','{publication_id}') p""")
            return json.loads(result) if result else None

        query('GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime')
        snapshot = preview()
        self.assertEqual(snapshot['title'], 'Historical book')
        self.assertEqual([page['id'] for page in snapshot['pages']], [first_page, second_page])
        query(f"""UPDATE photobooks.pages SET access_mode='private' WHERE id='{second_page}';
            UPDATE account_platform.resources SET deleted_at=now() WHERE id='{second_page}'""")
        self.assertEqual([page['id'] for page in preview()['pages']], [first_page])
        self.assertEqual(snapshot['pages'][0]['content']['elements'], content['elements'][:2])
        self.assertIsNone(preview('b'))
        self.assertIsNone(preview(book_id=uuid.uuid4()))
        self.assertIsNone(preview(publication_id=uuid.uuid4()))
        query(f"UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id='{media}'")
        filtered = preview()
        self.assertEqual(filtered['pages'][0]['content']['elements'], content['elements'][:1])
        self.assertNotIn(media, json.dumps(filtered))
        query("UPDATE account_platform.sessions SET revoked_at=now() WHERE token_hash=repeat('a',64)")
        self.assertIsNone(preview())

    def test_m01_explicit_photobook_source_selection(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        owner = '10000000-0000-4000-8000-000000000001'
        editor = '10000000-0000-4000-8000-000000000002'
        space, invitation = uuid.uuid4(), uuid.uuid4()
        query(f"""BEGIN;
            UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
                VALUES ('{invitation}','{owner}',repeat('a',64));
            UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{editor}',
                accepted_at=now() WHERE id='{invitation}';
            UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=now(),ended_at=now()
                WHERE id='{invitation}';
            INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
            INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
                VALUES ('{space}','{owner}',1),('{space}','{editor}',2);
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES
                (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour'),
                (gen_random_uuid(),'{editor}',repeat('b',64),now()+interval '1 hour');
            COMMIT;""")
        book = query("""SELECT app_internal.register_photobook(
            repeat('a',64),gen_random_uuid(),'Source selection',NULL,'portrait')""")
        query(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES (gen_random_uuid(),'{book}','{owner}','{editor}','{space}','editor')""")
        first_page = query(f"SELECT id FROM photobooks.pages WHERE book_id='{book}'")
        second_page = query(f"""SELECT app_internal.create_photobook_page(
            repeat('a',64),gen_random_uuid(),'{book}',1,NULL,NULL)""")
        media = query(f"""SELECT app_internal.register_media(
            repeat('a',64),gen_random_uuid(),'Source selection image','image/png','media',gen_random_uuid(),3,repeat('a',64))""")
        source_binary = query(f"SELECT id FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original'")
        variant = uuid.uuid4()
        query(f"""INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
            VALUES ('{variant}','{media}','{source_binary}','{owner}',gen_random_uuid(),1,'{{}}','image/png','ready',3,repeat('b',64),clock_timestamp());
            INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256)
            VALUES ('{variant}','{media}','variant','media',gen_random_uuid(),3,repeat('b',64))""")
        text_element, image_element, hidden_element = uuid.uuid4(), uuid.uuid4(), uuid.uuid4()
        query(f"""UPDATE photobooks.pages SET content='{{"elements":[
            {{"id":"{text_element}","type":"text","text":"Published copy"}},
            {{"id":"{image_element}","type":"image","mediaId":"{media}","variantId":"{variant}"}}]}}'
            WHERE id='{first_page}'""")
        publication = query(f"""SELECT app_internal.publish_photobook(
            repeat('a',64),gen_random_uuid(),'{book}',2,true)""")
        draft_text_element = uuid.uuid4()
        query(f"""UPDATE photobooks.pages SET title='Draft title',
            content='{{"elements":[
            {{"id":"{draft_text_element}","type":"text","text":"Draft copy"}},
            {{"id":"{image_element}","type":"image","mediaId":"{media}","variantId":"{variant}"}},
            {{"id":"{hidden_element}","type":"text","text":"Hidden draft layer","hidden":true}}]}}'
            WHERE id='{first_page}';
            UPDATE photobooks.pages SET access_mode='private' WHERE id='{second_page}';
            UPDATE photobooks.photobooks SET status='draft' WHERE id='{book}'""")
        draft_only_private_page = query(f"""SELECT app_internal.create_photobook_page(
            repeat('a',64),gen_random_uuid(),'{book}',
            (SELECT version FROM photobooks.photobooks WHERE id='{book}'),NULL,NULL)""")
        query(f"UPDATE photobooks.pages SET title='Unpublished private page title',access_mode='private' WHERE id='{draft_only_private_page}'")
        query('GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime')

        def read(token, source):
            result = query(f"""SET ROLE ourspace_runtime;
                SELECT row_to_json(p) FROM app_internal.read_photobook_source(
                    repeat('{token}',64),'{book}','{source}') p""")
            return json.loads(result) if result else None

        draft = read('b', 'draft')
        self.assertEqual(draft['source'], 'draft')
        self.assertEqual(draft['title'], 'Source selection')
        self.assertEqual(draft['pages'][0]['content']['elements'][0]['text'], 'Draft copy')
        self.assertEqual(len(draft['pages'][0]['content']['elements']), 2)
        self.assertEqual(draft['pages'][0]['content']['elements'][1]['id'], str(hidden_element))
        self.assertTrue(draft['pages'][0]['content']['elements'][1]['hidden'])
        self.assertNotIn('omitted_private_page_count', draft)
        self.assertTrue(draft['has_draft'])
        self.assertTrue(draft['has_published'])
        published = read('b', 'published')
        self.assertEqual(published['publication_id'], publication)
        self.assertEqual(published['title'], 'Source selection')
        self.assertEqual(published['pages'][0]['content']['elements'][0]['text'], 'Published copy')
        self.assertEqual(len(published['pages'][0]['content']['elements']), 1)
        self.assertEqual([page['id'] for page in published['pages']], [first_page])
        self.assertNotIn('omitted_private_page_count', published)
        query(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES (gen_random_uuid(),'{media}','{owner}','{editor}','{space}','viewer')""")
        granted_draft = read('b', 'draft')
        granted_published = read('b', 'published')
        self.assertEqual(granted_draft['pages'][0]['content']['elements'][1]['id'], str(image_element))
        self.assertEqual(granted_published['pages'][0]['content']['elements'][1]['id'], str(image_element))
        self.assertEqual(granted_draft['pages'][0]['content']['elements'][2]['id'], str(hidden_element))
        self.assertNotIn(str(hidden_element), json.dumps(granted_published))
        query(f"UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id='{media}'")
        revoked_draft = read('b', 'draft')
        revoked_published = read('b', 'published')
        self.assertEqual(len(revoked_draft['pages'][0]['content']['elements']), 2)
        self.assertEqual(revoked_draft['pages'][0]['content']['elements'][1]['id'], str(hidden_element))
        self.assertEqual(len(revoked_published['pages'][0]['content']['elements']), 1)
        query(f"""UPDATE account_platform.resource_grants SET revoked_at=now()
            WHERE resource_id='{book}' AND grantee_id='{editor}' AND revoked_at IS NULL;
            INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
                VALUES (gen_random_uuid(),'{book}','{owner}','{editor}','{space}','viewer')""")
        current_reader = read('b', 'current')
        explicit_published_reader = read('b', 'published')
        self.assertEqual(current_reader['source'], 'published')
        self.assertEqual(current_reader['pages'], explicit_published_reader['pages'])
        self.assertNotIn('omitted_private_page_count', current_reader)
        self.assertNotIn('omitted_private_page_count', explicit_published_reader)
        self.assertNotIn('Unpublished private page title', json.dumps(current_reader))
        query(f"UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id='{book}' AND revoked_at IS NULL")
        self.assertIsNone(read('b', 'published'))
        self.assertIsNone(read('b', 'draft'))
        owner_published = read('a', 'published')
        self.assertEqual([page['id'] for page in owner_published['pages']], [first_page, second_page])
        self.assertNotIn('omitted_private_page_count', owner_published)
    def test_m01_owner_publication_restore_is_atomic_and_fenced(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        owner = '10000000-0000-4000-8000-000000000001'
        partner = '10000000-0000-4000-8000-000000000002'
        space, invitation = uuid.uuid4(), uuid.uuid4()
        query(f"""BEGIN;
            UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
                VALUES ('{invitation}','{owner}',repeat('a',64));
            UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',
                accepted_at=now() WHERE id='{invitation}';
            UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=now(),ended_at=now()
                WHERE id='{invitation}';
            INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
            INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
                VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES
                (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour'),
                (gen_random_uuid(),'{partner}',repeat('b',64),now()+interval '1 hour');
            COMMIT;""")
        query('GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime')

        book = query("""SELECT app_internal.register_photobook(
            repeat('a',64),gen_random_uuid(),'Restorable book','Before description','portrait')""")
        page = query(f"SELECT id FROM photobooks.pages WHERE book_id='{book}'")
        second_page = query(f"""SELECT app_internal.create_photobook_page(
            repeat('a',64),gen_random_uuid(),'{book}',1,NULL,NULL)""")
        query(f"UPDATE photobooks.pages SET content='{{\"elements\":[{{\"id\":\"{uuid.uuid4()}\",\"type\":\"text\",\"text\":\"Second page\"}}]}}'::jsonb WHERE id='{second_page}'")
        media = query(f"""SELECT app_internal.register_media(repeat('b',64),'{uuid.uuid4()}',
            'Shared illustration','image/jpeg','media','{uuid.uuid4()}',3,repeat('c',64))""")
        query(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES (gen_random_uuid(),'{media}','{partner}','{owner}','{space}','viewer'),
                   (gen_random_uuid(),'{book}','{owner}','{partner}','{space}','editor')""")

        element = str(uuid.uuid4())
        content = {'elements': [
            {'id': element, 'type': 'text', 'text': 'Published text'},
            {'id': str(uuid.uuid4()), 'type': 'image', 'mediaId': media, 'variantId': None},
        ]}
        image_element = content['elements'][1]
        query(f"""SELECT app_internal.register_media_usage_link(
            repeat('a',64),'{uuid.uuid4()}','{media}',NULL,'M01','{page}','{image_element['id']}','photobook_page',true)""")
        query(f"UPDATE photobooks.pages SET content='{json.dumps(content)}'::jsonb WHERE id='{page}'")
        publication = query(f"""SELECT app_internal.publish_photobook(
            repeat('a',64),'{uuid.uuid4()}','{book}',2,true)""")
        publication_pages = query(f"SELECT pages FROM photobooks.photobook_publications WHERE id='{publication}'")
        query(f"""SELECT app_internal.delete_photobook_page(
            repeat('a',64),'{uuid.uuid4()}','{book}','{second_page}',3,1,true)""")
        third_page = query(f"""SELECT app_internal.create_photobook_page(
            repeat('a',64),gen_random_uuid(),'{book}',4,NULL,NULL)""")

        later = {'elements': [{'id': element, 'type': 'text', 'text': 'Unsaved draft text'}]}
        query(f"""UPDATE photobooks.pages SET content='{json.dumps(later)}'::jsonb,version=version+1 WHERE id='{page}';
            UPDATE photobooks.photobooks SET title='Current Draft title',description='Current Draft description',
                status='draft',version=version+1 WHERE id='{book}';
            UPDATE media_library.media_usage_links SET revoked_at=now(),revoked_by='{owner}'
                WHERE consumer_module='M01' AND consumer_resource_id='{page}' AND revoked_at IS NULL;
            UPDATE account_platform.resource_grants SET revoked_at=now()
                WHERE resource_id='{media}' AND grantee_id='{owner}' AND revoked_at IS NULL;""")
        expected_version = query(f"SELECT version FROM photobooks.photobooks WHERE id='{book}'")
        command = str(uuid.uuid4())

        with self.assertRaises(subprocess.CalledProcessError):
            query(f"""SET ROLE ourspace_runtime; SELECT app_internal.restore_photobook_publication(
                repeat('a',64),'{command}','{book}','{publication}',{expected_version},true)""")
        self.assertEqual(query(f"SELECT version FROM photobooks.photobooks WHERE id='{book}'"), expected_version)
        self.assertEqual(query(f"SELECT title FROM photobooks.photobooks WHERE id='{book}'"), 'Current Draft title')
        self.assertEqual(query(f"SELECT count(*) FROM photobooks.photobook_draft_revisions WHERE book_id='{book}'"), '0')
        self.assertEqual(query(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{second_page}','{third_page}') AND deleted_at IS NULL"), '1')

        query(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES (gen_random_uuid(),'{media}','{partner}','{owner}','{space}','viewer')""")
        restored_revision = query(f"""SET ROLE ourspace_runtime; SELECT app_internal.restore_photobook_publication(
            repeat('a',64),'{command}','{book}','{publication}',{expected_version},true)""")

        self.assertEqual(query(f"SELECT title||':'||status FROM photobooks.photobooks WHERE id='{book}'"),
                         'Restorable book:draft')
        self.assertEqual(json.loads(query(f"SELECT content FROM photobooks.pages WHERE id='{page}'")), content)
        self.assertEqual(query(f"SELECT collaboration_generation FROM photobooks.pages WHERE id='{page}'"), '2')
        self.assertEqual(query(f"SELECT collaboration_generation FROM photobooks.pages WHERE id='{second_page}'"), '2')
        self.assertEqual(query(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{page}','{second_page}') AND deleted_at IS NULL"), '2')
        self.assertEqual(query(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{third_page}'"), 't')
        self.assertEqual(query(f"SELECT restored_at IS NOT NULL FROM photobooks.page_recoveries WHERE page_id='{second_page}'"), 't')
        self.assertEqual(query(f"SELECT restored_at IS NULL FROM photobooks.page_recoveries WHERE page_id='{third_page}'"), 't')
        self.assertEqual(query(f"SELECT generation FROM photobooks.photobook_collaboration_archives WHERE page_id='{page}'"), '1')
        self.assertEqual(query(f"SELECT count(*) FROM photobooks.photobook_collaboration_archives WHERE page_id='{second_page}'"), '1')
        self.assertEqual(query(f"""SELECT count(*) FROM media_library.media_usage_links
            WHERE consumer_resource_id='{page}' AND placement_id='{image_element['id']}'
              AND revoked_at IS NULL"""), '1')
        self.assertEqual(query(f"""SELECT string_agg(reason,',' ORDER BY revision_number)
            FROM photobooks.photobook_draft_revisions WHERE book_id='{book}'"""), 'before_restore,restore')
        self.assertIn('Unsaved draft text', query(f"""SELECT snapshot FROM photobooks.photobook_draft_revisions
            WHERE book_id='{book}' AND reason='before_restore'"""))
        self.assertIn(second_page, query(f"""SELECT snapshot FROM photobooks.photobook_draft_revisions
            WHERE book_id='{book}' AND reason='before_restore'"""))
        self.assertEqual(query(f"""SELECT count(*) FROM photobooks.photobook_publications
            WHERE id='{publication}' AND pages='{publication_pages}'::jsonb"""), '1')
        self.assertEqual(query(f"""SET ROLE ourspace_runtime;
            SELECT app_internal.restore_photobook_publication(
              repeat('a',64),'{command}','{book}','{publication}',{expected_version},true)"""), restored_revision)

        with self.assertRaises(subprocess.CalledProcessError):
            query(f"""SET ROLE ourspace_runtime; SELECT app_internal.restore_photobook_publication(
                repeat('b',64),'{uuid.uuid4()}','{book}','{publication}',{expected_version},true)""")
        with self.assertRaises(subprocess.CalledProcessError):
            query(f"UPDATE photobooks.photobook_publications SET title='changed' WHERE id='{publication}'")
        with self.assertRaises(subprocess.CalledProcessError):
            query(f"UPDATE photobooks.photobook_draft_revisions SET snapshot='{{}}' WHERE id='{restored_revision}'")

        revisions = json.loads(query(f"""SET ROLE ourspace_runtime;
            SELECT json_agg(json_build_object('id',id,'number',revision_number,'reason',reason)
              ORDER BY revision_number DESC)
            FROM app_internal.list_owned_photobook_draft_revisions(repeat('a',64),'{book}',NULL)"""))
        self.assertEqual([item['reason'] for item in revisions], ['restore','before_restore'])
        original_before_restore = query(f"SELECT id FROM photobooks.photobook_draft_revisions WHERE book_id='{book}' AND reason='before_restore'")
        original_restore = query(f"SELECT id FROM photobooks.photobook_draft_revisions WHERE book_id='{book}' AND reason='restore'")
        preview = json.loads(query(f"""SET ROLE ourspace_runtime;
            SELECT json_build_object('title',title,'description',description,'pages',pages)::text
            FROM app_internal.read_owned_photobook_draft_revision(repeat('a',64),'{book}','{original_before_restore}')"""))
        self.assertEqual(preview['title'], 'Current Draft title')
        self.assertIn('Unsaved draft text', json.dumps(preview['pages']))
        self.assertEqual(query(f"""SET ROLE ourspace_runtime;
            SELECT count(*) FROM app_internal.list_owned_photobook_draft_revisions(repeat('b',64),'{book}',NULL)"""), '0')
        self.assertEqual(query(f"""SET ROLE ourspace_runtime;
            SELECT count(*) FROM app_internal.read_owned_photobook_draft_revision(repeat('b',64),'{book}','{original_before_restore}')"""), '0')

        current_version = int(query(f"SELECT version FROM photobooks.photobooks WHERE id='{book}'"))
        revision_command = str(uuid.uuid4())
        draft_restore = query(f"""SET ROLE ourspace_runtime;
            SELECT app_internal.restore_photobook_draft_revision(
              repeat('a',64),'{revision_command}','{book}','{original_before_restore}',{current_version},true)""")
        self.assertEqual(query(f"""SET ROLE ourspace_runtime;
            SELECT app_internal.restore_photobook_draft_revision(
              repeat('a',64),'{revision_command}','{book}','{original_before_restore}',{current_version},true)"""), draft_restore)
        self.assertEqual(query(f"SELECT title||':'||description||':'||status FROM photobooks.photobooks WHERE id='{book}'"),
                         'Current Draft title:Current Draft description:draft')
        self.assertEqual(json.loads(query(f"SELECT content FROM photobooks.pages WHERE id='{page}'")), later)
        self.assertEqual(query(f"SELECT count(*) FROM photobooks.photobook_publications WHERE id='{publication}' AND pages='{publication_pages}'::jsonb"), '1')
        self.assertEqual(query(f"""SELECT count(*) FROM photobooks.photobook_draft_revisions
            WHERE book_id='{book}' AND reason IN ('before_restore','restore')"""), '4')
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{revision_command}' AND action='photobook.draft_revision.restore'"), '1')
        with self.assertRaises(subprocess.CalledProcessError):
            query(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.restore_photobook_draft_revision(
                  repeat('b',64),'{uuid.uuid4()}','{book}','{original_before_restore}',{current_version + 1},true)""")

        query(f"UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id='{media}' AND grantee_id='{owner}' AND revoked_at IS NULL")
        filtered = json.loads(query(f"""SET ROLE ourspace_runtime;
            SELECT pages FROM app_internal.read_owned_photobook_draft_revision(repeat('a',64),'{book}','{original_restore}')"""))
        self.assertNotIn(media, json.dumps(filtered))

    def test_m01_owner_publication_milestones(self):
        migrate(database=self.database)
        seed(self.database)
        def query(statement):
            return sql(statement, self.database)
        query("UPDATE account_platform.accounts SET state='active'")
        for slot, token in [(1, 'a'), (2, 'b')]:
            account = f"10000000-0000-4000-8000-00000000000{slot}"
            query(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
                VALUES(gen_random_uuid(),'{account}',repeat('{token}',64),now()+interval '1 hour')""")
        book = query("""SELECT app_internal.register_photobook(
            repeat('a',64),gen_random_uuid(),'History test',NULL,'portrait')""")
        for version in range(1, 28):
            query(f"""SELECT app_internal.publish_photobook(
                repeat('a',64),gen_random_uuid(),'{book}',{version},true)""")
        signature = 'app_internal.list_owned_photobook_publications(text,uuid,bigint)'
        public_execute = query(f"""SELECT EXISTS (
            SELECT FROM pg_proc p, aclexplode(p.proacl) a
            WHERE p.oid='{signature}'::regprocedure AND a.grantee=0
              AND a.privilege_type='EXECUTE')""")
        self.assertEqual(public_execute, 'f')
        def history(token, before="NULL"):
            return query(f"""SELECT publication_version FROM app_internal.list_owned_photobook_publications(
                repeat('{token}',64),'{book}',{before})""").splitlines()
        self.assertEqual(history('a'), [str(v) for v in range(27, 2, -1)])
        self.assertEqual(history('a', '3'), ['2', '1'])
        self.assertEqual(history('b'), [])
        self.assertEqual(history('x'), [])
        query(f"UPDATE account_platform.resources SET deleted_at=now() WHERE id='{book}'")
        self.assertEqual(history('a'), [])
        query(f"UPDATE account_platform.resources SET deleted_at=NULL WHERE id='{book}'")
        query("UPDATE account_platform.sessions SET revoked_at=now() WHERE token_hash=repeat('a',64)")
        self.assertEqual(history('a'), [])

    def test_m01_photobook_private_create_list_and_opening_page(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        space,invitation=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='photobook_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.issue_resource_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean),app_internal.revoke_resource_grant(text,uuid,uuid,uuid,bigint,boolean),app_internal.list_photobooks(text),app_internal.read_photobook(text,uuid),app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),app_internal.set_photobook_publish_grant(text,uuid,uuid,uuid,boolean,bigint,boolean),app_internal.edit_photobook_page_text(text,uuid,uuid,uuid,bigint,uuid,text,text,boolean),app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean),app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean),app_internal.update_photobook_page_element_layout(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean),app_internal.set_photobook_page_image_crop(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean),app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean),app_internal.update_photobook_page_element_transform(text,uuid,uuid,uuid,bigint,uuid,numeric,text,boolean),app_internal.set_photobook_page_access_mode(text,uuid,uuid,uuid,bigint,text,boolean),app_internal.read_photobook_permission_history(text,uuid,integer,integer),app_internal.photobook_page_manager_state(text,uuid),app_internal.create_photobook_page(text,uuid,uuid,bigint,uuid,bigint),app_internal.reorder_photobook_pages(text,uuid,uuid,bigint,jsonb),app_internal.delete_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean),app_internal.restore_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean),app_internal.can_read_photobook_page(text,uuid,uuid) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        first_command=str(uuid.uuid4())
        def register(command, title='First book', orientation='portrait', token='a'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.register_photobook(repeat('{token}',64),'{command}','{title}',NULL,'{orientation}'); COMMIT;",self.database)
        def listing(token='a'):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(row_to_json(b)),'[]'::json) FROM app_internal.list_photobooks(repeat('{token}',64)) b; COMMIT;",self.database))
        def detail(book, token='a'):
            output=sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT row_to_json(b) FROM app_internal.read_photobook(repeat('{token}',64),'{book}') b; COMMIT;",self.database)
            return json.loads(output) if output else None
        book=register(first_command)
        repeated=register(first_command)
        self.assertEqual(book,repeated)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE book_id='{book}';",self.database),'1')
        page=detail(book)['pages'][0]['id']
        owner_page_state=json.loads(sql(f"SET ROLE {role}; SELECT row_to_json(s) FROM app_internal.photobook_page_manager_state(repeat('a',64),'{book}') s;",self.database))
        self.assertTrue(owner_page_state['can_manage_pages'])
        self.assertEqual(owner_page_state['page_access_modes'][0]['accessMode'],'inherited')
        self.assertEqual(detail(book)['pages'][0]['pageOrder'],1)
        self.assertEqual(detail(book)['status'],'draft')
        legacy_element=str(uuid.uuid4())
        text_element=str(uuid.uuid4())
        canvas_text_element=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{legacy_element}','type','sticker','emoji','🌙'),jsonb_build_object('id','{canvas_text_element}','type','text','text','Canvas before','role','canvas'))) WHERE id='{page}';",self.database)
        self.assertEqual(sql(f"SELECT owner_id FROM photobooks.photobooks WHERE id='{book}' AND title='First book';",self.database),a)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{first_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{first_command}';",self.database),'1')
        second=register(str(uuid.uuid4()),title='First book',orientation='landscape')
        self.assertNotEqual(second,book)
        self.assertEqual(sql(f"SELECT orientation FROM photobooks.photobooks WHERE id='{second}';",self.database),'landscape')
        self.assertEqual({entry['id'] for entry in listing()},{book,second})
        self.assertEqual(listing('b'),[])
        self.assertIsNone(detail(book,'b'))
        commenter_publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{second}',1,true);",self.database)
        self.assertTrue(commenter_publication)
        commenter_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{commenter_grant}','{second}','{a}','{b}','{space}','commenter');",self.database)
        self.assertIn(second,{entry['id'] for entry in listing('b')})
        commenter_detail=detail(second,'b')
        self.assertEqual(commenter_detail['status'],'published')
        self.assertEqual(len(commenter_detail['pages']),1)
        self.assertEqual(commenter_detail['pages'][0]['title'],'Page 1')

        snapshot_book=register(str(uuid.uuid4()),title='Stable publication')
        snapshot_page=detail(snapshot_book,'a')['pages'][0]['id']
        snapshot_page_command=str(uuid.uuid4())
        snapshot_page_2=sql(f"SET ROLE {role}; SELECT app_internal.create_photobook_page(repeat('a',64),'{snapshot_page_command}','{snapshot_book}',1,NULL,NULL);",self.database)
        snapshot_publish_command=str(uuid.uuid4())
        self.assertTrue(sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{snapshot_publish_command}','{snapshot_book}',2,true);",self.database))
        snapshot_book_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{snapshot_book_grant}','{snapshot_book}','{a}','{b}','{space}','viewer');",self.database)
        published_before=detail(snapshot_book,'b')
        self.assertEqual({item['id'] for item in published_before['pages']},{snapshot_page,snapshot_page_2})
        delete_snapshot_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{snapshot_book}';",self.database))
        delete_snapshot_command=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_page(repeat('a',64),'{delete_snapshot_command}','{snapshot_book}','{snapshot_page_2}',{delete_snapshot_version},1,true);",self.database),snapshot_page_2)
        self.assertEqual(detail(snapshot_book,'b')['pages'],published_before['pages'])
        restore_snapshot_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{snapshot_book}';",self.database))
        restore_snapshot_command=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.restore_photobook_page(repeat('a',64),'{restore_snapshot_command}','{snapshot_book}','{snapshot_page_2}',{restore_snapshot_version},2,true);",self.database),snapshot_page_2)
        self.assertEqual(detail(snapshot_book,'b')['pages'],published_before['pages'])
        snapshot_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{snapshot_page_2}';",self.database))
        snapshot_page_access_command=str(uuid.uuid4())
        snapshot_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{snapshot_book}';",self.database))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('a',64),'{snapshot_page_access_command}','{snapshot_book}','{snapshot_page_2}',{snapshot_page_version},'private',true);",self.database),snapshot_page_2)
        self.assertEqual(len(detail(snapshot_book,'b')['pages']),1)
        snapshot_page_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{snapshot_page_grant}','{snapshot_page_2}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(len(detail(snapshot_book,'b')['pages']),2)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{snapshot_page_grant}';",self.database)
        self.assertEqual(len(detail(snapshot_book,'b')['pages']),1)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{snapshot_book_grant}';",self.database)
        self.assertIsNone(detail(snapshot_book,'b'))

        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{commenter_grant}';",self.database)
        self.assertNotIn(second,{entry['id'] for entry in listing('b')})
        self.assertIsNone(detail(second,'b'))
        grant=str(uuid.uuid4())
        self.assertNotIn(book,{entry['id'] for entry in listing('b')})
        self.assertIsNone(detail(book,'b'))
        editor_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{editor_grant}','{book}','{a}','{b}','{space}','editor');",self.database)
        editor_page_state=json.loads(sql(f"SET ROLE {role}; SELECT row_to_json(s) FROM app_internal.photobook_page_manager_state(repeat('b',64),'{book}') s;",self.database))
        self.assertTrue(editor_page_state['can_manage_pages'])
        self.assertFalse(editor_page_state['can_manage_page_access'])
        self.assertEqual(len(editor_page_state['page_access_modes']),1)
        publish_command=str(uuid.uuid4())
        editor_publish_sql=f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('b',64),'{publish_command}','{book}',1,true);"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(editor_publish_sql,self.database)
        grant_publish_command=str(uuid.uuid4())
        set_publish_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_publish_grant(repeat('a',64),'{grant_publish_command}','{book}','{b}',true,1,true);"
        self.assertEqual(sql(set_publish_sql,self.database),'t')
        self.assertEqual(sql(set_publish_sql,self.database),'t')
        self.assertEqual(sql(f"SELECT can_publish FROM account_platform.resource_grants WHERE id='{editor_grant}';",self.database),'t')
        revoke_publish_command=str(uuid.uuid4())
        revoke_publish_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_publish_grant(repeat('a',64),'{revoke_publish_command}','{book}','{b}',false,2,true);"
        self.assertEqual(sql(revoke_publish_sql,self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('b',64),'{publish_command}','{book}',3,true);",self.database)
        restore_publish_command=str(uuid.uuid4())
        restore_publish_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_publish_grant(repeat('a',64),'{restore_publish_command}','{book}','{b}',true,3,true);"
        self.assertEqual(sql(restore_publish_sql,self.database),'t')
        publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('b',64),'{publish_command}','{book}',4,true);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('b',64),'{publish_command}','{book}',4,true);",self.database),publication)
        edit_command=str(uuid.uuid4())
        edit_sql=f"SET ROLE {role}; SELECT app_internal.edit_photobook_page_text(repeat('b',64),'{edit_command}','{book}','{page}',1,'{text_element}','Editor draft','Visible only in draft',true);"
        self.assertEqual(sql(edit_sql,self.database),page)
        self.assertEqual(sql(edit_sql,self.database),page)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),'2')
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'draft')
        elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual({item['id'] for item in elements},{legacy_element,canvas_text_element,text_element})
        self.assertEqual(detail(book,'b')['pages'][0]['title'],'Editor draft')
        self.assertEqual(detail(book,'b')['pages'][0]['content']['elements'][-1]['id'],text_element)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_page_text(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',1,'{text_element}','Stale edit','Rejected',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',2,'private',true);",self.database)
        self.assertEqual(detail(book,'a')['pages'][0]['title'],'Editor draft')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{editor_grant}';",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{book}','{a}','{b}','{space}','viewer');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_page_text(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',2,'{text_element}','Viewer edit','Rejected',true);",self.database)
        owner_edit_command=str(uuid.uuid4())
        owner_edit_sql=f"SET ROLE {role}; SELECT app_internal.edit_photobook_page_text(repeat('a',64),'{owner_edit_command}','{book}','{page}',2,'{text_element}','Owner draft','Owner draft text',true);"
        self.assertEqual(sql(owner_edit_sql,self.database),page)
        self.assertEqual(sql(owner_edit_sql,self.database),page)
        self.assertIn(book,{entry['id'] for entry in listing('b')})
        published=detail(book,'b')
        self.assertEqual(published['status'],'published')
        self.assertEqual(published['pages'][0]['title'],'Page 1')
        self.assertEqual(published['pages'][0]['id'],page)
        self.assertEqual(published['pages'][0]['content']['elements'][0]['id'],legacy_element)
        private_command=str(uuid.uuid4())
        private_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('a',64),'{private_command}','{book}','{page}',3,'private',true);"
        self.assertEqual(sql(private_sql,self.database),page)
        self.assertEqual(sql(private_sql,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('a',64),'{private_command}','{book}','{page}',3,'inherited',true);",self.database)
        self.assertEqual(sql(f"SELECT access_mode||':'||version FROM photobooks.pages WHERE id='{page}';",self.database),'private:4')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{private_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{private_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',4,'inherited',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',3,'inherited',true);",self.database)
        self.assertEqual(detail(book,'b')['pages'],[])
        self.assertIsNone(next((item['opening_page_id'] for item in listing('b') if item['id']==book),None))
        restore_command=str(uuid.uuid4())
        restore_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('a',64),'{restore_command}','{book}','{page}',4,'inherited',true);"
        self.assertEqual(sql(restore_sql,self.database),page)
        self.assertEqual(detail(book,'b')['pages'][0]['title'],'Page 1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)

        book_resource_version=int(sql(
            f"SELECT version FROM account_platform.resources WHERE id='{book}';",
            self.database,
        ))
        standard_grant_command=str(uuid.uuid4())
        standard_grant=sql(
            f"SET ROLE {role}; SELECT app_internal.issue_resource_grant("
            f"repeat('a',64),'{standard_grant_command}','{book}','{space}','{b}',"
            f"'viewer',{book_resource_version},true);",
            self.database,
        )
        book_resource_version=int(sql(
            f"SELECT version FROM account_platform.resources WHERE id='{book}';",
            self.database,
        ))
        standard_revoke_command=str(uuid.uuid4())
        sql(
            f"SET ROLE {role}; SELECT app_internal.revoke_resource_grant("
            f"repeat('a',64),'{standard_revoke_command}','{book}','{standard_grant}',"
            f"{book_resource_version},true);",
            self.database,
        )

        def permission_history(target_book, token='a', limit=100, offset=0):
            output=sql(
                f"SET ROLE {role}; SELECT row_to_json(h) FROM "
                f"app_internal.read_photobook_permission_history("
                f"repeat('{token}',64),'{target_book}',{limit},{offset}) h;",
                self.database,
            )
            return json.loads(output) if output else None

        history_page=permission_history(book,limit=2,offset=0)
        self.assertGreater(history_page['total_count'],2)
        self.assertEqual(len(history_page['entries']),2)
        all_history=permission_history(book)['entries']
        self.assertTrue(any(item['action']=='permission.grant'
                            and item['granteeId']==b for item in all_history))
        self.assertTrue(any(item['action']=='permission.revoke'
                            and item['granteeId']==b for item in all_history))
        self.assertTrue(any(item['action']=='photobook.publish_grant'
                            and item['bookId']==book for item in all_history))
        self.assertTrue(any(item['action']=='photobook.publish_revoke'
                            and item['bookId']==book for item in all_history))
        self.assertTrue(any(item['action']=='photobook.page.access'
                            and item['pageId']==page for item in all_history))
        self.assertTrue(all('title' not in item and 'content' not in item
                            for item in all_history))
        empty_history=permission_history(second)
        self.assertEqual(empty_history['total_count'],0)
        self.assertEqual(empty_history['entries'],[])
        with self.assertRaises(subprocess.CalledProcessError):
            permission_history(book,token='b')

        history_restore_grant=str(uuid.uuid4())
        sql(
            f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) "
            f"VALUES ('{history_restore_grant}','{book}','{a}','{b}','{space}','viewer');",
            self.database,
        )
        sql(f"UPDATE photobooks.pages SET title='Draft changed' WHERE id='{page}';",self.database)
        self.assertEqual(detail(book,'b')['pages'][0]['title'],'Page 1')
        self.assertEqual(detail(book,'a')['pages'][0]['title'],'Draft changed')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"UPDATE photobooks.photobook_publications SET title='tampered' WHERE id='{publication}';",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{history_restore_grant}';",self.database)
        self.assertNotIn(book,{entry['id'] for entry in listing('b')})
        self.assertIsNone(detail(book,'b'))
        with self.assertRaises(subprocess.CalledProcessError):
            register(first_command,title='Different book')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM photobooks.photobooks;",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            register(str(uuid.uuid4()),title='  ')

        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{book}','{a}','{b}','{space}','editor');",self.database)
        shared_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        concurrent_commands=[str(uuid.uuid4()),str(uuid.uuid4())]
        def add_page_as(index,token):
            return sql(f"SET ROLE {role}; SELECT app_internal.create_photobook_page(repeat('{token}',64),'{concurrent_commands[index]}','{book}',{shared_version},NULL,NULL);",self.database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            concurrent_pages=list(pool.map(lambda args:add_page_as(*args),[(0,'a'),(1,'b')]))
        self.assertEqual(len(set(concurrent_pages)),2)
        self.assertEqual(sql(f"SELECT string_agg(page_order::text,',' ORDER BY page_order) FROM photobooks.pages WHERE book_id='{book}';",self.database),'1,2,3')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id IN ('{concurrent_commands[0]}','{concurrent_commands[1]}');",self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id IN ('{concurrent_commands[0]}','{concurrent_commands[1]}');",self.database),'2')
        self.assertEqual(add_page_as(0,'a'),concurrent_pages[0])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.create_photobook_page(repeat('a',64),'{concurrent_commands[0]}','{book}',{shared_version},'{page}',5);",self.database)

        page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        private_command=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_access_mode(repeat('a',64),'{private_command}','{book}','{page}',{page_version},'private',true);",self.database),page)
        page_version+=1
        page_editor_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{page_editor_grant}','{page}','{a}','{b}','{space}','editor');",self.database)
        canvas_edit_command=str(uuid.uuid4())
        canvas_edit_sql=f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text(repeat('b',64),'{canvas_edit_command}','{book}','{page}',{page_version},'{canvas_text_element}','Shared private caption',true);"
        self.assertEqual(sql(canvas_edit_sql,self.database),page)
        self.assertEqual(sql(canvas_edit_sql,self.database),page)
        page_version+=1
        self.assertEqual(sql(f"SELECT value->>'text' FROM photobooks.pages CROSS JOIN LATERAL jsonb_array_elements(content->'elements') AS item(value) WHERE photobooks.pages.id='{page}' AND value->>'id'='{canvas_text_element}';",self.database),'Shared private caption')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{canvas_edit_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{canvas_edit_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{canvas_edit_command}';",self.database),'1')
        typography_command=str(uuid.uuid4())
        typography_sql=f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_typography(repeat('b',64),'{typography_command}','{book}','{page}',{page_version},'{canvas_text_element}','Georgia',30,'#336699','center',true);"
        self.assertEqual(sql(typography_sql,self.database),page)
        self.assertEqual(sql(typography_sql,self.database),page)
        page_version+=1
        self.assertEqual(sql(f"SELECT concat_ws(':',value->'typography'->>'fontFamily',value->'typography'->>'fontSize',value->'typography'->>'color',value->'typography'->>'textAlign') FROM photobooks.pages CROSS JOIN LATERAL jsonb_array_elements(content->'elements') AS item(value) WHERE photobooks.pages.id='{page}' AND value->>'id'='{canvas_text_element}';",self.database),'Georgia:30:#336699:center')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{typography_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{typography_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{typography_command}';",self.database),'1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{page_editor_grant}';",self.database)
        revoked_edit_version=page_version
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',{revoked_edit_version},'{canvas_text_element}','Revoked private edit',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_typography(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',{revoked_edit_version},'{canvas_text_element}','Arial',20,'#FFFFFF','left',true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(revoked_edit_version))
        self.assertEqual(sql(f"SELECT value->>'text' FROM photobooks.pages CROSS JOIN LATERAL jsonb_array_elements(content->'elements') AS item(value) WHERE photobooks.pages.id='{page}' AND value->>'id'='{canvas_text_element}';",self.database),'Shared private caption')
        page_editor_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{page_editor_grant}','{page}','{a}','{b}','{space}','editor');",self.database)
        book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        duplicate_command=str(uuid.uuid4())
        duplicate_sql=f"SET ROLE {role}; SELECT app_internal.create_photobook_page(repeat('b',64),'{duplicate_command}','{book}',{book_version},'{page}',{page_version});"
        duplicate=sql(duplicate_sql,self.database)
        self.assertEqual(sql(duplicate_sql,self.database),duplicate)
        self.assertEqual(sql(f"SELECT access_mode FROM photobooks.pages WHERE id='{duplicate}';",self.database),'private')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{duplicate}' AND revoked_at IS NULL;",self.database),'0')
        original_element=sql(f"SELECT content->'elements'->0->>'id' FROM photobooks.pages WHERE id='{page}';",self.database)
        copied_element=sql(f"SELECT content->'elements'->0->>'id' FROM photobooks.pages WHERE id='{duplicate}';",self.database)
        self.assertNotEqual(original_element,copied_element)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{duplicate_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{duplicate_command}';",self.database),'1')
        self.assertNotIn(duplicate,{item['id'] for item in detail(book,'b')['pages']})
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.create_photobook_page(repeat('b',64),'{uuid.uuid4()}','{book}',{book_version},'{page}',{page_version-1});",self.database)

        original_order=json.loads(sql(f"SELECT json_agg(json_build_object('id',p.id,'version',p.version,'title',p.title,'content',p.content,'access_mode',p.access_mode) ORDER BY p.page_order)::text FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id WHERE p.book_id='{book}' AND r.deleted_at IS NULL;",self.database))
        reverse_order=[{'id':item['id'],'version':item['version']} for item in reversed(original_order)]
        order_json=json.dumps(reverse_order,separators=(',',':'))
        reorder_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.reorder_photobook_pages(repeat('b',64),'{uuid.uuid4()}','{book}',{reorder_version},'{order_json}'::jsonb);",self.database)
        editor_order=json.loads(sql(f"SELECT json_agg(json_build_object('id',p.id,'version',p.version) ORDER BY p.page_order)::text FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id WHERE p.book_id='{book}' AND r.deleted_at IS NULL AND (p.access_mode='inherited' OR EXISTS (SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id WHERE g.resource_id=p.id AND g.grantee_id='{b}' AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'));",self.database))
        hidden_page_order=int(sql(f"SELECT page_order FROM photobooks.pages WHERE id='{duplicate}';",self.database))
        editor_reorder_command=str(uuid.uuid4())
        editor_reorder_sql=f"SET ROLE {role}; SELECT app_internal.reorder_photobook_pages(repeat('b',64),'{editor_reorder_command}','{book}',{reorder_version},'{json.dumps(list(reversed(editor_order)),separators=(',',':'))}'::jsonb);"
        self.assertEqual(sql(editor_reorder_sql,self.database),'t')
        self.assertEqual([item['id'] for item in detail(book,'b')['pages']],[item['id'] for item in reversed(editor_order)])
        self.assertEqual(sql(f"SELECT page_order FROM photobooks.pages WHERE id='{duplicate}';",self.database),str(hidden_page_order))
        reorder_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        reorder_command=str(uuid.uuid4())
        reorder_sql=f"SET ROLE {role}; SELECT app_internal.reorder_photobook_pages(repeat('a',64),'{reorder_command}','{book}',{reorder_version},'{order_json}'::jsonb);"
        self.assertEqual(sql(reorder_sql,self.database),'t')
        self.assertEqual(sql(reorder_sql,self.database),'t')
        reordered=json.loads(sql(f"SELECT json_agg(json_build_object('id',p.id,'version',p.version,'title',p.title,'content',p.content,'access_mode',p.access_mode) ORDER BY p.page_order)::text FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id WHERE p.book_id='{book}' AND r.deleted_at IS NULL;",self.database))
        self.assertEqual([item['id'] for item in reordered],[item['id'] for item in reversed(original_order)])
        self.assertEqual(reordered,[item for item in reversed(original_order)])
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{reorder_command}';",self.database),'1')
        stale_command=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.reorder_photobook_pages(repeat('a',64),'{stale_command}','{book}',{reorder_version},'{order_json}'::jsonb);",self.database)
        restore_order=[{'id':item['id'],'version':item['version']} for item in original_order]
        current_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.reorder_photobook_pages(repeat('a',64),'{uuid.uuid4()}','{book}',{current_book_version},'{json.dumps(restore_order,separators=(',',':'))}'::jsonb);",self.database),'t')

        editor_add_command=str(uuid.uuid4())
        editor_add_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        editor_page=sql(f"SET ROLE {role}; SELECT app_internal.create_photobook_page(repeat('b',64),'{editor_add_command}','{book}',{editor_add_version},NULL,NULL);",self.database)
        editor_delete_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        editor_delete_command=str(uuid.uuid4())
        editor_delete_sql=f"SET ROLE {role}; SELECT app_internal.delete_photobook_page(repeat('b',64),'{editor_delete_command}','{book}','{editor_page}',{editor_delete_version},1,true);"
        self.assertEqual(sql(editor_delete_sql,self.database),editor_page)
        self.assertEqual(sql(f"SELECT app_internal.can_read_photobook_page(repeat('b',64),'{book}','{editor_page}');",self.database),'f')
        editor_restore_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        editor_restore_command=str(uuid.uuid4())
        editor_restore_sql=f"SET ROLE {role}; SELECT app_internal.restore_photobook_page(repeat('b',64),'{editor_restore_command}','{book}','{editor_page}',{editor_restore_version},2,true);"
        self.assertEqual(sql(editor_restore_sql,self.database),editor_page)
        self.assertEqual(sql(f"SELECT app_internal.can_read_photobook_page(repeat('b',64),'{book}','{editor_page}');",self.database),'t')

        before=json.loads(sql(f"SELECT row_to_json(p) FROM photobooks.pages p WHERE p.id='{duplicate}';",self.database))
        before_order=before['page_order']
        before_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_page(repeat('b',64),'{uuid.uuid4()}','{book}','{duplicate}',{before_book_version},{before['version']},true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_page(repeat('a',64),'{uuid.uuid4()}','{book}','{duplicate}',{before_book_version},{before['version']-1},true);",self.database)
        delete_command=str(uuid.uuid4())
        delete_sql=f"SET ROLE {role}; SELECT app_internal.delete_photobook_page(repeat('a',64),'{delete_command}','{book}','{duplicate}',{before_book_version},{before['version']},true);"
        self.assertEqual(sql(delete_sql,self.database),duplicate)
        self.assertEqual(sql(delete_sql,self.database),duplicate)
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{duplicate}';",self.database),'t')
        self.assertEqual(sql(f"SELECT app_internal.can_read_photobook_page(repeat('a',64),'{book}','{duplicate}');",self.database),'f')
        manager=json.loads(sql(f"SET ROLE {role}; SELECT row_to_json(s) FROM app_internal.photobook_page_manager_state(repeat('a',64),'{book}') s;",self.database))
        self.assertEqual(manager['deleted_pages'][0]['id'],duplicate)
        self.assertEqual(manager['deleted_pages'][0]['pageOrder'],before_order)
        active_order=json.loads(sql(f"SELECT json_agg(json_build_object('id',p.id,'version',p.version) ORDER BY p.page_order)::text FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id WHERE p.book_id='{book}' AND r.deleted_at IS NULL;",self.database))
        active_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.reorder_photobook_pages(repeat('a',64),'{uuid.uuid4()}','{book}',{active_version},'{json.dumps(list(reversed(active_order)),separators=(',',':'))}'::jsonb);",self.database),'t')
        self.assertEqual(sql(f"SELECT string_agg(page_order::text,',' ORDER BY page_order) FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id WHERE p.book_id='{book}' AND r.deleted_at IS NULL;",self.database),'1,2,3,4')
        deleted_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{duplicate}';",self.database))
        deleted_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        restore_command=str(uuid.uuid4())
        restore_sql=f"SET ROLE {role}; SELECT app_internal.restore_photobook_page(repeat('a',64),'{restore_command}','{book}','{duplicate}',{deleted_book_version},{deleted_version},true);"
        self.assertEqual(sql(restore_sql,self.database),duplicate)
        self.assertEqual(sql(restore_sql,self.database),duplicate)
        self.assertEqual(sql(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{duplicate}';",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*)||':'||count(*) FILTER (WHERE restored_at IS NOT NULL)::text FROM photobooks.page_recoveries WHERE page_id='{duplicate}';",self.database),'1:1')
        second_delete_command=str(uuid.uuid4())
        second_delete_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        second_delete_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{duplicate}';",self.database))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_page(repeat('a',64),'{second_delete_command}','{book}','{duplicate}',{second_delete_book_version},{second_delete_page_version},true);",self.database),duplicate)
        self.assertEqual(sql(f"SELECT count(*)||':'||count(*) FILTER (WHERE restored_at IS NOT NULL)::text||':'||count(*) FILTER (WHERE restored_at IS NULL)::text FROM photobooks.page_recoveries WHERE page_id='{duplicate}';",self.database),'2:1:1')
        active_recovery_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        active_recovery_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{duplicate}';",self.database))
        second_restore_command=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.restore_photobook_page(repeat('a',64),'{second_restore_command}','{book}','{duplicate}',{active_recovery_book_version},{active_recovery_page_version},true);",self.database),duplicate)
        self.assertEqual(sql(f"SELECT count(*)||':'||count(*) FILTER (WHERE restored_at IS NOT NULL)::text||':'||count(*) FILTER (WHERE restored_at IS NULL)::text FROM photobooks.page_recoveries WHERE page_id='{duplicate}';",self.database),'2:2:0')
        active_page_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        active_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{duplicate}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.restore_photobook_page(repeat('a',64),'{uuid.uuid4()}','{book}','{duplicate}',{active_page_book_version},{active_page_version},true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id IN ('{delete_command}','{restore_command}','{second_delete_command}','{second_restore_command}');",self.database),'4')
        restored=json.loads(sql(f"SELECT row_to_json(p) FROM photobooks.pages p WHERE p.id='{duplicate}';",self.database))
        self.assertEqual(restored['content'],before['content'])
        self.assertEqual(restored['access_mode'],before['access_mode'])
        self.assertEqual(restored['page_order'],before_order)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id IN ('{delete_command}','{restore_command}');",self.database),'2')

        last_page=detail(second,'a')['pages'][0]['id']
        only_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{second}';",self.database))
        only_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{last_page}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.delete_photobook_page(repeat('a',64),'{uuid.uuid4()}','{second}','{last_page}',{only_version},{only_page_version},true);",self.database)
        self.assertEqual(sql(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{last_page}';",self.database),'t')

        layout_element=str(uuid.uuid4())
        image_element=str(uuid.uuid4())
        image_media=str(uuid.uuid4())
        before_elements=[
            {'id':layout_element,'type':'text','text':'layout test'},
            {'id':image_element,'type':'image','mediaId':image_media,'variantId':None,'caption':'keep'},
        ]
        sql(f"UPDATE photobooks.pages SET content='{json.dumps({'elements':before_elements})}'::jsonb WHERE id='{page}';",self.database)
        layout_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        layout_command=str(uuid.uuid4())
        layout={'x':0.12,'y':0.23,'width':0.54,'height':0.32}
        layout_call=f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout(repeat('a',64),'{layout_command}','{book}','{page}',{layout_version},'{layout_element}','{json.dumps(layout)}'::jsonb,true);"
        self.assertEqual(sql(layout_call,self.database),page)
        self.assertEqual(sql(layout_call,self.database),page)
        after_elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(after_elements[0],{**before_elements[0],'layout':layout})
        self.assertEqual(after_elements[1],before_elements[1])
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{layout_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{layout_command}';",self.database),'1')
        transform_command=str(uuid.uuid4())
        transform_sql=f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform(repeat('a',64),'{transform_command}','{book}','{page}',{layout_version+1},'{layout_element}',-45,'front',true);"
        self.assertEqual(sql(transform_sql,self.database),page)
        self.assertEqual(sql(transform_sql,self.database),page)
        transformed_elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(transformed_elements[0],before_elements[1])
        self.assertEqual(transformed_elements[1],{**before_elements[0],'rotation':-45,'layout':layout})
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{transform_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{transform_command}';",self.database),'1')
        viewer_grant=str(uuid.uuid4())
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{page_editor_grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{viewer_grant}','{page}','{a}','{b}','{space}','viewer');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+2},'{image_element}','{{\"zoom\":2,\"x\":0,\"y\":0}}'::jsonb,true);",self.database)
        page_editor_grant=str(uuid.uuid4())
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{viewer_grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{page_editor_grant}','{page}','{a}','{b}','{space}','editor');",self.database)
        crop_command=str(uuid.uuid4())
        crop={'zoom':1.8,'x':-0.25,'y':0.4}
        crop_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('a',64),'{crop_command}','{book}','{page}',{layout_version+2},'{image_element}','{json.dumps(crop,separators=(',',':'))}'::jsonb,true);"
        self.assertEqual(sql(crop_sql,self.database),page)
        self.assertEqual(sql(crop_sql,self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('a',64),'{crop_command}','{book}','{page}',{layout_version+2},'{image_element}','{{\"zoom\":2,\"x\":0,\"y\":0}}'::jsonb,true);",self.database)
        cropped_elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(cropped_elements[0],{**before_elements[1],'crop':crop})
        self.assertEqual(cropped_elements[1],{**before_elements[0],'rotation':-45,'layout':layout})
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{crop_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{crop_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+3},'{image_element}','{{\"zoom\":4,\"x\":0,\"y\":0}}'::jsonb,true);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+3},'{image_element}',false,true,true);",self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+4},'{image_element}','{{\"zoom\":2,\"x\":0,\"y\":0}}'::jsonb,true);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+4},'{image_element}',false,false,true);",self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+4},'{image_element}','{{\"zoom\":2,\"x\":0,\"y\":0}}'::jsonb,true);",self.database)
        editor_crop_command=str(uuid.uuid4())
        editor_crop={'zoom':1.5,'x':0.3,'y':-0.2}
        editor_crop_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('b',64),'{editor_crop_command}','{book}','{page}',{layout_version+5},'{image_element}','{json.dumps(editor_crop,separators=(',',':'))}'::jsonb,true);"
        self.assertEqual(sql(editor_crop_sql,self.database),page)
        self.assertEqual(sql(editor_crop_sql,self.database),page)
        editor_cropped_elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(editor_cropped_elements[0],{**before_elements[1],'hidden':False,'locked':False,'crop':editor_crop})
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{editor_crop_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{editor_crop_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+1},'{layout_element}',10,'back',true);",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{page_editor_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+6},'{image_element}','{{\"zoom\":2,\"x\":0,\"y\":0}}'::jsonb,true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',{layout_version+6},'{layout_element}','{{\"x\":0.2,\"y\":0.3,\"width\":0.6,\"height\":0.4}}'::jsonb,true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(layout_version+6))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{layout_version},'{layout_element}','{{\"x\":0.1,\"y\":0.2,\"width\":0.5,\"height\":0.3}}'::jsonb,true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(layout_version+6))
        crop_publication_command=str(uuid.uuid4())
        crop_publication_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        crop_publication=sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{crop_publication_command}','{book}',{crop_publication_version},true);",self.database)
        published_crop_element=json.loads(sql(f"SELECT element.value FROM photobooks.photobook_publications publication CROSS JOIN LATERAL jsonb_array_elements(publication.pages) page(value) CROSS JOIN LATERAL jsonb_array_elements(page.value->'content'->'elements') element(value) WHERE publication.id='{crop_publication}' AND element.value->>'id'='{image_element}';",self.database))
        self.assertEqual(published_crop_element,{**before_elements[1],'hidden':False,'locked':False,'crop':editor_crop})
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{second}';",self.database),'published')
        published_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{last_page}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform(repeat('a',64),'{uuid.uuid4()}','{second}','{last_page}',{published_page_version},'{uuid.uuid4()}',15,'none',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop(repeat('a',64),'{uuid.uuid4()}','{second}','{last_page}',{published_page_version},'{uuid.uuid4()}','{{\"zoom\":2,\"x\":0,\"y\":0}}'::jsonb,true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{last_page}';",self.database),str(published_page_version))


    def test_m01_photobook_library_authorized_discovery_and_duplicate(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        editor='10000000-0000-4000-8000-000000000002'
        stranger=str(uuid.uuid4())
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{stranger}','active');",self.database)
        sql(f"INSERT INTO account_platform.profiles(user_id,display_name) VALUES ('{owner}','Library owner'),('{editor}','Library editor') ON CONFLICT (user_id) DO UPDATE SET display_name=EXCLUDED.display_name;",self.database)
        for actor,token in [(owner,'a'),(editor,'b'),(stranger,'c')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{editor}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{editor}',2);
        COMMIT;""",self.database)
        source=sql(f"SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Discovery source','authorized description','landscape');",self.database)
        unprofiled_source=sql(f"SELECT app_internal.register_photobook(repeat('c',64),'{uuid.uuid4()}','Unprofiled owner source',NULL,'portrait');",self.database)
        first_page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{source}' ORDER BY page_order LIMIT 1;",self.database)
        sql(f"SELECT app_internal.create_photobook_page(repeat('a',64),'{uuid.uuid4()}','{source}',1,NULL,NULL);",self.database)
        editor_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{editor_grant}','{source}','{owner}','{editor}','{space}','editor');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Authorized media','image/jpeg','media','{uuid.uuid4()}',8,repeat('e',64));",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{media}','{owner}','{editor}','{space}','viewer');",self.database)
        element_id=str(uuid.uuid4())
        inaccessible_media=sql(f"SELECT app_internal.register_media(repeat('c',64),'{uuid.uuid4()}','Private media','image/jpeg','media','{uuid.uuid4()}',8,repeat('f',64));",self.database)
        text_element_id=str(uuid.uuid4())
        image_layout={"x":0.13,"y":0.21,"width":0.41,"height":0.36,"rotation":7}
        text_layout={"x":0.62,"y":0.18,"width":0.29,"height":0.24,"rotation":0}
        sql(f"UPDATE photobooks.pages SET title='Cover',content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{element_id}','type','image','mediaId','{media}','variantId',NULL,'layout','{json.dumps(image_layout)}'::jsonb),jsonb_build_object('id','{text_element_id}','type','text','text','Shared story','layout','{json.dumps(text_layout)}'::jsonb))) WHERE id='{first_page}';",self.database)
        version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{source}';",self.database))

        role='photobook_duplicate_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.list_photobook_library(text),app_internal.duplicate_photobook(text,uuid,uuid,bigint) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def duplicate(token,command,expected):
            return sql(f"SET ROLE {role}; SELECT app_internal.duplicate_photobook(repeat('{token}',64),'{command}','{source}',{expected});",self.database)
        owner_library=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(book)),'[]'::json) FROM app_internal.list_photobook_library(repeat('a',64)) book;",self.database))
        editor_library=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(book)),'[]'::json) FROM app_internal.list_photobook_library(repeat('b',64)) book;",self.database))
        stranger_library=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(book)),'[]'::json) FROM app_internal.list_photobook_library(repeat('c',64)) book;",self.database))
        owner_entry=next(item for item in owner_library if item['id']==source)
        editor_entry=next(item for item in editor_library if item['id']==source)
        self.assertEqual((owner_entry['owner_display_name'],owner_entry['readable_page_count'],owner_entry['can_duplicate']),('Library owner',2,True))
        self.assertEqual((editor_entry['owner_display_name'],editor_entry['readable_page_count'],editor_entry['can_duplicate']),('Library owner',2,True))
        self.assertNotIn(source,{item['id'] for item in stranger_library})
        stranger_entry=next(item for item in stranger_library if item['id']==unprofiled_source)
        self.assertEqual(stranger_entry['owner_display_name'],'Người dùng OurSpace')

        failed_command=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements}}',content->'elements'||jsonb_build_array(jsonb_build_object('id','{uuid.uuid4()}','type','image','mediaId','{inaccessible_media}','variantId',NULL))) WHERE id='{first_page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            duplicate('b',failed_command,version)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobooks WHERE owner_id='{editor}' AND title LIKE 'Discovery source%';",self.database),'0')
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements}}',(SELECT jsonb_agg(element ORDER BY ord) FROM jsonb_array_elements(content->'elements') WITH ORDINALITY item(element,ord) WHERE element->>'mediaId' IS DISTINCT FROM '{inaccessible_media}')) WHERE id='{first_page}';",self.database)
        editor_copy=duplicate('b',failed_command,version)
        self.assertEqual(duplicate('b',failed_command,version),editor_copy)
        editor_pages=json.loads(sql(f"SELECT json_agg(json_build_object('id',id,'title',title,'content',content,'access_mode',access_mode) ORDER BY page_order) FROM photobooks.pages WHERE book_id='{editor_copy}';",self.database))
        self.assertEqual(len(editor_pages),2)
        self.assertNotEqual(editor_pages[0]['id'],first_page)
        copied_element=editor_pages[0]['content']['elements'][0]
        self.assertEqual(copied_element['mediaId'],media)
        self.assertNotEqual(copied_element['id'],element_id)
        self.assertEqual(copied_element['layout'],image_layout)
        copied_text=editor_pages[0]['content']['elements'][1]
        self.assertEqual(copied_text['text'],'Shared story')
        self.assertNotEqual(copied_text['id'],text_element_id)
        self.assertEqual(copied_text['layout'],text_layout)
        self.assertEqual(editor_pages[0]['access_mode'],'inherited')
        self.assertEqual(sql(f"SELECT owner_id||':'||status||':'||orientation FROM photobooks.photobooks WHERE id='{editor_copy}';",self.database),f'{editor}:draft:landscape')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{editor_copy}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications WHERE book_id='{editor_copy}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{editor_pages[0]['id']}' AND media_id='{media}' AND placement_id='{copied_element['id']}' AND revoked_at IS NULL;",self.database),'1')
        owner_copy_command=str(uuid.uuid4())
        owner_copy=duplicate('a',owner_copy_command,version)
        self.assertEqual(duplicate('a',owner_copy_command,version),owner_copy)
        with self.assertRaises(subprocess.CalledProcessError):
            duplicate('c',str(uuid.uuid4()),version)
        with self.assertRaises(subprocess.CalledProcessError):
            duplicate('a',str(uuid.uuid4()),version-1)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{editor_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            duplicate('b',failed_command,version)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobooks WHERE owner_id='{editor}' AND title LIKE 'Discovery source%';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobooks WHERE owner_id='{owner}' AND title LIKE 'Discovery source%';",self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE action='photobook.duplicate' AND actor_id IN ('{owner}','{editor}');",self.database),'2')

    def test_m01_photobook_archive_trash_and_restore_lifecycle(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        outsider='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(outsider,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{outsider}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{outsider}',2);
        COMMIT;""",self.database)
        role='photobook_lifecycle_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),app_internal.place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,boolean),app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),app_internal.set_photobook_archive(text,uuid,uuid,bigint,text,boolean),app_internal.trash_photobook(text,uuid,uuid,bigint,boolean),app_internal.restore_trashed_item(text,uuid,uuid),app_internal.list_photobook_library(text),app_internal.purge_trashed_item(text,uuid,uuid),app_internal.purge_expired_trashed_items(text),app_internal.list_trashed_items(text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def call(token, function, args):
            quoted=', '.join(args)
            optional_args=f', {quoted}' if quoted else ''
            return sql(f"SET ROLE {role}; SELECT app_internal.{function}(repeat('{token}',64){optional_args});",self.database)
        book=call('a','register_photobook',[f"'{uuid.uuid4()}'","'Lifecycle fixture'","NULL","'portrait'"])
        with self.assertRaises(subprocess.CalledProcessError):
            call('b','set_photobook_archive',[f"'{uuid.uuid4()}'",f"'{book}'",'1',"'archive'",'true'])
        with self.assertRaises(subprocess.CalledProcessError):
            call('a','set_photobook_archive',[f"'{uuid.uuid4()}'",f"'{book}'",'2',"'archive'",'true'])
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'draft')
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        snapshot=str(uuid.uuid4())
        diary_entry=str(uuid.uuid4())
        sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{diary_entry}','M01','diary_entry','{owner}');
        INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body) VALUES ('{diary_entry}','{owner}','2026-01-01','Source Diary','Synthetic source entry');
        INSERT INTO photobooks.diary_snapshot_provenance(id,page_id,source_entry_id,source_title,source_event_date,source_version,snapshot_by)
        VALUES ('{snapshot}','{page}','{diary_entry}','Snapshot fixture','2026-01-01',1,'{owner}');""",self.database)
        media=call('a','register_media',[f"'{uuid.uuid4()}'","'Lifecycle source media'","'image/jpeg'","'media'",f"'{uuid.uuid4()}'",'8',f"'{ 'a'*64 }'"])
        media_element=str(uuid.uuid4())
        call('a','place_photobook_page_media',[f"'{uuid.uuid4()}'",f"'{book}'",f"'{page}'",'1',f"'{media_element}'",f"'{media}'",'NULL','true'])
        publish_command=str(uuid.uuid4())
        publication=call('a','publish_photobook',[f"'{publish_command}'",f"'{book}'",'2','true'])
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'published')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications WHERE id='{publication}' AND book_id='{book}';",self.database),'1')
        archive_command=str(uuid.uuid4())
        self.assertEqual(call('a','set_photobook_archive',[f"'{archive_command}'",f"'{book}'",'3',"'archive'",'true']),book)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'archived')
        owner_library=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(b)),'[]'::json) FROM app_internal.list_photobook_library(repeat('a',64)) b;",self.database))
        outsider_library=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(b)),'[]'::json) FROM app_internal.list_photobook_library(repeat('b',64)) b;",self.database))
        archived_entry=next(entry for entry in owner_library if entry['id']==book)
        self.assertEqual(archived_entry['status'],'archived')
        self.assertTrue(archived_entry['can_manage_lifecycle'])
        self.assertNotIn(book,{entry['id'] for entry in outsider_library})
        self.assertEqual(call('a','set_photobook_archive',[f"'{archive_command}'",f"'{book}'",'3',"'archive'",'true']),book)
        with self.assertRaises(subprocess.CalledProcessError):
            call('a','set_photobook_archive',[f"'{archive_command}'",f"'{book}'",'3',"'restore'",'true'])
        restore_archive_command=str(uuid.uuid4())
        self.assertEqual(call('a','set_photobook_archive',[f"'{restore_archive_command}'",f"'{book}'",'4',"'restore'",'true']),book)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'published')
        sql(f"""INSERT INTO photobooks.page_recoveries(page_id,book_id,original_page_order,deleted_by)
        VALUES ('{page}','{book}',1,'{owner}');
        INSERT INTO app_internal.photobook_template_recoveries(book_id,page_id,applied_by,prior_content,applied_page_version)
        VALUES ('{book}','{page}','{owner}','{{}}'::jsonb,1);
        INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
        VALUES ('{uuid.uuid4()}','{book}','{owner}','{outsider}','{space}','viewer'),
        ('{uuid.uuid4()}','{page}','{owner}','{outsider}','{space}','editor');
        INSERT INTO account_platform.resource_links(source_id,target_id,relation) VALUES ('{book}','{page}','contains');""",self.database)

        trash_command=str(uuid.uuid4())
        item=call('a','trash_photobook',[f"'{trash_command}'",f"'{book}'",'5','true'])
        self.assertEqual(call('a','trash_photobook',[f"'{trash_command}'",f"'{book}'",'5','true']),item)
        with self.assertRaises(subprocess.CalledProcessError):
            call('a','trash_photobook',[f"'{trash_command}'",f"'{book}'",'6','true'])
        self.assertEqual(sql(f"SELECT source_module||':'||source_type||':'||state FROM account_platform.trashed_items WHERE id='{item}';",self.database),'M01:photobook:trashed')
        self.assertEqual(sql(f"SELECT expires_at-trashed_at=interval '30 days' FROM account_platform.trashed_items WHERE id='{item}';",self.database),'t')
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'trashed')
        with self.assertRaises(subprocess.CalledProcessError):
            call('a','purge_trashed_item',[f"'{uuid.uuid4()}'",f"'{item}'"])
        self.assertEqual(call('a','purge_expired_trashed_items',[]),'0')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{item}';",self.database),'trashed')
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'trashed')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{book}';",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE id='{page}' AND book_id='{book}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot}' AND page_id='{page}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications WHERE id='{publication}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND consumer_resource_id='{page}' AND placement_id='{media_element}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            call('b','restore_trashed_item',[f"'{uuid.uuid4()}'",f"'{item}'"])
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{item}';",self.database),'trashed')
        restore_command=str(uuid.uuid4())
        self.assertEqual(call('a','restore_trashed_item',[f"'{restore_command}'",f"'{item}'"]),item)
        self.assertEqual(call('a','restore_trashed_item',[f"'{restore_command}'",f"'{item}'"]),item)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'published')
        self.assertEqual(sql(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{book}';",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE id='{page}' AND book_id='{book}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot}' AND page_id='{page}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications WHERE id='{publication}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND consumer_resource_id='{page}' AND placement_id='{media_element}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')

        self.assertEqual(call('a','set_photobook_archive',[f"'{uuid.uuid4()}'",f"'{book}'",'7',"'archive'",'true']),book)
        archived_trash=call('a','trash_photobook',[f"'{uuid.uuid4()}'",f"'{book}'",'8','true'])
        self.assertEqual(call('a','restore_trashed_item',[f"'{uuid.uuid4()}'",f"'{archived_trash}'"]),archived_trash)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'archived')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot}' AND page_id='{page}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND consumer_resource_id='{page}' AND placement_id='{media_element}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')

        next_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        expired_item=call('a','trash_photobook',[f"'{uuid.uuid4()}'",f"'{book}'",str(next_version),'true'])
        sql(f"UPDATE account_platform.trashed_items SET expires_at=now()-interval '1 second' WHERE id='{expired_item}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            call('a','restore_trashed_item',[f"'{uuid.uuid4()}'",f"'{expired_item}'"])
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{expired_item}';",self.database),'trashed')
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'trashed')
        purge_command=str(uuid.uuid4())
        self.assertEqual(call('a','purge_trashed_item',[f"'{purge_command}'",f"'{expired_item}'"]),expired_item)
        self.assertEqual(call('a','purge_trashed_item',[f"'{purge_command}'",f"'{expired_item}'"]),expired_item)
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{expired_item}';",self.database),'purged')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobooks WHERE id='{book}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE id='{page}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_entries WHERE id='{diary_entry}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_publications WHERE id='{publication}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.page_recoveries WHERE book_id='{book}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.photobook_template_recoveries WHERE book_id='{book}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id=ANY(ARRAY['{book}','{page}']::uuid[]);",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_links WHERE source_id='{book}' OR target_id='{book}' OR source_id='{page}' OR target_id='{page}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resources WHERE id='{book}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND consumer_resource_id='{page}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')

        blocked_book=call('a','register_photobook',[f"'{uuid.uuid4()}'","'Purge waits for binary cleanup'","NULL","'portrait'"])
        blocked_resource=str(uuid.uuid4())
        sql(f"INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ('{blocked_resource}','{blocked_book}','document','ourspace-test','{uuid.uuid4()}',4,repeat('a',64));",self.database)
        blocked_item=call('a','trash_photobook',[f"'{uuid.uuid4()}'",f"'{blocked_book}'",'1','true'])
        sql(f"UPDATE account_platform.trashed_items SET expires_at=now()-interval '1 second' WHERE id='{blocked_item}';",self.database)
        self.assertEqual(call('a','purge_expired_trashed_items',[]),'0')
        blocked_listing=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_trashed_items(repeat('a',64)) t;",self.database))
        self.assertIn(blocked_item,{entry['id'] for entry in blocked_listing})
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{blocked_item}';",self.database),'trashed')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobooks WHERE id='{blocked_book}';",self.database),'1')
        sql(f"DELETE FROM app_internal.binary_objects WHERE id='{blocked_resource}';",self.database)
        self.assertEqual(call('a','purge_expired_trashed_items',[]),'1')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{blocked_item}';",self.database),'purged')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobooks WHERE id='{blocked_book}';",self.database),'0')

        draft=call('a','register_photobook',[f"'{uuid.uuid4()}'","'Draft archive fixture'","NULL","'portrait'"])
        self.assertEqual(call('a','set_photobook_archive',[f"'{uuid.uuid4()}'",f"'{draft}'",'1',"'archive'",'true']),draft)
        self.assertEqual(call('a','set_photobook_archive',[f"'{uuid.uuid4()}'",f"'{draft}'",'2',"'restore'",'true']),draft)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{draft}';",self.database),'draft')
    def test_m01_diary_photobook_snapshot_is_independent_and_owner_scoped(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_snapshot_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.register_photobook(text,uuid,text,text,text),app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean),app_internal.read_diary_entry(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2024-05-06','Private source title','Original story');",self.database)
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Snapshot destination',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        command=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{command}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],false);",self.database)
        denied=sql(f"SET ROLE {role}; SELECT id FROM app_internal.read_diary_entry(repeat('b',64),'{entry}');",self.database)
        self.assertEqual(denied,'')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('b',64),'{uuid.uuid4()}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database)
        partner_entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('b',64),'{uuid.uuid4()}','2024-05-07','Partner source','Partner story');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('b',64),'{uuid.uuid4()}','{partner_entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(page_version))
        snapshot=sql(f"SET ROLE {role}; SELECT snapshot_id::text||'|'||page_version FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{command}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database)
        snapshot_id,updated_page_version=snapshot.split('|')
        self.assertEqual(updated_page_version,str(page_version+1))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}' AND action='diary.snapshot.create';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot_id}' AND source_entry_id='{entry}';",self.database),'1')
        original=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(len(original),1)
        self.assertIn('Private source title',original[0]['text'])
        self.assertIn('Original story',original[0]['text'])
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements,0,text}}',to_jsonb((content->'elements'->0->>'text')||E'\\nEdited in Page')) WHERE id='{page}';",self.database)
        self.assertEqual(sql(f"SELECT body FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'Original story')
        edited_snapshot=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertIn('Edited in Page',edited_snapshot[0]['text'])
        sql(f"UPDATE photobooks.diary_entries SET body='Changed after snapshot',version=version+1 WHERE id='{entry}'; UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{entry}'; DELETE FROM photobooks.diary_entries WHERE id='{entry}';",self.database)
        self.assertEqual(json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database)),edited_snapshot)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot_id}' AND source_entry_id IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT snapshot_id::text||'|'||page_version FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{command}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database),f"{snapshot_id}|{updated_page_version}")
    def test_m01_diary_snapshot_rejects_media_unreadable_to_page_audience(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_snapshot_acl_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.register_photobook(text,uuid,text,text,text),app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),app_internal.attach_diary_media(text,uuid,uuid,bigint,uuid,uuid),app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2026-06-18','Private memory','Diary image');",self.database)
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Shared destination',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        media=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Private image','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        usage=sql(f"SET ROLE {role}; SELECT usage_id FROM app_internal.attach_diary_media(repeat('a',64),'{uuid.uuid4()}','{entry}',1,'{media}',NULL);",self.database)
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{book}','{owner}','{partner}','{space}','viewer');
COMMIT;""",self.database)
        page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        denied_command=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{denied_command}','{entry}',2,'{book}','{page}',{page_version},ARRAY['{usage}']::uuid[],true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(page_version))
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') element WHERE p.id='{page}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND revoked_at IS NULL;",self.database),'0')
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{media}','{owner}','{partner}','{space}','viewer');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'t')
        accepted=sql(f"SET ROLE {role}; SELECT snapshot_id FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{uuid.uuid4()}','{entry}',2,'{book}','{page}',{page_version},ARRAY['{usage}']::uuid[],true);",self.database)
        self.assertTrue(accepted)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'t')
        self.check_confirmed_diary_snapshot(entry, book, page, media, usage, owner, partner, space)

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

    def test_m01_editor_cannot_publish_after_disconnect(self):
        migrate(database=self.database); seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        UPDATE account_platform.accounts SET state='active';
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
        COMMIT;""",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='photobook_disconnect_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),app_internal.set_photobook_publish_grant(text,uuid,uuid,uuid,boolean,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Disconnect publish probe',NULL,'portrait');",self.database)
        editor_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{editor_grant}','{book}','{a}','{b}','{space}','editor');",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_publish_grant(repeat('a',64),'{uuid.uuid4()}','{book}','{b}',true,1,true);",self.database),'t')
        self.assertTrue(sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('b',64),'{uuid.uuid4()}','{book}',2,true);",self.database))
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('b',64),'{uuid.uuid4()}','{book}',3,true);",self.database)
        current_disconnect_book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_publish_grant(repeat('a',64),'{uuid.uuid4()}','{book}','{b}',false,{current_disconnect_book_version},true);",self.database)
        private_book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Owner private book',NULL,'portrait');",self.database)
        self.assertTrue(sql(f"SET ROLE {role}; SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{private_book}',1,true);",self.database))
    def test_m01_photobook_page_media_atomic_usage_link_and_explicit_share(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        outsider=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active');",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{outsider}',repeat('d',64),now()+interval '1 hour');",self.database)
        role='photobook_page_media_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),app_internal.share_media(text,uuid,uuid,uuid,uuid,text,bigint,boolean),app_internal.place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,boolean),app_internal.unlink_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,boolean),app_internal.revoke_media_usage_link_by_consumer(text,uuid,uuid,text,uuid,uuid,boolean),app_internal.read_photobook(text,uuid),app_internal.read_media_usage_links(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Usage link book',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        editor_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{editor_grant}','{book}','{owner}','{partner}','{space}','editor');",self.database)
        media=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Private image','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        element=str(uuid.uuid4())
        command=str(uuid.uuid4())
        expected=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        place=f"SET ROLE {role}; SELECT app_internal.place_photobook_page_media(repeat('a',64),'{command}','{book}','{page}',{expected},'{element}','{media}',NULL,true);"
        # An inherited/shared Page cannot silently expose a private source to its Editor.
        with self.assertRaises(subprocess.CalledProcessError): sql(place,self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE id='{page}' AND content->'elements' @> '[{{\"id\":\"{element}\",\"type\":\"image\"}}]'::jsonb;",self.database),'0')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'f')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.place_photobook_page_media(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',{expected},'{uuid.uuid4()}','{media}',NULL,true);",self.database)
        media_version=int(sql(f"SELECT version FROM account_platform.resources WHERE id='{media}';",self.database))
        share_command=str(uuid.uuid4())
        share=f"SET ROLE {role}; SELECT app_internal.share_media(repeat('a',64),'{share_command}','{media}','{partner}','{space}','share_existing',{media_version},true);"
        self.assertEqual(sql(share,self.database),media)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.place_photobook_page_media(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{expected},'{uuid.uuid4()}','{media}','{uuid.uuid4()}',true);",self.database)
        self.assertEqual(sql(place,self.database),page)
        self.assertEqual(sql(place,self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database),'1')
        elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(elements,[{'id':element,'type':'image','mediaId':media,'variantId':None}])
        usage=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(u)),'[]'::json) FROM app_internal.read_media_usage_links(repeat('a',64),'{media}') u;",self.database))
        self.assertEqual(len(usage),1)
        self.assertEqual(usage[0]['consumer_resource_id'],page)
        self.assertEqual(usage[0]['placement_id'],element)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.place_photobook_page_media(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{expected},'{uuid.uuid4()}','{media}',NULL,true);",self.database)
        second_media=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Other image','image/jpeg','media','{uuid.uuid4()}',3,repeat('b',64));",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.place_photobook_page_media(repeat('a',64),'{command}','{book}','{page}',{expected},'{element}','{second_media}',NULL,true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{second_media}';",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_photobook(repeat('b',64),'{book}');",self.database),'1')

        second_element=str(uuid.uuid4())
        second_command=str(uuid.uuid4())
        current_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.place_photobook_page_media(repeat('a',64),'{second_command}','{book}','{page}',{current_page_version},'{second_element}','{media}',NULL,true);",self.database),page)
        unauthorized_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.unlink_photobook_page_media(repeat('d',64),'{uuid.uuid4()}','{book}','{page}',{unauthorized_version},'{element}',true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND revoked_at IS NULL;",self.database),'2')
        remove_command=str(uuid.uuid4())
        remove_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        before_remove=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        remove_sql=f"SET ROLE {role}; SELECT app_internal.unlink_photobook_page_media(repeat('a',64),'{remove_command}','{book}','{page}',{remove_version},'{element}',true);"
        self.assertEqual(sql(remove_sql,self.database),page)
        self.assertEqual(sql(remove_sql,self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND placement_id='{element}' AND revoked_at IS NOT NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND placement_id='{second_element}' AND revoked_at IS NULL;",self.database),'1')
        remaining=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual([item['id'] for item in remaining],[second_element])
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.unlink_photobook_page_media(repeat('a',64),'{remove_command}','{book}','{page}',{remove_version},'{second_element}',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.unlink_photobook_page_media(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{remove_version},'{second_element}',true);",self.database)

        # Undo must restore the exact image at its old ordinal, with one new
        # usage. A revoked reader grant must block recovery, even for Owner.
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text), app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean,uuid,text) TO {role};",self.database)
        recovery_version=remove_version+1
        lease_hash=hashlib.sha256(secrets.token_bytes(32)).hexdigest()
        self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease(repeat('a',64),'{book}','{page}','{element}','{lease_hash}');",self.database),'true')
        undo_command=str(uuid.uuid4())
        undo_sql=f"SET ROLE {role}; SELECT app_internal.restore_photobook_canvas_element(repeat('a',64),'{undo_command}','{book}','{page}',{recovery_version},'{remove_command}',true,'{element}','{lease_hash}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(undo_sql.replace("repeat('a',64)", "repeat('b',64)"),self.database)
        revoked=sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{media}' AND grantee_id='{partner}' AND revoked_at IS NULL RETURNING id;",self.database)
        self.assertTrue(revoked)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(undo_sql,self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(recovery_version))
        usage_count=f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND placement_id='{element}' AND media_id='{media}' AND revoked_at IS NULL;"
        self.assertEqual(sql(usage_count,self.database),'0')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'f')
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{media}','{owner}','{partner}','{space}','viewer');",self.database)
        self.assertEqual(sql(undo_sql,self.database),page)
        self.assertEqual(sql(undo_sql,self.database),page)
        self.assertEqual(sql(usage_count,self.database),'1')
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(recovery_version+1))
        self.assertEqual(json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database)),before_remove)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.photobook_canvas_element_recovery WHERE delete_command_id='{remove_command}';",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.unlink_photobook_page_media(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{recovery_version+1},'{element}',true);",self.database),page)
        self.assertEqual(sql(usage_count,self.database),'0')

        # Book Editors cannot write a private Page until the Page Editor grant is current.
        sql(f"UPDATE photobooks.pages SET access_mode='private' WHERE id='{page}';",self.database)
        private_page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.unlink_photobook_page_media(repeat('b',64),'{uuid.uuid4()}','{book}','{page}',{private_page_version},'{second_element}',true);",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{page}','{owner}','{partner}','{space}','editor');",self.database)
        # A current private-Page Editor can remove the placement after its source is trashed.
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        trashed_remove_command=str(uuid.uuid4())
        trashed_remove_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.unlink_photobook_page_media(repeat('b',64),'{trashed_remove_command}','{book}','{page}',{trashed_remove_version},'{second_element}',true);",self.database),page)
        # The first placement was unlinked, restored once and unlinked again.
        # The other was removed once after the source was trashed.
        revoked_counts=json.loads(sql(f"""
          SELECT jsonb_object_agg(placement_id, removed) FROM (
            SELECT placement_id, count(*) AS removed FROM media_library.media_usage_links
            WHERE consumer_resource_id='{page}' AND revoked_at IS NOT NULL
            GROUP BY placement_id
          ) history;
        """,self.database))
        self.assertEqual(revoked_counts,{element:2,second_element:1})
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND revoked_at IS NULL;",self.database),'0')
        self.assertEqual(json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database)),[])
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id IN ('{remove_command}','{trashed_remove_command}');",self.database),'2')

    def test_m01_private_page_media_requires_explicit_share_or_copy(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='photobook_explicit_media_share_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),app_internal.place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,boolean),app_internal.share_and_place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,text,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Explicit media book',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{book}','{owner}','{partner}','{space}','editor');",self.database)
        media_existing=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Explicit original','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        media_copy_source=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Copy source','image/jpeg','media','{uuid.uuid4()}',3,repeat('b',64));",self.database)
        element_existing=str(uuid.uuid4())
        command_existing=str(uuid.uuid4())
        initial_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.place_photobook_page_media(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',{initial_version},'{element_existing}','{media_existing}',NULL,true);",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media_existing}');",self.database),'f')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{media_existing}' AND grantee_id='{partner}' AND revoked_at IS NULL;",self.database),'0')
        existing_sql=f"SET ROLE {role}; SELECT app_internal.share_and_place_photobook_page_media(repeat('a',64),'{command_existing}','{book}','{page}',{initial_version},'{element_existing}','{media_existing}',NULL,'share_existing',true);"
        self.assertEqual(sql(existing_sql,self.database),page)
        self.assertEqual(sql(existing_sql,self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE actor_id='{owner}' AND command_id='{command_existing}' AND module='M01' AND action='photobook.page.media.share_and_place';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.share_and_place_photobook_page_media(repeat('a',64),'{command_existing}','{book}','{page}',{initial_version},'{element_existing}','{media_existing}',NULL,'shared_copy',true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media_existing}' AND placement_id='{element_existing}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_copy_sources WHERE source_media_id='{media_existing}';",self.database),'0')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media_existing}');",self.database),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media_existing}' AND placement_id='{element_existing}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_copy_sources WHERE source_media_id='{media_existing}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media_existing}' AND purpose='original';",self.database),'1')

        copy_element=str(uuid.uuid4())
        copy_command=str(uuid.uuid4())
        current_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        copy_sql=f"SET ROLE {role}; SELECT app_internal.share_and_place_photobook_page_media(repeat('a',64),'{copy_command}','{book}','{page}',{current_version},'{copy_element}','{media_copy_source}',NULL,'shared_copy',true);"
        self.assertEqual(sql(copy_sql,self.database),page)
        self.assertEqual(sql(copy_sql,self.database),page)
        copy_id=sql(f"SELECT result_ref FROM app_internal.command_receipts WHERE actor_id='{owner}' AND command_id=md5('M01:photobook-page-media-share:v1:shared_copy:{copy_command}')::uuid AND module='M02' AND action='media.share';",self.database)
        self.assertNotEqual(copy_id,media_copy_source)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media_copy_source}');",self.database),'f')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{copy_id}');",self.database),'t')
        self.assertEqual(sql(f"SELECT source_media_id FROM media_library.media_copy_sources WHERE copy_id='{copy_id}';",self.database),media_copy_source)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{copy_id}' AND placement_id='{copy_element}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_copy_sources WHERE source_media_id='{media_copy_source}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media_copy_source}' AND purpose='original';",self.database),'1')
        page_elements=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(page_elements,[{'id':element_existing,'type':'image','mediaId':media_existing,'variantId':None},{'id':copy_element,'type':'image','mediaId':copy_id,'variantId':None}])

        stale_media=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Stale source','image/jpeg','media','{uuid.uuid4()}',3,repeat('d',64));",self.database)
        stale_command=str(uuid.uuid4())
        stale_element=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.share_and_place_photobook_page_media(repeat('a',64),'{stale_command}','{book}','{page}',{initial_version},'{stale_element}','{stale_media}',NULL,'share_existing',true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{stale_media}' AND grantee_id='{partner}' AND revoked_at IS NULL;",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{stale_media}' AND revoked_at IS NULL;",self.database),'0')
    def test_m01_reorder_supports_more_than_1000_pages(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='photobook_reorder_large_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.reorder_photobook_pages(text,uuid,uuid,bigint,jsonb) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Large reorder probe',NULL,'portrait');",self.database)
        sql(f"""WITH generated AS MATERIALIZED (
          SELECT gen_random_uuid() AS id FROM generate_series(1,1000)
        ), inserted AS (
          INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
          SELECT id,'M01','page','{owner}','standard' FROM generated RETURNING id
        )
        INSERT INTO photobooks.pages(id,book_id,owner_id,page_order,title)
        SELECT id,'{book}','{owner}',row_number() OVER (ORDER BY id)+1,'Page'
        FROM inserted;""",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages WHERE book_id='{book}';",self.database),'1001')
        before=json.loads(sql(f"SELECT json_agg(id ORDER BY page_order)::text FROM photobooks.pages WHERE book_id='{book}';",self.database))
        book_version=int(sql(f"SELECT version FROM photobooks.photobooks WHERE id='{book}';",self.database))
        command=str(uuid.uuid4())
        input_order=sql(f"SELECT jsonb_agg(jsonb_build_object('id',id,'version',version) ORDER BY page_order DESC)::text FROM photobooks.pages WHERE book_id='{book}';",self.database)
        reorder_statement=f"""SET ROLE {role};
          SELECT app_internal.reorder_photobook_pages(repeat('a',64),'{command}','{book}',{book_version},'{input_order}'::jsonb);"""
        try:
            result=sql(reorder_statement,self.database)
        except subprocess.CalledProcessError as error:
            self.fail(error.stderr or str(error))
        self.assertEqual(result,'t')
        after=json.loads(sql(f"SELECT json_agg(id ORDER BY page_order)::text FROM photobooks.pages WHERE book_id='{book}';",self.database))
        self.assertEqual(after,list(reversed(before)))
        self.assertEqual(sql(f"SELECT min(page_order)||':'||max(page_order)||':'||count(*) FROM photobooks.pages WHERE book_id='{book}';",self.database),'1:1001:1001')
    def test_m02_album_manual_position_and_ordered_page(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for account,token in [(owner,'a'),('10000000-0000-4000-8000-000000000002','b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Ordered album',NULL);",self.database)
        media=[str(uuid.uuid4()) for _ in range(5)]
        timestamps=['2024-01-03 00:00:00+00','2024-01-01 00:00:00+00','2024-01-02 00:00:00+00','2024-01-04 00:00:00+00','2024-01-05 00:00:00+00']
        for item,created in zip(media,timestamps):
            sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{item}','M02','media','{owner}');
            INSERT INTO media_library.media(id,title,mime_type,uploaded_by,created_at) VALUES ('{item}','Synthetic {item[:8]}','image/png','{owner}','{created}');
            INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,byte_size,sha256) VALUES ('{uuid.uuid4()}','{item}','original','ourspace-private',3,repeat('a',64));""",self.database)
        for item in [media[2],media[0],media[1]]:
            sql(f"SELECT app_internal.add_media_to_album(repeat('a',64),'{uuid.uuid4()}','{album}','{item}');",self.database)
        role='album_order_'+uuid.uuid4().hex
        function='app_internal.search_media_album_page(text,text,text,boolean,text,uuid,date,date,date,date,text,uuid,timestamptz,uuid)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {function} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def page(token='a',album_id=album,before_time='NULL',before_id='NULL'):
            query=f"""SET ROLE {role};
            SELECT coalesce(json_agg(p.id ORDER BY p.ordinality),'[]'::json)
            FROM app_internal.search_media_album_page(repeat('{token}',64),NULL,NULL,false,NULL,NULL,NULL,NULL,NULL,NULL,'UTC',{f"'{album_id}'" if album_id else 'NULL'},{before_time},{before_id}) WITH ORDINALITY AS p
            WHERE p.ordinality<=51;"""
            return json.loads(sql(query,self.database))
        self.assertEqual(page(),[media[2],media[0],media[1]])
        cursor_time="'2024-01-03 00:00:00+00'"
        self.assertEqual(page(before_time=cursor_time,before_id=f"'{media[0]}'"),[media[1]],f"manual media IDs were {media}")
        self.assertEqual(page(token='b'),[])
        self.assertEqual(sql(f"SELECT string_agg(position::text,',' ORDER BY position) FROM media_library.album_items WHERE album_id='{album}';",self.database),'1,2,3')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album}';",self.database),'3')
        sql(f"UPDATE media_library.album_items SET position=position+100,added_at='2024-02-01 00:00:00+00' WHERE album_id='{album}';",self.database)
        sql(f"WITH ranked AS (SELECT media_id,album_id,row_number() OVER (PARTITION BY album_id ORDER BY added_at,media_id)::integer position FROM media_library.album_items) UPDATE media_library.album_items ma SET position=ranked.position FROM ranked WHERE ma.media_id=ranked.media_id AND ma.album_id=ranked.album_id;",self.database)
        backfill_order=sorted(media[:3])
        self.assertEqual(page(),backfill_order)
        commands=[str(uuid.uuid4()) for _ in range(2)]
        def concurrent_add(index):
            return sql(f"SELECT app_internal.add_media_to_album(repeat('a',64),'{commands[index]}','{album}','{media[index+3]}');",self.database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(concurrent_add,range(2))),['t','t'])
        self.assertEqual(sql(f"SELECT string_agg(position::text,',' ORDER BY position) FROM media_library.album_items WHERE album_id='{album}';",self.database),'1,2,3,4,5')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id=ANY(ARRAY{media}::uuid[]);",self.database),'5')
        manual_order=json.loads(sql(f"SELECT json_agg(media_id ORDER BY position) FROM media_library.album_items WHERE album_id='{album}';",self.database))
        self.assertEqual(page(),manual_order)
        self.assertEqual(page(album_id=None),[media[4],media[3],media[0],media[2],media[1]])
    def test_m02_album_reorder_preserves_unreadable_slots_and_retries(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for account,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
        COMMIT;""",self.database)
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Private members stay hidden',NULL);",self.database)
        media=[str(uuid.uuid4()) for _ in range(5)]
        for item in media:
            sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{item}','M02','media','{owner}');
            INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ('{item}','Synthetic {item[:8]}','image/png','{owner}');
            INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,byte_size,sha256) VALUES ('{uuid.uuid4()}','{item}','original','ourspace-private',3,repeat('a',64));""",self.database)
        for item in media[:4]:
            sql(f"SELECT app_internal.add_media_to_album(repeat('a',64),'{uuid.uuid4()}','{album}','{item}');",self.database)
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
        VALUES ('{uuid.uuid4()}','{album}','{owner}','{partner}','{space}','editor'),
        ('{uuid.uuid4()}','{media[1]}','{owner}','{partner}','{space}','viewer'),
        ('{uuid.uuid4()}','{media[3]}','{owner}','{partner}','{space}','viewer');""",self.database)
        role='album_reorder_'+uuid.uuid4().hex
        reorder='app_internal.reorder_album_media(text,uuid,uuid,bigint,uuid[])'
        page_function='app_internal.search_media_album_page(text,text,text,boolean,text,uuid,date,date,date,date,text,uuid,timestamptz,uuid)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {reorder},{page_function} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def page(token='b'):
            query=f"""SET ROLE {role};
            SELECT coalesce(json_agg(p.id ORDER BY p.ordinality),'[]'::json)
            FROM app_internal.search_media_album_page(repeat('{token}',64),NULL,NULL,false,NULL,NULL,NULL,NULL,NULL,NULL,'UTC','{album}',NULL,NULL) WITH ORDINALITY AS p;"""
            return json.loads(sql(query,self.database))
        self.assertEqual(page(),[media[1],media[3]])
        command=str(uuid.uuid4())
        def reorder_order(ids,version=5,cmd=command,token='b'):
            joined=','.join(f"'{item}'" for item in ids)
            return sql(f"SET ROLE {role}; SELECT app_internal.reorder_album_media(repeat('{token}',64),'{cmd}','{album}',{version},ARRAY[{joined}]::uuid[]);",self.database)
        self.assertEqual(reorder_order([media[3],media[1]]),album)
        self.assertEqual(page(),[media[3],media[1]])
        positions=json.loads(sql(f"SELECT json_agg(json_build_object('id',media_id,'position',position) ORDER BY position) FROM media_library.album_items WHERE album_id='{album}';",self.database))
        self.assertEqual(positions,[{'id':media[0],'position':1},{'id':media[3],'position':2},{'id':media[2],'position':3},{'id':media[1],'position':4}])
        self.assertEqual(reorder_order([media[3],media[1]]),album)
        self.assertEqual(sql(f"SELECT version FROM media_library.albums WHERE id='{album}';",self.database),'6')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            reorder_order([media[1],media[3]])
        with self.assertRaises(subprocess.CalledProcessError):
            reorder_order([media[3]],version=6,cmd=str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError):
            reorder_order([media[3],media[3]],version=6,cmd=str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError):
            reorder_order(media[:4],version=6,cmd=str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError):
            reorder_order([media[3],media[1]],version=5,cmd=str(uuid.uuid4()))
        self.assertEqual(page(),[media[3],media[1]])
        add_command=str(uuid.uuid4())
        def concurrent_reorder():
            try:
                reorder_order([media[1],media[3]],version=6,cmd=str(uuid.uuid4()))
                return 'reordered'
            except subprocess.CalledProcessError:
                return 'stale'
        def concurrent_add():
            return sql(f"SELECT app_internal.add_media_to_album(repeat('a',64),'{add_command}','{album}','{media[4]}');",self.database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            reorder_result,add_result=pool.submit(concurrent_reorder),pool.submit(concurrent_add)
            self.assertIn(reorder_result.result(),['reordered','stale'])
            self.assertEqual(add_result.result(),'t')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album}';",self.database),'5')
        self.assertEqual(sql(f"SELECT count(DISTINCT position) FROM media_library.album_items WHERE album_id='{album}';",self.database),'5')
        hidden_positions=json.loads(sql(f"SELECT json_agg(json_build_object('id',media_id,'position',position) ORDER BY media_id) FROM media_library.album_items WHERE album_id='{album}' AND media_id IN ('{media[0]}','{media[2]}');",self.database))
        self.assertEqual(hidden_positions,[{'id':min(media[0],media[2]),'position':1 if media[0]<media[2] else 3},{'id':max(media[0],media[2]),'position':3 if media[0]<media[2] else 1}])
    def setUp(self):
        self.database = 'ourspace_test_' + uuid.uuid4().hex
        sql(f'CREATE DATABASE {self.database};')

    def test_m05_anniversary_source_date_acl_and_date_only_counter(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        command=str(uuid.uuid4())
        created=sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Together','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Together','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database),created)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Changed','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database)
        own=json.loads(sql(f"SELECT json_build_object('id',id,'original_date',original_date,'zone',reference_timezone,'yearly',yearly,'policy',feb_29_policy,'mode',counter_mode,'elapsed',days_elapsed,'local_today',local_today)::text FROM app_internal.list_anniversaries(repeat('a',64));",self.database))
        self.assertEqual(own['id'],created)
        self.assertEqual(own['original_date'],'2024-02-29')
        self.assertEqual(own['zone'],'Pacific/Kiritimati')
        self.assertTrue(own['yearly'])
        self.assertEqual(own['policy'],'mar_1')
        self.assertEqual(own['mode'],'ordinal')
        self.assertEqual(own['elapsed'],max(0,(date.fromisoformat(own['local_today'])-date(2024,2,29)).days))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_anniversaries(repeat('b',64));",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.anniversaries WHERE id='{created}' AND original_date='2024-02-29';",self.database),'1')
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{other}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{other}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{created}','{owner}','{other}','{space}','viewer');
COMMIT;""",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_anniversaries(repeat('b',64));",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{uuid.uuid4()}','{created}',1,'2024-03-01');",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}' AND action='anniversary.register';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}' AND event_type='anniversary.registered';",self.database),'1')
        edit_command=str(uuid.uuid4())
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{created}','{owner}','{other}','{space}','editor');",self.database)
        edited=sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{edit_command}','{created}',1,'2024-03-01');",self.database)
        self.assertEqual(edited,'2')
        self.assertEqual(sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{edit_command}','{created}',1,'2024-03-01');",self.database),'2')
        self.assertEqual(sql(f"SELECT original_date::text||':'||version::text FROM couple_calendar.anniversaries WHERE id='{created}';",self.database),'2024-03-01:2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{edit_command}' AND action='anniversary.update_original_date';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{edit_command}' AND event_type='anniversary.original_date_updated';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.update_anniversary_original_date(repeat('a',64),'{uuid.uuid4()}','{created}',1,'2024-03-02');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{uuid.uuid4()}','{created}',2,'2024-03-02');",self.database),'3')
        replay=f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{edit_command}','{created}',1,'2024-03-01');"
        self.assertEqual(sql(replay,self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{edit_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{edit_command}';",self.database),'1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{created}' AND revoked_at IS NULL;",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(replay,self.database)
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES (gen_random_uuid(),'{created}','{owner}','{other}','{space}','editor');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{owner}');""",self.database)
        for state in ('disconnecting','frozen'):
            if state=='frozen':
                sql(f"UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
            with self.assertRaises(subprocess.CalledProcessError):
                sql(replay,self.database)
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{uuid.uuid4()}','{created}',3,'2024-03-03');",self.database)
        self.assertEqual(sql(f"SELECT version FROM couple_calendar.anniversaries WHERE id='{created}';",self.database),'3')
        future=sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}','Later','relationship',current_date+30,'UTC',false,'feb_28','elapsed');",self.database)
        self.assertEqual(sql(f"SELECT days_elapsed FROM app_internal.list_anniversaries(repeat('a',64)) WHERE id='{future}' AND NOT yearly AND counter_mode='elapsed';",self.database),'0')
        # Both operations see an initially valid session but must wait for its revocation.
        with ThreadPoolExecutor(max_workers=3) as pool:
            holder=pool.submit(sql,"""BEGIN;
                UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('a',64);
                SELECT pg_sleep(3); COMMIT;""",self.database)
            for _ in range(25):
                if sql("SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND wait_event='PgSleep';",self.database)=='1':
                    break
                time.sleep(0.05)
            else:
                self.fail("did not observe the pending session revocation")
            pending=[
                pool.submit(sql,f"SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}','Late','relationship',current_date,'UTC',false,'feb_28','elapsed');",self.database),
                pool.submit(sql,f"SELECT app_internal.update_anniversary_original_date(repeat('a',64),'{uuid.uuid4()}','{created}',3,'2024-03-04');",self.database),
            ]
            holder.result()
            for result in pending:
                with self.assertRaises(subprocess.CalledProcessError) as denied:
                    result.result()
                self.assertIn('denied',denied.exception.stderr)
        self.assertEqual(sql(f"SELECT version FROM couple_calendar.anniversaries WHERE id='{created}';",self.database),'3')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}','Invalid','relationship','2025-02-29','UTC',true,'feb_28','elapsed');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.register_anniversary(repeat('b',64),'{uuid.uuid4()}','Invalid','relationship','2024-02-29','Not/A_Timezone',true,'feb_28','elapsed');",self.database)


    def test_m01_yjs_collaboration_websocket_durability_and_revocation(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        editor='10000000-0000-4000-8000-000000000002'
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        raw_tokens=[base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip('=') for _ in range(2)]
        unauthorized=str(uuid.uuid4())
        unauthorized_token=base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip('=')
        raw_tokens.append(unauthorized_token)
        token_hashes=[hashlib.sha256(token.encode()).hexdigest() for token in raw_tokens]
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('a',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{editor}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{editor}',2);
        COMMIT;""",self.database)
        for account,token_hash in zip([owner,editor],token_hashes):
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}','{token_hash}',now()+interval '1 hour');",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{unauthorized}','active'); INSERT INTO account_platform.profiles(user_id,display_name) VALUES ('{unauthorized}','Unauthorized test account'); INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{unauthorized}','{token_hashes[2]}',now()+interval '1 hour');",self.database)
        book=sql(f"SELECT app_internal.register_photobook('{token_hashes[0]}','{uuid.uuid4()}','Realtime POC',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        baseline_sticker=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{baseline_sticker}','type','sticker','emoji','🌙'))) WHERE id='{page}';",self.database)
        grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{book}','{owner}','{editor}','{space}','editor');",self.database)
        access=sql(f"SELECT can_read::text||':'||can_write::text FROM app_internal.photobook_collaboration_access('{token_hashes[1]}','{book}','{page}');",self.database)
        self.assertEqual(access,'true:true')
        viewer_book=sql(f"SELECT app_internal.register_photobook('{token_hashes[0]}','{uuid.uuid4()}','Realtime Viewer POC',NULL,'portrait');",self.database)
        viewer_page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{viewer_book}' ORDER BY page_order LIMIT 1;",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{viewer_book}','{owner}','{editor}','{space}','viewer');",self.database)
        viewer_access=sql(f"SELECT can_read::text||':'||can_write::text FROM app_internal.photobook_collaboration_access('{token_hashes[1]}','{viewer_book}','{viewer_page}');",self.database)
        self.assertEqual(viewer_access,'true:false')
        denied_ticket_hash=hashlib.sha256(secrets.token_bytes(32)).hexdigest()
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.issue_photobook_collaboration_ticket('{token_hashes[1]}','{viewer_book}','{viewer_page}','{denied_ticket_hash}');",self.database)
        owner_ticket=base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip('=')
        ticket_expiry=sql(f"SELECT app_internal.issue_photobook_collaboration_ticket('{token_hashes[0]}','{book}','{page}','{hashlib.sha256(owner_ticket.encode()).hexdigest()}') > clock_timestamp();",self.database)
        self.assertEqual(ticket_expiry,'t')
        ticket_scope=sql(f"SELECT session_hash||':'||can_read::text||':'||can_write::text FROM app_internal.resolve_photobook_collaboration_ticket('{hashlib.sha256(owner_ticket.encode()).hexdigest()}','{book}','{page}');",self.database)
        self.assertEqual(ticket_scope,f"{token_hashes[0]}:true:true")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.resolve_photobook_collaboration_ticket('{hashlib.sha256(owner_ticket.encode()).hexdigest()}','{viewer_book}','{viewer_page}');",self.database),'0')
        collaboration_text_element=sql(f"SELECT text_element_id FROM app_internal.read_photobook_collaboration_document('{token_hashes[0]}','{book}','{page}');",self.database)
        freeform_text_element=str(uuid.uuid4())
        self.assertEqual(sql(f"SELECT app_internal.add_photobook_page_text_element('{token_hashes[0]}','{uuid.uuid4()}','{book}','{page}',1,'{freeform_text_element}','Freeform layer added after collaboration opened',true);",self.database),page)
        commenter_book=sql(f"SELECT app_internal.register_photobook('{token_hashes[0]}','{uuid.uuid4()}','Realtime Commenter POC',NULL,'portrait');",self.database)
        commenter_page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{commenter_book}' ORDER BY page_order LIMIT 1;",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{commenter_book}','{owner}','{editor}','{space}','commenter');",self.database)
        commenter_access=sql(f"SELECT can_read::text||':'||can_write::text FROM app_internal.photobook_collaboration_access('{token_hashes[1]}','{commenter_book}','{commenter_page}');",self.database)
        self.assertEqual(commenter_access,'true:false')
        password=(ROOT/'.local/db-password').read_text(encoding='utf-8').strip()
        from urllib.parse import quote
        database_url=f"postgresql://ourspace_owner:{quote(password,safe='')}@127.0.0.1:55432/{self.database}"
        env={**__import__('os').environ,'DATABASE_URL':database_url,'BOOK_ID':book,'PAGE_ID':page,'OWNER_TOKEN':raw_tokens[0],'EDITOR_TOKEN':raw_tokens[1],'COLLABORATION_TEXT_ELEMENT_ID':collaboration_text_element,'VIEWER_BOOK_ID':viewer_book,'VIEWER_PAGE_ID':viewer_page,'COMMENTER_BOOK_ID':commenter_book,'COMMENTER_PAGE_ID':commenter_page,'UNAUTHORIZED_TOKEN':unauthorized_token}
        try:
            result=subprocess.run(['node',str(ROOT/'scripts/photobook_collaboration_probe.mjs')],cwd=ROOT,env=env,text=True,capture_output=True,timeout=30)
        except subprocess.TimeoutExpired as error:
            self.fail('The WebSocket probe exceeded 30 seconds. stdout='+str(error.stdout)+' stderr='+str(error.stderr))
        self.assertEqual(result.returncode,0,'The real two-provider WebSocket collaboration probe failed: '+result.stderr[-4000:])
        measured=json.loads(result.stdout.strip().splitlines()[-1])
        self.assertEqual(measured['result'],'passed')
        self.assertTrue(measured['viewerDenied'])
        self.assertTrue(measured['commenterDenied'])
        self.assertTrue(measured['unauthorizedDenied'])
        self.assertTrue(measured['reconnectRestored'])
        self.assertTrue(measured['revokedWriteBlocked'])
        self.assertTrue(measured['staleGenerationBlocked'])
        self.assertLessEqual(measured['propagationMs'],2000)
        sql(f"SELECT app_internal.publish_photobook('{token_hashes[0]}','{uuid.uuid4()}','{viewer_book}',1,true);",self.database)
        published_write=sql(f"SELECT can_write::text FROM app_internal.photobook_collaboration_access('{token_hashes[0]}','{viewer_book}','{viewer_page}');",self.database)
        self.assertEqual(published_write,'false')
        print('M01 realtime POC:',json.dumps(measured,sort_keys=True))
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_collaboration_updates WHERE book_id='{book}' AND page_id='{page}';",self.database),'0')
        self.assertEqual(sql(f"SELECT jsonb_array_length(updates) FROM photobooks.photobook_collaboration_archives WHERE page_id='{page}' AND generation=1;",self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{page}' AND action='photobook.collaboration.update';",self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{page}' AND event_type='photobook.collaboration.updated';",self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') element(value) WHERE p.id='{page}' AND ((value->>'id'='{collaboration_text_element}' AND value->>'role'='body' AND value->>'text' IS NOT NULL AND value->>'text'<>'Freeform layer added after collaboration opened') OR (value->>'id'='{freeform_text_element}' AND value->>'role'='canvas' AND value->>'text'='Freeform layer added after collaboration opened'));",self.database),'2')


    def test_m01_migrations_accept_lf_transport_and_checksum_replay(self):
        from migrate_db import migration_sql

        # Binary stdin reproduces Linux LF transport on Windows hosts too.
        statement = migration_sql(ROOT / 'db/migrations').encode('utf-8')
        command = [
            'docker', 'compose', '-f', str(ROOT / 'compose.yaml'),
            'exec', '-T', 'db', 'psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1',
            '-U', 'ourspace_owner', '-d', self.database,
        ]
        for _ in range(2):
            subprocess.run(command, input=statement, check=True, capture_output=True)
        seed(self.database)
        self.assertEqual(sql(
            "SELECT count(*) FROM app_migrations.history WHERE name IN "
            "('0243_m01_fence_canvas_element_recovery.sql',"
            "'0255_m01_element_lease_wall_clock_expiry.sql');",
            self.database,
        ), '2')
        self.assertEqual(sql(
            "SELECT to_regclass('photobooks.pages') IS NOT NULL;",
            self.database,
        ), 't')
    def test_m01_element_lease_rechecks_session_expiry_after_lock_wait(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        admin_session=str(uuid.uuid4())
        admin_hash=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
        sql(f"UPDATE account_platform.accounts SET state='active'; INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{admin_session}','{owner}','{admin_hash}',clock_timestamp()+interval '1 hour');",self.database)
        book=sql(f"SELECT app_internal.register_photobook('{admin_hash}','{uuid.uuid4()}','Lease expiry contention',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        element=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{element}','type','text','text','Expiry regression'))) WHERE id='{page}';",self.database)

        def wait_for_backend(application,event):
            for _ in range(20):
                if sql(f"SELECT count(*) FROM pg_stat_activity WHERE datname='{self.database}' AND application_name='{application}' AND wait_event='{event}';",self.database)=='1':
                    return
            self.fail(f"Lease expiry probe did not reach {event}: {application}")

        for operation in ('acquire','renew','release'):
            with self.subTest(operation=operation):
                sql(f"DELETE FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}';",self.database)
                session=str(uuid.uuid4())
                token_hash=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
                lease_hash=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{session}','{owner}','{token_hash}',clock_timestamp()+interval '1 hour');",self.database)
                arguments=f"'{token_hash}','{book}','{page}','{element}','{lease_hash}'"
                if operation!='acquire':
                    self.assertEqual(sql(f"SELECT acquired FROM app_internal.acquire_photobook_element_edit_lease({arguments});",self.database),'t')
                before=sql(f"SELECT expires_at::text FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{element}';",self.database)
                suffix=uuid.uuid4().hex[:10]
                holder_name='m01_expiry_holder_'+suffix
                waiter_name='m01_expiry_waiter_'+suffix
                lock=f"hashtextextended('m01:element-lease:{page}:{element}',0)"
                with ThreadPoolExecutor(max_workers=2) as workers:
                    holder=workers.submit(sql,f"SET application_name='{holder_name}'; BEGIN; SELECT pg_advisory_xact_lock({lock}); SELECT pg_sleep(10); COMMIT;",self.database)
                    wait_for_backend(holder_name,'PgSleep')
                    projection='acquired FROM' if operation=='acquire' else ''
                    waiter=workers.submit(sql,f"SET application_name='{waiter_name}'; SELECT {projection} app_internal.{operation}_photobook_element_edit_lease({arguments});",self.database)
                    wait_for_backend(waiter_name,'advisory')
                    # Expiry occurs after the waiting statement began, but before its lock is released.
                    sql(f"UPDATE account_platform.sessions SET expires_at=clock_timestamp()+interval '1 second' WHERE id='{session}';",self.database)
                    holder.result(timeout=20)
                    self.assertEqual(sql(f"SELECT expires_at<clock_timestamp() FROM account_platform.sessions WHERE id='{session}';",self.database),'t')
                    with self.assertRaises(subprocess.CalledProcessError):
                        waiter.result(timeout=10)
                after=sql(f"SELECT expires_at::text FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{element}';",self.database)
                self.assertEqual(after,before)
    def test_m01_photobook_element_edit_leases_are_exclusive_and_authorized(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        editor='10000000-0000-4000-8000-000000000002'
        outsider=str(uuid.uuid4())
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        session_ids=[str(uuid.uuid4()) for _ in range(4)]
        session_hashes=['a'*64,'b'*64,'c'*64,'e'*64]
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active'); INSERT INTO account_platform.profiles(user_id,display_name) VALUES ('{outsider}','Lease test outsider');",self.database)
        sql(f"""BEGIN;
        INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
        UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{editor}',accepted_at=clock_timestamp() WHERE id='{invitation}';
        UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
        INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
        INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{editor}',2);
        COMMIT;""",self.database)
        for account,session_id,token_hash in zip([owner,editor,outsider,owner],session_ids,session_hashes):
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{session_id}','{account}','{token_hash}',now()+interval '1 hour');",self.database)
        book=sql(f"SELECT app_internal.register_photobook('{session_hashes[0]}','{uuid.uuid4()}','Exclusive drag lease',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        elements=[str(uuid.uuid4()) for _ in range(5)]
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{elements[0]}','type','image','locked',false),jsonb_build_object('id','{elements[1]}','type','text','role','canvas','text','Initial canvas text','locked',false),jsonb_build_object('id','{elements[2]}','type','image','locked',false),jsonb_build_object('id','{elements[3]}','type','sticker','locked',false),jsonb_build_object('id','{elements[4]}','type','shape','locked',false))) WHERE id='{page}';",self.database)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{book}','{owner}','{editor}','{space}','editor');",self.database)
        role='photobook_element_lease_probe_'+uuid.uuid4().hex
        functions="app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.renew_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.release_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.update_photobook_page_element_layout(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean,text),app_internal.set_photobook_page_image_crop(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean,text),app_internal.update_photobook_page_element_transform(text,uuid,uuid,uuid,bigint,uuid,numeric,text,boolean,text),app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean,text),app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean,text)"
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        raw_lease_tokens=[secrets.token_urlsafe(32) for _ in range(4)]
        lease_hashes=[hashlib.sha256(token.encode()).hexdigest() for token in raw_lease_tokens]
        def acquire(session_hash,element_id,lease_hash):
            return sql(f"SET ROLE {role}; SELECT CASE WHEN acquired THEN 't' ELSE 'f' END FROM app_internal.acquire_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element_id}','{lease_hash}');",self.database)
        self.assertEqual(acquire(session_hashes[0],elements[3],lease_hashes[2]),'t')
        self.assertEqual(acquire(session_hashes[0],elements[4],lease_hashes[3]),'t')
        gate=Barrier(2)
        def contend(session_hash,element_id,lease_hash):
            gate.wait(timeout=10)
            return acquire(session_hash,element_id,lease_hash)
        with ThreadPoolExecutor(max_workers=2) as workers:
            attempts=[
                workers.submit(contend,session_hashes[0],elements[0],lease_hashes[0]),
                workers.submit(contend,session_hashes[1],elements[0],lease_hashes[1]),
            ]
            results=[attempt.result(timeout=30) for attempt in attempts]
        self.assertCountEqual(results,['t','f'])
        winner_index=results.index('t')
        loser_index=1-winner_index
        winner_session=session_hashes[winner_index]
        loser_session=session_hashes[loser_index]
        winner_lease=lease_hashes[winner_index]
        loser_lease=lease_hashes[loser_index]
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.update_photobook_page_element_layout(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.update_photobook_page_element_layout(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean,text)','EXECUTE');",self.database),'t')
        layout_command=str(uuid.uuid4())
        page_version=sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        fenced_layout=f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout('{{session}}','{layout_command}','{book}','{page}',{page_version},'{elements[0]}','{{\"x\":0.1,\"y\":0.2,\"width\":0.5,\"height\":0.3}}'::jsonb,true,'{{lease}}');"
        def fenced(session,lease):
            return fenced_layout.replace('{session}',session).replace('{lease}',lease)
        def fresh_fenced(session,lease):
            return fenced(session,lease).replace(layout_command,str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError):
            sql(fenced(winner_session,loser_lease),self.database)
        self.assertEqual(sql(fenced(winner_session,winner_lease),self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{elements[0]}';",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout('{winner_session}','{uuid.uuid4()}','{book}','{page}',{page_version},'{elements[0]}','{{\"x\":0.1,\"y\":0.2,\"width\":0.5,\"height\":0.3}}'::jsonb,true);",self.database)
        self.assertEqual(acquire(loser_session,elements[0],loser_lease),'t')
        self.assertEqual(acquire(winner_session,elements[0],loser_lease),'f')
        self.assertEqual(acquire(loser_session,elements[1],loser_lease),'t')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease('{loser_session}','{book}','{page}','{elements[1]}','{loser_lease}')::text;",self.database),'true')
        self.assertEqual(acquire(session_hashes[3],elements[0],lease_hashes[3]),'f')
        self.assertEqual(acquire(session_hashes[3],elements[2],lease_hashes[3]),'t')
        sql(f"UPDATE account_platform.sessions SET expires_at=clock_timestamp()-interval '1 second' WHERE id='{session_ids[3]}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.renew_photobook_element_edit_lease('{session_hashes[3]}','{book}','{page}','{elements[2]}','{lease_hashes[3]}');",self.database)
        sql(f"UPDATE photobooks.photobook_element_edit_leases SET expires_at=clock_timestamp()-interval '1 second' WHERE page_id='{page}' AND element_id='{elements[2]}';",self.database)
        self.assertEqual(sql(f"SELECT has_table_privilege('{role}','photobooks.photobook_element_edit_leases','SELECT') OR has_table_privilege('{role}','photobooks.photobook_element_edit_leases','INSERT') OR has_table_privilege('{role}','photobooks.photobook_element_edit_leases','UPDATE') OR has_table_privilege('{role}','photobooks.photobook_element_edit_leases','DELETE');",self.database),'f')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM photobooks.photobook_element_edit_leases;",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE lease_token_hash IN ('{raw_lease_tokens[0]}','{raw_lease_tokens[1]}','{raw_lease_tokens[2]}','{raw_lease_tokens[3]}');",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease('{loser_session}','{book}','{page}','{elements[0]}','{loser_lease}')::text;",self.database),'true')
        self.assertEqual(sql(fenced(winner_session,winner_lease),self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_layout('{winner_session}','{uuid.uuid4()}','{book}','{page}',{page_version},'{elements[0]}','{{\"x\":0.1,\"y\":0.2,\"width\":0.5,\"height\":0.3}}'::jsonb,true,'{winner_lease}');",self.database)
        self.assertEqual(acquire(loser_session,elements[0],loser_lease),'t')
        sql(f"DELETE FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{elements[0]}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(fresh_fenced(loser_session,loser_lease),self.database)
        self.assertEqual(acquire(winner_session,elements[0],winner_lease),'t')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.renew_photobook_element_edit_lease('{winner_session}','{book}','{page}','{elements[0]}','{winner_lease}')::text;",self.database),'true')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.renew_photobook_element_edit_lease('{winner_session}','{book}','{page}','{elements[0]}','{loser_lease}')::text;",self.database),'false')
        sql(f"UPDATE photobooks.pages SET access_mode='private' WHERE id='{page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            acquire(session_hashes[1],elements[2],lease_hashes[1])
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{page}','{owner}','{editor}','{space}','editor');",self.database)
        self.assertEqual(acquire(session_hashes[1],elements[2],lease_hashes[1]),'t')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id='{session_ids[winner_index]}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(fresh_fenced(winner_session,winner_lease),self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.renew_photobook_element_edit_lease('{winner_session}','{book}','{page}','{elements[0]}','{winner_lease}');",self.database)
        sql(f"UPDATE photobooks.photobook_element_edit_leases SET expires_at=clock_timestamp()-interval '1 second' WHERE page_id='{page}' AND element_id='{elements[0]}';",self.database)
        other_authorized_index=1-winner_index
        self.assertEqual(acquire(session_hashes[other_authorized_index],elements[0],lease_hashes[other_authorized_index]),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            acquire(session_hashes[2],elements[2],lease_hashes[2])
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.set_photobook_page_image_crop(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.set_photobook_page_image_crop(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean,text)','EXECUTE');",self.database),'t')
        sql(f"UPDATE photobooks.pages SET access_mode='inherited' WHERE id='{page}';",self.database)
        sql(f"UPDATE photobooks.photobook_element_edit_leases SET expires_at=clock_timestamp()-interval '1 second' WHERE page_id='{page}' AND element_id='{elements[0]}';",self.database)
        crop_token=secrets.token_urlsafe(32)
        crop_hash=hashlib.sha256(crop_token.encode()).hexdigest()
        crop_session=session_hashes[other_authorized_index]
        self.assertEqual(acquire(crop_session,elements[0],crop_hash),'t')
        crop_command=str(uuid.uuid4())
        crop_version=sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        crop_sql=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_image_crop('{crop_session}','{crop_command}','{book}','{page}',{crop_version},'{elements[0]}','{{\"zoom\":2,\"x\":0.1,\"y\":-0.1}}'::jsonb,true,'{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(crop_sql.replace('{lease}','0'*64),self.database)
        self.assertEqual(sql(crop_sql.replace('{lease}',crop_hash),self.database),page)
        self.assertEqual(sql(crop_sql.replace('{lease}','1'*64),self.database),page)
        self.assertEqual(sql(f"SELECT content->'elements'->0->'crop'->>'zoom' FROM photobooks.pages WHERE id='{page}';",self.database),'2')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.update_photobook_page_element_transform(text,uuid,uuid,uuid,bigint,uuid,numeric,text,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.update_photobook_page_element_transform(text,uuid,uuid,uuid,bigint,uuid,numeric,text,boolean,text)','EXECUTE');",self.database),'t')
        transform_command=str(uuid.uuid4())
        transform_version=sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        transform_sql=f"SET ROLE {role}; SELECT app_internal.update_photobook_page_element_transform('{crop_session}','{transform_command}','{book}','{page}',{transform_version},'{elements[0]}',15,'none',true,'{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(transform_sql.replace('{lease}','0'*64),self.database)
        self.assertEqual(sql(transform_sql.replace('{lease}',crop_hash),self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{elements[0]}';",self.database),'0')
        self.assertEqual(sql(transform_sql.replace('{lease}','1'*64),self.database),page)
        self.assertEqual(sql(f"SELECT (content->'elements'->0->>'rotation')::numeric FROM photobooks.pages WHERE id='{page}';",self.database),'15')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean,text)','EXECUTE');",self.database),'t')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean,text)','EXECUTE');",self.database),'t')
        text_token=secrets.token_urlsafe(32)
        text_hash=hashlib.sha256(text_token.encode()).hexdigest()
        self.assertEqual(acquire(crop_session,elements[1],text_hash),'t')
        text_command=str(uuid.uuid4())
        text_version=sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        text_sql=f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_text('{crop_session}','{text_command}','{book}','{page}',{text_version},'{elements[1]}','Updated text',true,'{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(text_sql.replace('{lease}','0'*64),self.database)
        self.assertEqual(sql(text_sql.replace('{lease}',text_hash),self.database),page)
        self.assertEqual(sql(text_sql.replace('{lease}','1'*64),self.database),page)
        self.assertEqual(sql(f"SELECT content->'elements'->1->>'text' FROM photobooks.pages WHERE id='{page}';",self.database),'Updated text')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease('{crop_session}','{book}','{page}','{elements[1]}','{text_hash}')::text;",self.database),'true')
        typography_token=secrets.token_urlsafe(32)
        typography_hash=hashlib.sha256(typography_token.encode()).hexdigest()
        self.assertEqual(acquire(crop_session,elements[1],typography_hash),'t')
        typography_command=str(uuid.uuid4())
        typography_version=sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        typography_sql=f"SET ROLE {role}; SELECT app_internal.edit_photobook_canvas_typography('{crop_session}','{typography_command}','{book}','{page}',{typography_version},'{elements[1]}','Georgia',24,'#aabbcc','center',true,'{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(typography_sql.replace('{lease}','0'*64),self.database)
        self.assertEqual(sql(typography_sql.replace('{lease}',typography_hash),self.database),page)
        self.assertEqual(sql(typography_sql.replace('{lease}','1'*64),self.database),page)
        self.assertEqual(sql(f"SELECT content->'elements'->1->'typography'->>'fontFamily' FROM photobooks.pages WHERE id='{page}';",self.database),'Georgia')

    def test_m01_photobook_shape_style_requires_live_element_lease(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        session=secrets.token_urlsafe(32)
        session_hash=hashlib.sha256(session.encode()).hexdigest()
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}','{session_hash}',now()+interval '1 hour');",self.database)
        role='photobook_shape_style_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.add_photobook_canvas_shape(text,uuid,uuid,uuid,bigint,uuid,text,text,text,integer,double precision,boolean),app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.release_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};','ourspace'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook('{session_hash}','{uuid.uuid4()}','Lease style book',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        element=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_canvas_shape('{session_hash}','{uuid.uuid4()}','{book}','{page}',1,'{element}','rectangle','#112233','#000000',1,1,true);",self.database),page)
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean,text)','EXECUTE');",self.database),'t')
        command=str(uuid.uuid4())
        lease_hash='c'*64
        statement=f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_shape_style('{session_hash}','{command}','{book}','{page}',2,'{element}','#AABBCC','#112233',4,0.7,true,'{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_shape_style('{session_hash}','{uuid.uuid4()}','{book}','{page}',2,'{element}','#AABBCC','#112233',4,0.7,true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace('{lease}','d'*64),self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{lease_hash}');",self.database),'true')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace('{lease}','d'*64),self.database)
        self.assertEqual(sql(statement.replace('{lease}',lease_hash),self.database),page)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{lease_hash}')::text;",self.database),'true')
        self.assertEqual(sql(statement.replace('{lease}',lease_hash),self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace("'#AABBCC'","'#334455'").replace('{lease}',lease_hash),self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace(command,str(uuid.uuid4())).replace('{lease}',lease_hash),self.database)
        self.assertEqual(sql(f"SELECT version::text||':'||(SELECT value->>'fillColor' FROM jsonb_array_elements(content->'elements') AS item(value) WHERE value->>'id'='{element}') FROM photobooks.pages WHERE id='{page}';",self.database),'3:#AABBCC')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')

    def test_m01_photobook_element_delete_restore_requires_live_element_lease(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        session=secrets.token_urlsafe(32)
        session_hash=hashlib.sha256(session.encode()).hexdigest()
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}','{session_hash}',now()+interval '1 hour');",self.database)
        role='photobook_element_recovery_'+uuid.uuid4().hex
        functions=(
            "app_internal.register_photobook(text,uuid,text,text,text),"
            "app_internal.add_photobook_page_text_element(text,uuid,uuid,uuid,bigint,uuid,text,boolean),"
            "app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text),"
            "app_internal.release_photobook_element_edit_lease(text,uuid,uuid,uuid,text),"
            "app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean,text),"
            "app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean,uuid,text)"
        )
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {functions} TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};','ourspace'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook('{session_hash}','{uuid.uuid4()}','Leased recovery book',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        element=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_page_text_element('{session_hash}','{uuid.uuid4()}','{book}','{page}',1,'{element}','Recoverable text',true);",self.database),page)
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean,text)','EXECUTE');",self.database),'t')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean,uuid,text)','EXECUTE');",self.database),'t')
        command=str(uuid.uuid4())
        lease_token=secrets.token_urlsafe(32)
        lease_hash=hashlib.sha256(lease_token.encode()).hexdigest()
        version=sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        delete_sql=f"SET ROLE {role}; SELECT app_internal.delete_photobook_canvas_element('{session_hash}','{command}','{book}','{page}',{version},'{element}',true,'{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(delete_sql.replace('{lease}','d'*64),self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{lease_hash}');",self.database),'true')
        self.assertEqual(sql(delete_sql.replace('{lease}',lease_hash),self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{element}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') item(value) WHERE p.id='{page}' AND item.value->>'id'='{element}';",self.database),'0')
        self.assertEqual(sql(delete_sql.replace('{lease}','0'*64),self.database),page)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),'3')
        restore_token=secrets.token_urlsafe(32)
        restore_hash=hashlib.sha256(restore_token.encode()).hexdigest()
        self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{restore_hash}');",self.database),'true')
        delete_command=command
        restore_command=str(uuid.uuid4())
        restore_sql=f"SET ROLE {role}; SELECT app_internal.restore_photobook_canvas_element('{session_hash}','{restore_command}','{book}','{page}',3,'{delete_command}',true,'{{element}}','{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(restore_sql.replace('{element}',str(uuid.uuid4())).replace('{lease}',restore_hash),self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(restore_sql.replace('{element}',element).replace('{lease}','e'*64),self.database)
        self.assertEqual(sql(restore_sql.replace('{element}',element).replace('{lease}',restore_hash),self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{element}';",self.database),'0')
        self.assertEqual(sql(restore_sql.replace('{element}',element).replace('{lease}','1'*64),self.database),page)
        self.assertEqual(sql(f"SELECT version::text||':'||(SELECT count(*) FROM jsonb_array_elements(content->'elements') item(value) WHERE item.value->>'id'='{element}') FROM photobooks.pages WHERE id='{page}';",self.database),'4:1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id IN ('{command}','{restore_command}');",self.database),'2')

    def test_m01_image_style_rolls_back_after_session_or_lease_expires_while_waiting(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        admin_hash=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}','{admin_hash}',clock_timestamp()+interval '1 hour');",self.database)
        sql("GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;",self.database)
        book=sql(f"SELECT app_internal.register_photobook('{admin_hash}','{uuid.uuid4()}','Appearance expiry',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        element=str(uuid.uuid4())
        sql(f"UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id','{element}','type','image','mediaId','{uuid.uuid4()}','variantId',NULL))) WHERE id='{page}';",self.database)
        before=sql(f"SELECT content::text||':'||version::text FROM photobooks.pages WHERE id='{page}';",self.database)
        def wait_for(application,event=None):
            for _ in range(40):
                predicate=f"wait_event='{event}'" if event else "wait_event_type='Lock'"
                if sql(f"SELECT count(*) FROM pg_stat_activity WHERE datname='{self.database}' AND application_name='{application}' AND {predicate};",self.database)=='1':
                    return
            self.fail(f"Appearance expiry probe did not reach its wait: {application}")
        for expiry in ('session','lease'):
            with self.subTest(expiry=expiry):
                sql(f"DELETE FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}';",self.database)
                session=str(uuid.uuid4())
                session_hash=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
                lease_hash=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{session}','{owner}','{session_hash}',clock_timestamp()+interval '1 hour');",self.database)
                self.assertEqual(sql(f"SELECT acquired FROM app_internal.acquire_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{lease_hash}');",self.database),'t')
                suffix=uuid.uuid4().hex[:10]
                holder_name='m01_style_holder_'+suffix
                waiter_name='m01_style_waiter_'+suffix
                command=str(uuid.uuid4())
                with ThreadPoolExecutor(max_workers=2) as workers:
                    holder=workers.submit(sql,f"SET application_name='{holder_name}'; BEGIN; SELECT id FROM account_platform.resources WHERE id='{book}' FOR UPDATE; SELECT pg_sleep(8); COMMIT;",self.database)
                    wait_for(holder_name,'PgSleep')
                    if expiry=='session':
                        sql(f"UPDATE account_platform.sessions SET expires_at=clock_timestamp()+interval '3 seconds' WHERE id='{session}';",self.database)
                    else:
                        sql(f"UPDATE photobooks.photobook_element_edit_leases SET expires_at=clock_timestamp()+interval '3 seconds' WHERE page_id='{page}';",self.database)
                    waiter=workers.submit(sql,f"SET application_name='{waiter_name}'; SET ROLE ourspace_runtime; SELECT app_internal.set_photobook_canvas_image_style('{session_hash}','{command}','{book}','{page}',1,'{element}',0.3,'#AABBCC',4,true,'{lease_hash}');",self.database)
                    wait_for(waiter_name)
                    holder.result(timeout=20)
                    with self.assertRaises(subprocess.CalledProcessError): waiter.result(timeout=10)
                self.assertEqual(sql(f"SELECT content::text||':'||version::text FROM photobooks.pages WHERE id='{page}';",self.database),before)
                for table in ('command_receipts','audit_events','outbox'):
                    self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'0')

    def test_m01_canvas_copy_history_preserves_peers_media_and_publications(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active'; GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),clock_timestamp()+interval '1 hour');",self.database)
        books=[]
        for title in ('Source','History'):
            book=sql(f"SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','{title}',NULL,'portrait');",self.database)
            books.append((book,sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)))
        source_book,source_page=books[0]; book,page=books[1]
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Original image','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        original_media=sql(f"SELECT row_to_json(m) FROM media_library.media m WHERE id='{media}';",self.database)
        elements=[
            dict(id=str(uuid.uuid4()),type='text',role='canvas',text='Copied text',locked=True),
            dict(id=str(uuid.uuid4()),type='sticker',role='canvas',emoji='🌸'),
            dict(id=str(uuid.uuid4()),type='shape',role='canvas',shape='ellipse',fillColor='#123456',borderColor='#ABCDEF',borderWidth=2,opacity=.6),
            dict(id=str(uuid.uuid4()),type='image',mediaId=media,variantId=None,crop=dict(zoom=1.3,x=.1,y=0),opacity=.7),
        ]
        sql(f"UPDATE photobooks.pages SET content='{json.dumps(dict(elements=elements))}'::jsonb WHERE id='{source_page}';",self.database)
        def version():
            return sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        def content():
            return json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        source_before=sql(f"SELECT content FROM photobooks.pages WHERE id='{source_page}';",self.database)
        publication=sql(f"SELECT app_internal.publish_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',(SELECT version FROM photobooks.photobooks WHERE id='{book}'),true);",self.database)
        snapshot=sql(f"SELECT row_to_json(p) FROM photobooks.photobook_publications p WHERE id='{publication}';",self.database)
        copied=[]
        for element in elements:
            command,target=str(uuid.uuid4()),str(uuid.uuid4())
            sql(f"SET ROLE ourspace_runtime; SELECT app_internal.copy_photobook_canvas_element(repeat('a',64),'{command}','{book}','{page}',{version()},'{target}','{source_book}','{source_page}','{element['id']}',1,true);",self.database)
            copied.append((command,target))
        peer=dict(id=str(uuid.uuid4()),type='text',role='canvas',text='Peer must survive',locked=True)
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements}}',(content->'elements')||'{json.dumps([peer])}'::jsonb),version=version+1 WHERE id='{page}';",self.database)
        frozen=content()
        def lease(target,token='a'):
            digest=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
            self.assertEqual(sql(f"SET ROLE ourspace_runtime; SELECT acquired FROM app_internal.acquire_photobook_element_edit_lease(repeat('{token}',64),'{book}','{page}','{target}','{digest}');",self.database),'t')
            return digest
        def history(copy,target,present,history_version,command=None,expected=None,digest=None,token='a'):
            return sql(f"""SET ROLE ourspace_runtime; SELECT app_internal.set_photobook_copy_presence(
repeat('{token}',64),'{command or uuid.uuid4()}','{book}','{page}',{expected or version()},
'{copy}',{history_version},{str(present).lower()},true,'{digest or '0'*64}');""",self.database)
        for copy,target in copied:
            with self.subTest(target=target):
                before=content()
                command=str(uuid.uuid4()); expected=version(); digest=lease(target)
                with self.assertRaises(subprocess.CalledProcessError): history(copy,target,False,1,digest='0'*64)
                with self.assertRaises(subprocess.CalledProcessError): history(copy,target,False,1,digest=digest,token='b')
                self.assertEqual(history(copy,target,False,1,command,expected,digest),page)
                self.assertEqual(history(copy,target,False,1,command,expected,'0'*64),page)
                self.assertEqual(content(),[item for item in before if item['id']!=target])
                for table in ('command_receipts','audit_events','outbox'):
                    self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
                sql(f"SELECT app_internal.release_photobook_element_edit_lease(repeat('a',64),'{book}','{page}','{target}','{digest}');",self.database)
                digest=lease(target)
                # Media deletion permits undo, but restoring a newly inaccessible
                # reference must fail, including when the client has a valid lease.
                if target==copied[-1][1]:
                    self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE placement_id='{target}' AND revoked_at IS NULL;",self.database),'0')
                    sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
                    with self.assertRaises(subprocess.CalledProcessError): history(copy,target,True,2,digest=digest)
                    sql(f"UPDATE account_platform.resources SET deleted_at=NULL WHERE id='{media}';",self.database)
                command=str(uuid.uuid4()); expected=version()
                self.assertEqual(history(copy,target,True,2,command,expected,digest),page)
                self.assertEqual(history(copy,target,True,2,command,expected,'0'*64),page)
                self.assertEqual(content(),before)
                with self.assertRaises(subprocess.CalledProcessError): history(copy,target,False,1,digest=digest)
                sql(f"SELECT app_internal.release_photobook_element_edit_lease(repeat('a',64),'{book}','{page}','{target}','{digest}');",self.database)
        self.assertEqual(content(),frozen)
        self.assertEqual(sql(f"SELECT row_to_json(p) FROM photobooks.photobook_publications p WHERE id='{publication}';",self.database),snapshot)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{book}';",self.database),'draft')
        self.assertEqual(sql(f"SELECT content FROM photobooks.pages WHERE id='{source_page}';",self.database),source_before)
        self.assertEqual(sql(f"SELECT row_to_json(m) FROM media_library.media m WHERE id='{media}';",self.database),original_media)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND revoked_at IS NULL;",self.database),'1')
        # A peer's change to this copy must prevent old history from deleting it.
        copy,target=copied[-1]; digest=lease(target)
        sql(f"""UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements}}',(
SELECT jsonb_agg(CASE WHEN item->>'id'='{target}' THEN item||'{{"opacity":0.2}}'::jsonb ELSE item END ORDER BY ord)
FROM jsonb_array_elements(content->'elements') WITH ORDINALITY entry(item,ord))),version=version+1 WHERE id='{page}';""",self.database)
        before=content()
        with self.assertRaises(subprocess.CalledProcessError): history(copy,target,False,3,digest=digest)
        self.assertEqual(content(),before)

    def test_m01_canvas_copy_serializes_retries_opposite_copies_and_session_expiry(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active'; GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;",self.database)
        token=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
        session=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{session}','{owner}','{token}',clock_timestamp()+interval '1 hour');",self.database)
        books=[]
        for label in ('Source','Destination'):
            book=sql(f"SELECT app_internal.register_photobook('{token}','{uuid.uuid4()}','{label}',NULL,'portrait');",self.database)
            page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
            element=str(uuid.uuid4())
            sql(f"""UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(
jsonb_build_object('id','{element}','type','text','role','canvas','text','{label}'))) WHERE id='{page}';""",self.database)
            books.append((book,page,element))
        def version(page):
            return sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database)
        def command(source,destination,identity,target):
            return f"""SET ROLE ourspace_runtime; SET statement_timeout='15s';
SELECT app_internal.copy_photobook_canvas_element('{token}','{identity}',
'{destination[0]}','{destination[1]}',{version(destination[1])},'{target}',
'{source[0]}','{source[1]}','{source[2]}',{version(source[1])},true);"""
        def wait_for(application,event=None):
            for _ in range(40):
                predicate=f"wait_event='{event}'" if event else "wait_event_type='Lock'"
                if sql(f"SELECT count(*) FROM pg_stat_activity WHERE datname='{self.database}' AND application_name='{application}' AND {predicate};",self.database)=='1':
                    return
            self.fail(f"Copy concurrency probe did not reach wait: {application}")
        def block(workers,seconds=5):
            name='copy_holder_'+uuid.uuid4().hex[:8]
            future=workers.submit(sql,f"SET application_name='{name}'; BEGIN; SELECT id FROM account_platform.resources WHERE id='{min(book[0] for book in books)}' FOR UPDATE; SELECT pg_sleep({seconds}); COMMIT;",self.database)
            wait_for(name,'PgSleep')
            return future
        # Two genuinely overlapping deliveries create exactly one target/receipt.
        identity,target=str(uuid.uuid4()),str(uuid.uuid4())
        query=command(books[0],books[1],identity,target)
        before=int(version(books[1][1]))
        with ThreadPoolExecutor(max_workers=3) as workers:
            holder=block(workers)
            a=workers.submit(sql,"SET application_name='copy_retry_a'; "+query,self.database)
            wait_for('copy_retry_a')
            b=workers.submit(sql,"SET application_name='copy_retry_b'; "+query,self.database)
            wait_for('copy_retry_b')
            holder.result(timeout=15)
            self.assertEqual(a.result(timeout=15),books[1][1])
            self.assertEqual(b.result(timeout=15),books[1][1])
        self.assertEqual(int(version(books[1][1])),before+1)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') item WHERE p.id='{books[1][1]}' AND item->>'id'='{target}';",self.database),'1')
        for table in ('command_receipts','audit_events','outbox'):
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{identity}';",self.database),'1')
        # Both opposite-direction requests start at the same versions. Exactly one
        # may commit; the other must report stale state, never deadlock or overwrite.
        ids=[str(uuid.uuid4()),str(uuid.uuid4())]
        queries=[command(books[0],books[1],ids[0],str(uuid.uuid4())),
                 command(books[1],books[0],ids[1],str(uuid.uuid4()))]
        with ThreadPoolExecutor(max_workers=3) as workers:
            holder=block(workers)
            futures=[]
            for index,query in enumerate(queries):
                name=f'copy_opposite_{index}'
                futures.append(workers.submit(sql,f"SET application_name='{name}'; "+query,self.database))
                wait_for(name)
            holder.result(timeout=15)
            successes=0
            for future in futures:
                try:
                    future.result(timeout=15); successes+=1
                except subprocess.CalledProcessError as error:
                    self.assertIn('stale copy version',error.stderr)
            self.assertEqual(successes,1)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id IN ('{ids[0]}','{ids[1]}');",self.database),'1')
        # A request admitted before expiry must roll back if its resource wait ends
        # after expiry. Check all affected state, including receipts and copy record.
        identity=str(uuid.uuid4())
        query=command(books[0],books[1],identity,str(uuid.uuid4()))
        state_sql=f"SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM photobooks.pages p WHERE book_id IN ('{books[0][0]}','{books[1][0]}');"
        before=sql(state_sql,self.database)
        with ThreadPoolExecutor(max_workers=2) as workers:
            holder=block(workers,8)
            sql(f"UPDATE account_platform.sessions SET expires_at=clock_timestamp()+interval '3 seconds' WHERE id='{session}';",self.database)
            waiter=workers.submit(sql,"SET application_name='copy_expiry'; "+query,self.database)
            wait_for('copy_expiry')
            holder.result(timeout=15)
            with self.assertRaises(subprocess.CalledProcessError) as error:
                waiter.result(timeout=15)
            self.assertIn('copy session expired',error.exception.stderr)
        self.assertEqual(sql(state_sql,self.database),before)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.canvas_element_copies WHERE command_id='{identity}';",self.database),'0')
        for table in ('command_receipts','audit_events','outbox'):
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{identity}';",self.database),'0')

    def test_m01_canvas_copy_rechecks_source_destination_media_and_publication(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
COMMIT;""",self.database)
        sql("UPDATE account_platform.accounts SET state='active'; GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        def book(token):
            result=sql(f"SELECT app_internal.register_photobook(repeat('{token}',64),'{uuid.uuid4()}','Copy authority',NULL,'portrait');",self.database)
            return result,sql(f"SELECT id FROM photobooks.pages WHERE book_id='{result}' ORDER BY page_order LIMIT 1;",self.database)
        source_book,source_page=book('a')
        target_book,target_page=book('b')
        def grant(resource,grantor,grantee,role='editor'):
            identity=str(uuid.uuid4())
            sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{identity}','{resource}','{grantor}','{grantee}','{space}','{role}');",self.database)
            return identity
        source_grant=grant(source_book,owner,partner)
        target_grant=grant(target_book,partner,owner)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Private image','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        image,text=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(
jsonb_build_object('id','{image}','type','image','mediaId','{media}','variantId',NULL),
jsonb_build_object('id','{text}','type','text','role','canvas','text','Protected source'))) WHERE id='{source_page}';""",self.database)
        def version(page):
            return int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        def copy(token='a',element=None,command=None,target=None,expected=None,source_expected=None):
            return sql(f"""SET ROLE ourspace_runtime; SELECT app_internal.copy_photobook_canvas_element(
repeat('{token}',64),'{command or uuid.uuid4()}','{target_book}','{target_page}',
{expected if expected is not None else version(target_page)},'{target or uuid.uuid4()}',
'{source_book}','{source_page}','{element or image}',{source_expected if source_expected is not None else version(source_page)},true);""",self.database)
        # Neither actor may silently place a private image into the other owner's Page.
        with self.assertRaises(subprocess.CalledProcessError): copy()
        with self.assertRaises(subprocess.CalledProcessError): copy(token='b')
        media_grant=grant(media,owner,partner,'viewer')
        command,target=str(uuid.uuid4()),str(uuid.uuid4())
        expected,source_expected=version(target_page),version(source_page)
        self.assertEqual(copy(command=command,target=target,expected=expected,source_expected=source_expected),target_page)
        self.assertEqual(copy(command=command,target=target,expected=expected,source_expected=source_expected),target_page)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{media_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy(command=command,target=target,expected=expected,source_expected=source_expected)
        media_grant=grant(media,owner,partner,'viewer')
        # A Book Editor still needs access to a private source Page.
        sql(f"UPDATE photobooks.pages SET access_mode='private' WHERE id='{source_page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy(token='b',element=text)
        page_grant=grant(source_page,owner,partner)
        self.assertEqual(copy(token='b',element=text),target_page)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{page_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy(token='b',element=text)
        # Destination Page privacy and Book revocation also apply to the source owner.
        sql(f"UPDATE photobooks.pages SET access_mode='private' WHERE id='{target_page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy(element=text)
        grant(target_page,partner,owner)
        self.assertEqual(copy(element=text),target_page)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{target_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy(command=command,target=target,expected=expected,source_expected=source_expected)
        target_grant=grant(target_book,partner,owner)
        # Even the destination Owner may not lease another actor's absent copy.
        partner_lease=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
        owner_lease=hashlib.sha256(uuid.uuid4().bytes).hexdigest()
        def acquire(token,digest):
            return sql(f"SET ROLE ourspace_runtime; SELECT acquired FROM app_internal.acquire_photobook_element_edit_lease(repeat('{token}',64),'{target_book}','{target_page}','{target}','{digest}');",self.database)
        self.assertEqual(acquire('b',partner_lease),'t')
        sql(f"SELECT app_internal.release_photobook_element_edit_lease(repeat('b',64),'{target_book}','{target_page}','{target}','{partner_lease}');",self.database)
        self.assertEqual(acquire('a',owner_lease),'t')
        self.assertEqual(sql(f"""SET ROLE ourspace_runtime; SELECT app_internal.set_photobook_copy_presence(
repeat('a',64),'{uuid.uuid4()}','{target_book}','{target_page}',{version(target_page)},'{command}',1,false,true,'{owner_lease}');""",self.database),target_page)
        sql(f"SELECT app_internal.release_photobook_element_edit_lease(repeat('a',64),'{target_book}','{target_page}','{target}','{owner_lease}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): acquire('b',partner_lease)
        self.assertEqual(acquire('a',owner_lease),'t')
        # Copier A still owns/reads the image, but destination owner B lost access.
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{media_grant}';",self.database)
        redo_sql=f"""SET ROLE ourspace_runtime; SELECT app_internal.set_photobook_copy_presence(
repeat('a',64),'{uuid.uuid4()}','{target_book}','{target_page}',{version(target_page)},'{command}',2,true,true,'{owner_lease}');"""
        with self.assertRaises(subprocess.CalledProcessError) as denied: sql(redo_sql,self.database)
        self.assertIn('media audience denied',denied.exception.stderr)
        grant(media,owner,partner,'viewer')
        self.assertEqual(sql(redo_sql,self.database),target_page)
        sql(f"SELECT app_internal.release_photobook_element_edit_lease(repeat('a',64),'{target_book}','{target_page}','{target}','{owner_lease}');",self.database)
        # Copy creates a Draft and never rewrites the prior publication.
        publication=sql(f"SELECT app_internal.publish_photobook(repeat('b',64),'{uuid.uuid4()}','{target_book}',(SELECT version FROM photobooks.photobooks WHERE id='{target_book}'),true);",self.database)
        snapshot=sql(f"SELECT row_to_json(p) FROM photobooks.photobook_publications p WHERE id='{publication}';",self.database)
        self.assertEqual(copy(element=text),target_page)
        self.assertEqual(sql(f"SELECT status FROM photobooks.photobooks WHERE id='{target_book}';",self.database),'draft')
        self.assertEqual(sql(f"SELECT row_to_json(p) FROM photobooks.photobook_publications p WHERE id='{publication}';",self.database),snapshot)
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{source_page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy(command=command,target=target,expected=expected,source_expected=source_expected)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{target_page}' AND media_id='{media}' AND revoked_at IS NULL;",self.database),'1')

    def test_m01_canvas_copy_preserves_properties_and_exact_retries(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active'; GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        def make_book():
            book=sql(f"SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Copy test',NULL,'portrait');",self.database)
            page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
            return book,page
        source_book,source_page=make_book()
        target_book,target_page=make_book()
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Copy image','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        source_elements=[
            dict(id=str(uuid.uuid4()),type='text',role='canvas',text='Text copied intact',
                typography=dict(fontFamily='serif',fontSize=24,color='#123456',textAlign='center')),
            dict(id=str(uuid.uuid4()),type='sticker',role='canvas',stickerId='heart',emoji='❤️'),
            dict(id=str(uuid.uuid4()),type='shape',role='canvas',shape='ellipse',
                fillColor='#345678',borderColor='#123456',borderWidth=3,opacity=0.4),
            dict(id=str(uuid.uuid4()),type='image',mediaId=media,variantId=None,
                crop=dict(zoom=1.5,x=0.1,y=-0.1),borderColor='#123456',borderWidth=4,opacity=0.7),
        ]
        for element in source_elements:
            element.update(layout=dict(x=0.1,y=0.2,width=0.3,height=0.4),rotation=25,layerOrder=4,hidden=False,locked=False)
        sql(f"UPDATE photobooks.pages SET content='{json.dumps(dict(elements=source_elements))}'::jsonb,version=version+1 WHERE id='{source_page}';",self.database)
        def version(page):
            return int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        def content(page):
            return json.loads(sql(f"SELECT content FROM photobooks.pages WHERE id='{page}';",self.database))
        def copy(index=0,token='a',command=None,target=None,destination_book=None,destination_page=None,expected=None,source_expected=None,confirmed='true'):
            return sql(f"""SET ROLE ourspace_runtime;
SELECT app_internal.copy_photobook_canvas_element(repeat('{token}',64),'{command or uuid.uuid4()}',
'{destination_book or target_book}','{destination_page or target_page}',{expected if expected is not None else version(destination_page or target_page)},
'{target or uuid.uuid4()}','{source_book}','{source_page}','{source_elements[index]['id']}',
{source_expected if source_expected is not None else version(source_page)},{confirmed});""",self.database)
        # Source fallback depends on the original array index, not the append index.
        for index,element in enumerate(source_elements[:]):
            fallback=dict(element,id=str(uuid.uuid4()))
            fallback.pop('layout')
            if index==0: fallback['layout']=None
            if index==1: fallback['layout']={'x':'invalid'}
            source_elements.append(fallback)
        sql(f"UPDATE photobooks.pages SET content='{json.dumps(dict(elements=source_elements))}'::jsonb,version=version+1 WHERE id='{source_page}';",self.database)
        before=content(source_page)
        target_before=content(target_page)['elements']
        for index,element in enumerate(source_elements):
            command,target=str(uuid.uuid4()),str(uuid.uuid4())
            expected=version(target_page)
            self.assertEqual(copy(index,command=command,target=target,expected=expected),target_page)
            self.assertEqual(copy(index,command=command,target=target,expected=expected),target_page)
            inserted=next(x for x in content(target_page)['elements'] if x['id']==target)
            expected_element=dict(element,id=target,role='canvas')
            if index>=4:
                expected_element['layout']={
                    'text':dict(x=.08,y=.56,width=.84,height=.16),
                    'sticker':dict(x=.82,y=.03,width=.13,height=.13),
                    'shape':dict(x=.32,y=.34,width=.36,height=.24),
                    'image':dict(x=.16,y=.47,width=.78,height=.52),
                }[element['type']]
            self.assertEqual(inserted,expected_element)
            for table in ['command_receipts','audit_events','outbox']:
                self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
            with self.assertRaises(subprocess.CalledProcessError): copy(index,command=command,target=str(uuid.uuid4()),expected=expected)
            with self.assertRaises(subprocess.CalledProcessError): copy(index,target=target)
        self.assertEqual(content(source_page),before)
        self.assertEqual(content(target_page)['elements'][:len(target_before)],target_before)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{target_page}' AND media_id='{media}' AND revoked_at IS NULL;",self.database),'2')
        with self.assertRaises(subprocess.CalledProcessError): copy(expected=1)
        with self.assertRaises(subprocess.CalledProcessError): copy(source_expected=1)
        with self.assertRaises(subprocess.CalledProcessError): copy(token='b')
        with self.assertRaises(subprocess.CalledProcessError): copy(confirmed='false')
        self.assertEqual(copy(destination_book=source_book,destination_page=source_page),source_page)
        self.assertEqual(content(source_page)['elements'][:-1],source_elements)
        corrupted=content(source_page); corrupted['elements'].append(source_elements[0])
        sql(f"UPDATE photobooks.pages SET content='{json.dumps(corrupted)}'::jsonb WHERE id='{source_page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy()
        sql("UPDATE account_platform.sessions SET expires_at=clock_timestamp()-interval '1 second' WHERE token_hash=repeat('a',64);",self.database)
        with self.assertRaises(subprocess.CalledProcessError): copy()
        self.assertEqual(sql("SELECT has_table_privilege('ourspace_runtime','photobooks.canvas_element_copies','SELECT');",self.database),'f')

    def test_m01_image_style_is_leased_idempotent_and_property_scoped(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(owner,'c'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='image_style_'+uuid.uuid4().hex
        signature='app_internal.set_photobook_canvas_image_style(text,uuid,uuid,uuid,bigint,uuid,double precision,text,integer,boolean,text)'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION {signature},app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.release_photobook_element_edit_lease(text,uuid,uuid,uuid,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        book=sql(f"SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Image appearance',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Style image','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        element=str(uuid.uuid4())
        sql(f"SELECT app_internal.place_photobook_page_media(repeat('a',64),'{uuid.uuid4()}','{book}','{page}',1,'{element}','{media}',NULL,true);",self.database)
        before=json.loads(sql(f"SELECT content FROM photobooks.pages WHERE id='{page}';",self.database))
        usage=sql(f"SELECT json_agg(u ORDER BY id) FROM media_library.media_usage_links u WHERE media_id='{media}';",self.database)
        def version():
            return int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        def acquire(lease='d'):
            self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease(repeat('a',64),'{book}','{page}','{element}',repeat('{lease}',64));",self.database),'true')
        def command(command_id=None,expected=None,token='a',lease='d',opacity='0.5',color='#aabbcc',width=12,target=None):
            return sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_canvas_image_style(repeat('{token}',64),'{command_id or uuid.uuid4()}','{book}','{page}',{expected if expected is not None else version()},'{target or element}',{opacity},'{color}',{width},true,repeat('{lease}',64));",self.database)
        with self.assertRaises(subprocess.CalledProcessError): command()
        acquire()
        for kwargs in [dict(token='b'),dict(token='c'),dict(lease='e'),dict(expected=1),
                       dict(opacity='-1'),dict(opacity="'NaN'::double precision"),dict(width=25),dict(color='red')]:
            with self.subTest(kwargs=kwargs),self.assertRaises(subprocess.CalledProcessError): command(**kwargs)
        self.assertEqual(version(),2)
        first=str(uuid.uuid4())
        self.assertEqual(command(command_id=first,expected=2),page)
        after=json.loads(sql(f"SELECT content FROM photobooks.pages WHERE id='{page}';",self.database))
        target=next(x for x in after['elements'] if x['id']==element)
        self.assertEqual({k:target[k] for k in ['opacity','borderColor','borderWidth']},
                         dict(opacity=0.5,borderColor='#AABBCC',borderWidth=12))
        for item in after['elements']:
            if item['id']==element:
                for key in ['opacity','borderColor','borderWidth']: item.pop(key)
        self.assertEqual(after,before)
        self.assertEqual(sql(f"SELECT json_agg(u ORDER BY id) FROM media_library.media_usage_links u WHERE media_id='{media}';",self.database),usage)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease(repeat('a',64),'{book}','{page}','{element}',repeat('d',64))::text;",self.database),'true')
        self.assertEqual(command(command_id=first,expected=2,lease='e'),page)
        self.assertEqual(version(),3)
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{first}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): command(command_id=first,expected=2,opacity='0.9')
        with self.assertRaises(subprocess.CalledProcessError): command()
        acquire('e')
        # A later geometry change must survive this property-only mutation.
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements,1,rotation}}','35'),version=version+1 WHERE id='{page}';",self.database)
        current=json.loads(sql(f"SELECT content FROM photobooks.pages WHERE id='{page}';",self.database))
        image_index=next(i for i,x in enumerate(current['elements']) if x['id']==element)
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements,{image_index},rotation}}','35') WHERE id='{page}';",self.database)
        self.assertEqual(command(lease='e',opacity='0',width=0),page)
        self.assertEqual(sql(f"SELECT content->'elements'->{image_index}->>'rotation' FROM photobooks.pages WHERE id='{page}';",self.database),'35')
        canonical=sql(f"SELECT content FROM photobooks.pages WHERE id='{page}';",self.database)
        # Same identifier on any second element is rejected, even if only one is an unlocked image.
        duplicate=json.loads(canonical); duplicate['elements'].append(dict(id=element,type='text',text='Duplicate'))
        sql(f"UPDATE photobooks.pages SET content='{json.dumps(duplicate)}'::jsonb WHERE id='{page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): command(lease='e')
        sql(f"UPDATE photobooks.pages SET content='{canonical}'::jsonb WHERE id='{page}';",self.database)
        for field,value in [('locked','true'),('type','"text"')]:
            sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements,{image_index},{field}}}','{value}'::jsonb) WHERE id='{page}';",self.database)
            with self.assertRaises(subprocess.CalledProcessError): command(lease='e')
            sql(f"UPDATE photobooks.pages SET content='{canonical}'::jsonb WHERE id='{page}';",self.database)
        sql(f"UPDATE photobooks.photobook_element_edit_leases SET expires_at=clock_timestamp()-interval '1 second' WHERE page_id='{page}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): command(lease='e')
        sql("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('a',64);",self.database)
        with self.assertRaises(subprocess.CalledProcessError): command(command_id=first,expected=2)
        self.assertEqual(sql(f"SELECT has_function_privilege('ourspace_runtime','{signature}','EXECUTE');",self.database),'t')

    def test_m01_photobook_element_state_requires_live_element_lease(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        session=secrets.token_urlsafe(32)
        session_hash=hashlib.sha256(session.encode()).hexdigest()
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}','{session_hash}',now()+interval '1 hour');",self.database)
        role='photobook_element_state_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),app_internal.add_photobook_page_text_element(text,uuid,uuid,uuid,bigint,uuid,text,boolean),app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.release_photobook_element_edit_lease(text,uuid,uuid,uuid,text),app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};','ourspace'))
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook('{session_hash}','{uuid.uuid4()}','Leased state book',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        element=str(uuid.uuid4())
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.add_photobook_page_text_element('{session_hash}','{uuid.uuid4()}','{book}','{page}',1,'{element}','Protected state',true);",self.database),page)
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean)','EXECUTE');",self.database),'f')
        self.assertEqual(sql("SELECT has_function_privilege('ourspace_runtime','app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean,text)','EXECUTE');",self.database),'t')
        command=str(uuid.uuid4())
        lease_hash='c'*64
        statement=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state('{session_hash}','{command}','{book}','{page}',2,'{element}',true,true,true,'{{lease}}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state('{session_hash}','{uuid.uuid4()}','{book}','{page}',2,'{element}',true,true,true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace('{lease}','d'*64),self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{lease_hash}');",self.database),'true')
        self.assertEqual(sql(statement.replace('{lease}',lease_hash),self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{element}';",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{lease_hash}')::text;",self.database),'false')
        self.assertEqual(sql(statement.replace('{lease}',lease_hash),self.database),page)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace("'{lease}'","'"+'d'*64+"'").replace("true,true,true","false,true,true"),self.database)
        self.assertEqual(sql(f"SELECT version::text||':'||(content->'elements'->0->>'hidden')||':'||(content->'elements'->0->>'locked') FROM photobooks.pages WHERE id='{page}';",self.database),'3:true:true')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        unlock_command=str(uuid.uuid4())
        unlock_hash='e'*64
        unlock=f"SET ROLE {role}; SELECT app_internal.set_photobook_page_element_state('{session_hash}','{unlock_command}','{book}','{page}',3,'{element}',false,false,true,'{unlock_hash}');"
        self.assertEqual(sql(f"SET ROLE {role}; SELECT acquired::text FROM app_internal.acquire_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{unlock_hash}');",self.database),'true')
        self.assertEqual(sql(unlock,self.database),page)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE page_id='{page}' AND element_id='{element}';",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.release_photobook_element_edit_lease('{session_hash}','{book}','{page}','{element}','{unlock_hash}')::text;",self.database),'false')
        self.assertEqual(sql(f"SELECT version::text||':'||(content->'elements'->0->>'hidden')||':'||(content->'elements'->0->>'locked') FROM photobooks.pages WHERE id='{page}';",self.database),'4:false:false')

if __name__ == '__main__':
    unittest.main(verbosity=2)
