from .db_common import (
    ThreadPoolExecutor,
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class MediaExportsCases:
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
        # Crash after publishing volatile progress but before the first checkpoint.
        abandoned = uuid.uuid4()
        sql(f"""SELECT app_internal.record_media_export_progress('{completed_job}','{completed_lease}',1,0);
          SELECT app_internal.reserve_media_export_upload('{completed_job}','{completed_lease}','{abandoned}');
          UPDATE media_library.media_export_jobs SET lease_expires_at=now()-interval '1 second'
            WHERE id='{completed_job}';""", self.database)
        self.assertEqual(sql(f"SELECT app_internal.fail_media_export_library_part('{completed_job}','{completed_lease}',NULL);", self.database), 'f')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.claim_media_export_orphan_cleanup(1);", self.database), '0')
        reclaimed = sql("SELECT lease_token,library_cursor,exported_count,skipped_count FROM app_internal.claim_media_export_job(120);", self.database)
        new_lease, cursor, exported, skipped = reclaimed.split('|')
        self.assertNotEqual(new_lease, completed_lease)
        self.assertEqual((cursor, exported, skipped), ('0', '0', '0'))
        completed_lease = new_lease
        committed_object=str(uuid.uuid4())
        sql(f"SELECT app_internal.reserve_media_export_upload('{completed_job}','{completed_lease}','{committed_object}');", self.database)
        complete=f"SET ROLE {role}; SELECT app_internal.complete_media_export_library_part('{completed_job}','{completed_lease}',1,'{committed_object}',512,repeat('d',64),ARRAY['{owner_media}'::uuid],ARRAY[]::uuid[],1,clock_timestamp()+interval '1 hour');"
        self.assertEqual(sql(complete,self.database),'t')
        sql(f"UPDATE media_library.media_export_orphan_cleanup SET created_at=now()-interval '11 minutes' WHERE object_key='{abandoned}';", self.database)
        receipt = sql("SELECT object_key,cleanup_token FROM app_internal.claim_media_export_orphan_cleanup(1);", self.database)
        key, token = receipt.split('|')
        self.assertEqual(key, str(abandoned))
        sql(f"UPDATE media_library.media_export_orphan_cleanup SET lease_expires_at=now()-interval '1 second' WHERE object_key='{abandoned}';", self.database)
        finish = f"SELECT app_internal.finish_media_export_orphan_cleanup('{completed_job}','{abandoned}','{token}');"
        self.assertEqual(sql(finish, self.database), 'f')
        replacement = sql("SELECT cleanup_token FROM app_internal.claim_media_export_orphan_cleanup(1);", self.database)
        self.assertNotEqual(replacement, token)
        self.assertEqual(sql(finish.replace(token, replacement), self.database), 't')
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
