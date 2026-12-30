from .db_common import (
    ThreadPoolExecutor,
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class MediaItemsCases:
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

    def test_m02_active_grant_precedence_and_dependency_summary(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
                   ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour');""",self.database)
        def make_space(space_id):
            inv=str(uuid.uuid4())
            sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{inv}','{owner}',encode(sha256(convert_to('{inv}','UTF8')),'hex'));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{inv}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{inv}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space_id}','{inv}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space_id}','{owner}',1),('{space_id}','{partner}',2);
COMMIT;""",self.database)
        # Ensure S1 UUID sorts before S2 UUID to reproduce the M02-REV-02 bug.
        s1='00000000-0000-4000-8000-000000000001'
        s2='ffffffff-ffff-4000-8000-ffffffffffff'
        make_space(s1)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Grant precedence','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        album=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Precedence album',NULL);",self.database)
        frozen_only=sql(f"SELECT app_internal.register_album(repeat('a',64),'{uuid.uuid4()}','Frozen only album',NULL);",self.database)
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download)
            VALUES (gen_random_uuid(),'{media}','{owner}','{partner}','{s1}','editor',true),
                   (gen_random_uuid(),'{album}','{owner}','{partner}','{s1}','editor',false),
                   (gen_random_uuid(),'{frozen_only}','{owner}','{partner}','{s1}','editor',false);""",self.database)
        sql(f"""BEGIN;
INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{s1}','{owner}',now());
UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{s1}';
UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{s1}';
COMMIT;""",self.database)
        # When only S1 (frozen within 30d) exists, read/download stays allowed while writes stay fenced.
        self.assertEqual(sql(f"SELECT app_internal.media_actor_can_export('{partner}','{media}');",self.database),'t')
        self.assertEqual(sql(f"SELECT can_edit FROM app_internal.read_album_detail(repeat('a',64),'{frozen_only}');",self.database),'f')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.trash_album(repeat('a',64),'{uuid.uuid4()}','{frozen_only}',1,true);",self.database)
        # Reconnect in S2 (active) with viewer + can_download=false (M02-REV-01 + M02-REV-02).
        make_space(s2)
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download)
            VALUES (gen_random_uuid(),'{media}','{owner}','{partner}','{s2}','viewer',false),
                   (gen_random_uuid(),'{album}','{owner}','{partner}','{s2}','editor',false);""",self.database)
        self.assertEqual(sql(f"SELECT app_internal.media_actor_can_export('{partner}','{media}');",self.database),'f')
        self.assertEqual(sql(f"SELECT app_internal.media_can_download_original(repeat('b',64),'{media}');",self.database),'f')
        row=json.loads(sql(f"SELECT row_to_json(t)::text FROM app_internal.media_gallery_page(repeat('b',64),NULL,NULL,false,NULL,NULL,NULL,NULL,NULL,NULL,'UTC',NULL,NULL,NULL,'uploaded',NULL,NULL,NULL,NULL,true) t WHERE t.id='{media}';",self.database))
        self.assertEqual(row['access_role'],'viewer')
        self.assertEqual(row['can_download'],False)
        self.assertEqual(sql(f"SELECT can_edit FROM app_internal.read_album_detail(repeat('a',64),'{album}');",self.database),'t')
        editable=sql(f"SELECT count(*) FROM app_internal.list_editable_album_choices(repeat('a',64),NULL) WHERE id='{album}';",self.database)
        self.assertEqual(editable,'1')
        # lock_album_edit / lock_media_edit / add_media_to_album_decision must pick active S2.
        sql(f"SELECT app_internal.lock_album_edit(repeat('a',64),'{album}');",self.database)
        sql(f"SELECT app_internal.lock_media_edit(repeat('a',64),'{media}');",self.database)
        sql(f"SELECT app_internal.add_media_to_album_decision(repeat('a',64),'{uuid.uuid4()}','{album}','{media}','private',NULL,true,false);",self.database)
        # M02-REV-02: mark S1 archived and verify frozen_only becomes editable/trashable again.
        sql(f"UPDATE account_platform.couple_spaces SET state='archived' WHERE id='{s1}';",self.database)
        self.assertEqual(sql(f"SELECT can_edit FROM app_internal.read_album_detail(repeat('a',64),'{frozen_only}');",self.database),'t')
        sql(f"SELECT app_internal.trash_album(repeat('a',64),'{uuid.uuid4()}','{frozen_only}',1,true);",self.database)
        # Trash/restore active-context album and media must succeed.
        sql(f"SELECT app_internal.trash_album(repeat('a',64),'{uuid.uuid4()}','{album}',(SELECT version FROM media_library.albums WHERE id='{album}'),true);",self.database)
        sql(f"SELECT app_internal.trash_media(repeat('a',64),'{uuid.uuid4()}','{media}',(SELECT version FROM media_library.media WHERE id='{media}'),true);",self.database)
        # M02-REV-04: revoked link must not warn; active link to trashed Photobook must warn.
        dep_media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Dependency media','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        event=sql(f"SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Removed event','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        usage=sql(f"SELECT app_internal.register_media_usage_link(repeat('a',64),'{uuid.uuid4()}','{dep_media}',NULL,'M05','{event}','{uuid.uuid4()}','event',true);",self.database)
        sql(f"SELECT app_internal.revoke_media_usage_link(repeat('a',64),'{uuid.uuid4()}','{usage}',true);",self.database)
        sql(f"SELECT app_internal.trash_calendar_event(repeat('a',64),'{uuid.uuid4()}','{event}',1,'event',true);",self.database)
        book=sql(f"SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Trashed book',NULL,'portrait');",self.database)
        page_id=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}';",self.database)
        sql(f"SELECT app_internal.place_photobook_page_media(repeat('a',64),'{uuid.uuid4()}','{book}','{page_id}',1,'{uuid.uuid4()}','{dep_media}',NULL,true);",self.database)
        sql(f"SELECT app_internal.trash_photobook(repeat('a',64),'{uuid.uuid4()}','{book}',(SELECT version FROM photobooks.photobooks WHERE id='{book}'),true);",self.database)
        summary=json.loads(sql(f"SELECT row_to_json(s)::text FROM app_internal.media_dependency_summary(repeat('a',64),'{dep_media}') s;",self.database))
        self.assertNotIn('event',summary['missing_types'])
        self.assertIn('photobook_page',summary['missing_types'])
