from .db_common import (
    Path,
    ROOT,
    ThreadPoolExecutor,
    base64,
    csv,
    hashlib,
    hmac,
    io,
    json,
    migrate,
    secrets,
    seed,
    sql,
    subprocess,
    tempfile,
    time,
    uuid,
)


class PlatformCases:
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

    def test_unimplemented_jobs_cannot_report_completion(self):
        # The baseline has real writers. A completed job must have an artifact.
        migrate(database=self.database)
        actor = '10000000-0000-4000-8000-000000000001'
        sql(f"""
            INSERT INTO account_platform.accounts(id) VALUES ('{actor}');
            UPDATE account_platform.accounts SET state = 'active' WHERE id = '{actor}';
            INSERT INTO account_platform.sessions(id, account_id, token_hash, expires_at)
            VALUES ('{uuid.uuid4()}', '{actor}', repeat('a',64), now()+interval '1 hour');
        """, self.database)
        role = 'jobs_probe_' + uuid.uuid4().hex
        sql(f"""
            CREATE ROLE {role} NOLOGIN;
            GRANT USAGE ON SCHEMA app_internal TO {role};
            GRANT EXECUTE ON FUNCTION
                app_internal.create_export_job(text, uuid, text),
                app_internal.create_backup_job(text, uuid, text),
                app_internal.create_restore_job(text, uuid, text, uuid)
            TO {role};
        """, self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))

        def create(kind, source=''):
            return sql(f"""
                SET ROLE {role};
                SELECT app_internal.create_{kind}_job(
                    repeat('a', 64), '{uuid.uuid4()}', 'personal'{source}
                );
            """, self.database)

        real_export = create('export')
        real_backup = create('backup')
        real_restore = create('restore', f", '{real_backup}'")
        migrate(database=self.database)
        for kind, identifier in (('export', real_export), ('backup', real_backup)):
            self.assertEqual(sql(f"""
                SELECT count(*)
                FROM account_platform.{kind}_jobs j
                JOIN account_platform.{kind}_manifests m ON m.job_id = j.id
                WHERE j.id = '{identifier}' AND j.status = 'completed'
                  AND j.completed_at IS NOT NULL AND j.result_ref <> j.id::text
                  AND j.result_ref = m.manifest_sha256;
            """, self.database), '1')
        self.assertEqual(sql(f"""
            SELECT count(*)
            FROM account_platform.restore_jobs j
            JOIN account_platform.backup_manifests m ON m.job_id = j.source_job_id
            WHERE j.id = '{real_restore}' AND j.status = 'pending'
              AND j.integrity_verified AND j.completed_at IS NULL
              AND j.result_ref = m.manifest_sha256;
        """, self.database), '1')
        for bad_stmt in [
            f"SELECT app_internal.create_export_job(repeat('a',64),'{uuid.uuid4()}','shared');",
            f"SELECT app_internal.create_backup_job(repeat('a',64),'{uuid.uuid4()}','shared');",
            f"SELECT app_internal.create_restore_job(repeat('a',64),'{uuid.uuid4()}','full_system','{real_backup}');",
        ]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SET ROLE {role}; {bad_stmt}", self.database)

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
        # Stage 13.06 (0419) emits 1 essential 'space' alert on transition to frozen.
        frozen_notes = list_notifications(token='b')
        self.assertEqual(len(frozen_notes),2)
        self.assertEqual({n['notification_type'] for n in frozen_notes},{'account','space'})
        self.assertEqual(count_unread(token='b'),2)
        sql(f"INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{space}','{a}',clock_timestamp()-interval '31 days');",self.database)
        after_31d = list_notifications(token='b')
        self.assertEqual(len(after_31d),2)
        self.assertEqual(count_unread(token='b'),2)
        self.assertIn(account_note,{n['id'] for n in after_31d})

    def test_repeatable_and_concurrent(self):
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = [pool.submit(migrate, ROOT / 'db/migrations', self.database) for _ in range(2)]
            for result in results:
                result.result()
        migrate(database=self.database)
        self.assertEqual(sql('SELECT count(*) FROM app_migrations.history;', self.database), str(1 + len(list((ROOT / 'db/migrations').glob('*.sql')))))
        schemas = sql("""
            SELECT nspname FROM pg_namespace WHERE nspname IN (
                'photobooks', 'media_library', 'food_places', 'travel_planner',
                'couple_calendar', 'bucket_list', 'budget_savings', 'special_moments',
                'couple_interaction', 'account_platform'
            ) ORDER BY nspname;
        """, self.database)
        self.assertEqual(len(schemas.splitlines()), 10)

    def test_changed_migration_rejected(self):
        migrate(database=self.database)
        seed(self.database)
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory)
            for path in (ROOT / 'db/migrations').glob('*.sql'):
                (target / path.name).write_bytes(path.read_bytes())
            probe = target / '9999_test_once.sql'
            probe.write_text('CREATE TABLE public.test_once (id INTEGER);', encoding='utf-8')
            migrate(target, self.database)
            migrate(target, self.database)
            probe.write_text('SELECT 42;', encoding='utf-8')
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                migrate(target, self.database)
            self.assertIn('checksum changed', caught.exception.stderr)
            self.assertEqual(sql('SELECT count(*) FROM account_platform.accounts;', self.database), '2')
            self.assertEqual(sql(
                "SELECT count(*) FROM app_migrations.history WHERE name='9999_test_once.sql';",
                self.database,
            ), '1')

    def test_legacy_history_is_rejected(self):
        sql("""
            CREATE SCHEMA app_migrations;
            CREATE TABLE app_migrations.history (
                name TEXT PRIMARY KEY, checksum TEXT NOT NULL, applied_at TIMESTAMPTZ
            );
            INSERT INTO app_migrations.history VALUES ('0001_old.sql', 'original', now());
        """, self.database)
        with self.assertRaises(subprocess.CalledProcessError) as caught:
            migrate(database=self.database)
        self.assertIn('Legacy or untracked', caught.exception.stderr)
        self.assertEqual(sql('SELECT checksum FROM app_migrations.history;', self.database), 'original')

    def test_untracked_schema_is_rejected(self):
        sql('CREATE SCHEMA account_platform;', self.database)
        with self.assertRaises(subprocess.CalledProcessError) as caught:
            migrate(database=self.database)
        self.assertIn('Legacy or untracked', caught.exception.stderr)
        self.assertEqual(sql("SELECT count(*) FROM pg_namespace WHERE nspname = 'app_migrations';", self.database), '0')
        self.assertEqual(sql("SELECT count(*) FROM pg_namespace WHERE nspname = 'account_platform';", self.database), '1')

    def test_changed_baseline_rejected(self):
        from migrate_db import migration_sql

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'schema').mkdir()
            (root / 'manifest.json').write_text('["schema/base.sql"]', encoding='utf-8')
            probe = root / 'schema/base.sql'
            probe.write_text('CREATE TABLE public.test_base (id INTEGER);', encoding='utf-8')
            pending = root / 'migrations'
            pending.mkdir()
            sql(migration_sql(pending, root=root), self.database)
            probe.write_text('SELECT 42;', encoding='utf-8')
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                sql(migration_sql(pending, root=root), self.database)
            self.assertIn('checksum changed', caught.exception.stderr)

    def test_seed_repeatable_preserves_changes_and_pending_verification(self):
        migrate(database=self.database)
        seed(self.database)
        sql("UPDATE account_platform.profiles SET display_name = 'Edited fixture' WHERE user_id = '10000000-0000-4000-8000-000000000001';", self.database)
        seed(self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.accounts;', self.database), '2')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.accounts WHERE state = 'pending_verification';", self.database), '2')
        self.assertEqual(sql("SELECT display_name FROM account_platform.profiles WHERE user_id = '10000000-0000-4000-8000-000000000001';", self.database), 'Edited fixture')

    def test_domain_write_receipt_outbox_audit_rollback_together(self):
        migrate(database=self.database)
        seed(self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql("BEGIN; UPDATE account_platform.profiles SET display_name='Must roll back';" + self.command_and_event() + 'SELECT 1/0; COMMIT;', self.database)
        for table in ['command_receipts', 'outbox', 'audit_events']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};', self.database), '0')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.profiles WHERE display_name='Must roll back';", self.database), '0')

    def test_failure_rolls_back_schema_and_history(self):
        with tempfile.TemporaryDirectory() as directory:
            Path(directory, '0001_failure.sql').write_text('CREATE SCHEMA rollback_probe; SELECT 1/0;', encoding='utf-8')
            with self.assertRaises(subprocess.CalledProcessError):
                migrate(directory, self.database)
        self.assertEqual(sql("SELECT count(*) FROM pg_namespace WHERE nspname IN ('rollback_probe', 'app_migrations');", self.database), '0')

    def test_trash_retention_boundary_and_manifest_guard(self):
        from provision_runtime import provision
        migrate(database=self.database)
        seed(self.database)
        provision(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        for actor, token in [(a, 'a'), (b, 'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');", self.database)
        def as_runtime(stmt):
            return sql(f"SET ROLE ourspace_runtime; {stmt}", self.database)

        # 1. Early expiry (720h - 1s since trashed_at) must block manual and batch purge and leave no receipt.
        real_album = as_runtime(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Near boundary album',NULL);")
        early_item = as_runtime(f"SELECT app_internal.trash_album(repeat('a',64),'{uuid.uuid4()}','{real_album}',1,true);")
        sql(f"""UPDATE account_platform.trashed_items
          SET trashed_at=clock_timestamp()-interval '719 hours 59 minutes 30 seconds', expires_at=clock_timestamp()-interval '1 second'
          WHERE id='{early_item}';""", self.database)
        early_cmd = str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.hide_trashed_item(repeat('a',64),'{early_cmd}','{early_item}');")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{early_cmd}';", self.database), '0')
        early_rows = json.loads(as_runtime(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_trashed_items_with_status(repeat('a',64)) t WHERE t.id='{early_item}';"))
        self.assertEqual(len(early_rows), 1)
        self.assertTrue(early_rows[0]['is_expired'])
        self.assertFalse(early_rows[0]['is_purgeable'])
        self.assertEqual(as_runtime(f"SELECT app_internal.hide_expired_trashed_items(repeat('a',64),ARRAY['{early_item}']::uuid[]);"), '0')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{early_item}';", self.database), 'trashed')

        # 2. Restored ticket cannot be purged; replay is idempotent; non-owner is denied; changed replay fails.
        restore_item = str(uuid.uuid4())
        sql(f"""INSERT INTO account_platform.trashed_items(id,owner_id,source_module,source_type,source_id,title_key,trashed_at,expires_at)
          VALUES ('{restore_item}','{a}','M10','note','{uuid.uuid4()}','Restorable note',now()-interval '1 day',now()+interval '29 days');""", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.restore_trashed_item(repeat('b',64),'{uuid.uuid4()}','{restore_item}');")
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.hide_trashed_item(repeat('b',64),'{uuid.uuid4()}','{restore_item}');")
        cmd_restore = str(uuid.uuid4())
        self.assertEqual(as_runtime(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{cmd_restore}','{restore_item}');"), restore_item)
        self.assertEqual(as_runtime(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{cmd_restore}','{restore_item}');"), restore_item)
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{cmd_restore}','{early_item}');")
        purge_restored_cmd = str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.hide_trashed_item(repeat('a',64),'{purge_restored_cmd}','{restore_item}');")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{purge_restored_cmd}';", self.database), '0')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{restore_item}';", self.database), 'restored')

        # 3. Past 720h boundary, restore is denied (no receipt) and purge succeeds.
        due_item = str(uuid.uuid4())
        sql(f"""INSERT INTO account_platform.trashed_items(id,owner_id,source_module,source_type,source_id,title_key,trashed_at,expires_at)
          VALUES ('{due_item}','{a}','M10','note','{uuid.uuid4()}','Due boundary note',clock_timestamp()-interval '720 hours 2 seconds',clock_timestamp()-interval '2 seconds');""", self.database)
        expired_restore_cmd = str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{expired_restore_cmd}','{due_item}');")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{expired_restore_cmd}';", self.database), '0')
        # Runtime must not have a second path to the old destructive commands.
        for signature in ('purge_trashed_item(text,uuid,uuid)',
                          'purge_expired_trashed_items(text)', 'm08_purge_trash(text,uuid,uuid)'):
            self.assertEqual(as_runtime(
                f"SELECT has_function_privilege('app_internal.{signature}', 'execute');"), 'f')
        command = uuid.uuid4()
        hide = f"SELECT app_internal.hide_trashed_item(repeat('a',64),'{command}','{due_item}');"
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(hide.replace("'a'", "'b'"))
        for _ in range(2):
            self.assertEqual(as_runtime(hide), due_item)
        self.assertEqual(sql(f"""SELECT count(*) FROM app_internal.audit_events
            WHERE command_id='{command}' AND action='trash.item.hide';""", self.database), '1')
        self.assertEqual(sql(f"SELECT state, hidden_at IS NOT NULL FROM account_platform.trashed_items WHERE id='{due_item}';", self.database), 'trashed|t')

        # 4. Damaged M04/trip (missing trash_contents) is marked is_purgeable=false, leaves no receipt on rejection,
        #    and is skipped in batch purge while valid expired rows still purge.
        bad_trip_id = str(uuid.uuid4())
        bad_trip_trash = str(uuid.uuid4())
        valid_expired = str(uuid.uuid4())
        sql(f"""BEGIN;
          INSERT INTO account_platform.trashed_items(id,owner_id,source_module,source_type,source_id,title_key,trashed_at,expires_at)
            VALUES ('{bad_trip_trash}','{a}','M04','trip','{bad_trip_id}','Damaged trip',now()-interval '32 days',now()-interval '2 days');
          INSERT INTO account_platform.trashed_items(id,owner_id,source_module,source_type,source_id,title_key,trashed_at,expires_at)
            VALUES ('{valid_expired}','{a}','M10','note','{uuid.uuid4()}','Expired valid note',now()-interval '32 days',now()-interval '2 days');
          COMMIT;""", self.database)
        status_rows = json.loads(as_runtime(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_trashed_items_with_status(repeat('a',64)) t;"))
        status_by_id = {row['id']: row for row in status_rows}
        self.assertIn(bad_trip_trash, status_by_id)
        self.assertTrue(status_by_id[bad_trip_trash]['is_expired'])
        self.assertFalse(status_by_id[bad_trip_trash]['is_purgeable'])
        self.assertNotIn(valid_expired, status_by_id)
        bad_trip_cmd = str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.hide_trashed_item(repeat('a',64),'{bad_trip_cmd}','{bad_trip_trash}');")
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{bad_trip_cmd}';", self.database), '0')
        # Only a submitted ID visible and eligible in Trash Center may be hidden.
        sql(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '2 days' WHERE id='{early_item}';", self.database)
        batch = f"""SELECT app_internal.hide_expired_trashed_items(repeat('a',64),
            ARRAY['{early_item}', '{valid_expired}', '{bad_trip_trash}']::uuid[]);"""
        self.assertEqual(as_runtime("SELECT app_internal.hide_expired_trashed_items(repeat('a',64),ARRAY[]::uuid[]);"), '0')
        self.assertEqual(as_runtime(batch), '1')
        self.assertEqual(sql(f"SELECT state, hidden_at IS NOT NULL FROM account_platform.trashed_items WHERE id='{valid_expired}';", self.database), 'trashed|f')
        self.assertEqual(sql(f"SELECT state, hidden_at IS NOT NULL FROM account_platform.trashed_items WHERE id='{early_item}';", self.database), 'trashed|t')
        self.assertEqual(as_runtime(f"SELECT app_internal.hide_expired_trashed_items(repeat('a',64),ARRAY['{early_item}']::uuid[]);"), '0')
        for name in ('list_trashed_items', 'list_trashed_items_with_status'):
            self.assertEqual(as_runtime(
                f"SELECT count(*) FROM app_internal.{name}(repeat('a',64)) WHERE id='{early_item}';"), '0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.albums WHERE id='{real_album}';", self.database), '1')
        with self.assertRaises(subprocess.CalledProcessError):
            as_runtime(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{uuid.uuid4()}','{early_item}');")
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{bad_trip_trash}';", self.database), 'trashed')

    def test_op01_hidden_trash_inaccessible_across_m03_export_inspector_and_concurrent_hide(self):
        from provision_runtime import provision
        migrate(database=self.database)
        seed(self.database)
        provision(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        tok_a = 'a' * 64
        tok_b = 'b' * 64
        sql(f"""BEGIN;
          UPDATE account_platform.accounts SET state='active';
          INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{a}','{tok_a}',clock_timestamp()+interval '2 hours'),
                   ('{uuid.uuid4()}','{b}','{tok_b}',clock_timestamp()+interval '2 hours');
          COMMIT;""", self.database)

        def as_rt(stmt):
            return sql(f"SET ROLE ourspace_runtime; {stmt}", self.database)

        # Create M03 collection + M02 album via runtime, plus a visible trashed album for contrast
        col_id = as_rt(
            f"""SELECT app_internal.write_food_places('{tok_a}','{uuid.uuid4()}',
            '{{"op":"list.create","name":"OP01 Hidden List","description":"keep in db","wishlist":false}}'::jsonb);"""
        )
        as_rt(
            f"""SELECT app_internal.write_food_places('{tok_a}','{uuid.uuid4()}',
            '{{"op":"list.trash","id":"{col_id}","version":1,"confirmed":true}}'::jsonb);"""
        )
        col_trash = sql(f"SELECT id FROM account_platform.trashed_items WHERE source_id='{col_id}' AND state='trashed';", self.database)
        alb_hidden = as_rt(f"SELECT app_internal.register_album('{tok_a}','{uuid.uuid4()}','OP01 Hidden Album',NULL);")
        alb_hidden_trash = as_rt(f"SELECT app_internal.trash_album('{tok_a}','{uuid.uuid4()}','{alb_hidden}',1,true);")
        alb_visible = as_rt(f"SELECT app_internal.register_album('{tok_a}','{uuid.uuid4()}','OP01 Visible Trash',NULL);")
        alb_visible_trash = as_rt(f"SELECT app_internal.trash_album('{tok_a}','{uuid.uuid4()}','{alb_visible}',1,true);")

        # Age hidden candidates past 720h and hide via OP-01 hide_trashed_item
        sql(f"""UPDATE account_platform.trashed_items
          SET trashed_at=clock_timestamp()-interval '32 days', expires_at=clock_timestamp()-interval '2 days'
          WHERE id IN ('{col_trash}','{alb_hidden_trash}');""", self.database)
        hide_cmd_1 = str(uuid.uuid4())
        self.assertEqual(as_rt(f"SELECT app_internal.hide_trashed_item('{tok_a}','{hide_cmd_1}','{col_trash}');"), col_trash)
        self.assertEqual(as_rt(f"SELECT app_internal.hide_trashed_item('{tok_a}','{uuid.uuid4()}','{alb_hidden_trash}');"), alb_hidden_trash)

        # (a) DB rows remain intact (PO V1.0 OP-01: no physical purge)
        self.assertEqual(sql(f"SELECT count(*) FROM food_places.collections WHERE id='{col_id}';", self.database), '1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.albums WHERE id='{alb_hidden}';", self.database), '1')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{col_id}','{alb_hidden}');", self.database), '2')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.trashed_items WHERE id IN ('{col_trash}','{alb_hidden_trash}') AND state='trashed' AND hidden_at IS NOT NULL;", self.database), '2')

        # (b) M03 collections list excludes hidden trashed collection
        cols_json = json.loads(as_rt(f"""SELECT app_internal.read_food_places('{tok_a}','{{"view":"collections"}}'::jsonb);"""))
        col_ids = [item['id'] for item in cols_json['lists']]
        self.assertNotIn(col_id, col_ids)

        # (c) Live export trashSummary excludes hidden items but keeps visible trashed album
        exp_job = as_rt(f"SELECT app_internal.create_export_job('{tok_a}','{uuid.uuid4()}','personal');")
        bundle = json.loads(as_rt(f"SELECT app_internal.download_export_job('{tok_a}','{exp_job}');"))
        trash_summary_ids = {t['id'] for t in bundle['trashSummary']}
        self.assertNotIn(col_trash, trash_summary_ids)
        self.assertNotIn(alb_hidden_trash, trash_summary_ids)
        self.assertIn(alb_visible_trash, trash_summary_ids)

        # (d) Privacy Inspector reports can_restore=False for hidden items, True for visible trashed album
        insp_hidden = json.loads(as_rt(f"SELECT row_to_json(t) FROM app_internal.inspect_effective_resource_access('{tok_a}','{col_id}') t;"))
        self.assertFalse(insp_hidden['can_restore'])
        insp_alb_hidden = json.loads(as_rt(f"SELECT row_to_json(t) FROM app_internal.inspect_effective_resource_access('{tok_a}','{alb_hidden}') t;"))
        self.assertFalse(insp_alb_hidden['can_restore'])
        insp_alb_vis = json.loads(as_rt(f"SELECT row_to_json(t) FROM app_internal.inspect_effective_resource_access('{tok_a}','{alb_visible}') t;"))
        self.assertTrue(insp_alb_vis['can_restore'])

        # (e) restore/list APIs reject or exclude hidden items
        for hidden_tid in (col_trash, alb_hidden_trash):
            with self.assertRaises(subprocess.CalledProcessError):
                as_rt(f"SELECT app_internal.restore_trashed_item('{tok_a}','{uuid.uuid4()}','{hidden_tid}');")
            self.assertEqual(as_rt(f"SELECT count(*) FROM app_internal.list_trashed_items('{tok_a}') WHERE id='{hidden_tid}';"), '0')
            self.assertEqual(as_rt(f"SELECT count(*) FROM app_internal.list_trashed_items_with_status('{tok_a}') WHERE id='{hidden_tid}';"), '0')

        # (f) Runtime cannot execute legacy physical purge functions
        for sig in ('purge_trashed_item(text,uuid,uuid)', 'purge_expired_trashed_items(text)', 'm08_purge_trash(text,uuid,uuid)'):
            self.assertEqual(as_rt(f"SELECT has_function_privilege('app_internal.{sig}','execute');"), 'f')

        # (g) Invalid session raises 42501 denied; command conflict returns 22023 command conflict
        with self.assertRaises(subprocess.CalledProcessError) as denied_err:
            as_rt(f"SELECT app_internal.hide_trashed_item('{'z'*64}','{uuid.uuid4()}','{alb_visible_trash}');")
        self.assertIn('denied', denied_err.exception.stderr.lower())

        def conflict_call(target_tid):
            try:
                as_rt(f"SELECT app_internal.hide_trashed_item('{tok_a}','{hide_cmd_1}','{target_tid}');")
                return 'ok'
            except subprocess.CalledProcessError as exc:
                return exc.stderr

        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(conflict_call, [col_trash, alb_visible_trash]))
        self.assertIn('ok', outcomes)
        conflict_err = [o for o in outcomes if o != 'ok'][0]
        self.assertIn('command conflict', conflict_err.lower())
