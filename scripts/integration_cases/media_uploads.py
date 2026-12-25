from .db_common import (
    ThreadPoolExecutor,
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class MediaUploadsCases:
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
