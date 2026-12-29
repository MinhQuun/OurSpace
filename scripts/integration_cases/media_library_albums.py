from .db_common import (
    ThreadPoolExecutor,
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class MediaLibraryAlbumsCases:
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
        sql(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '1 second' WHERE id='{item2}';",self.database)
        expired_media=sql(f"SET ROLE {role}; SELECT app_internal.trash_media(repeat('a',64),'{uuid.uuid4()}','{media}',1,true);",self.database)
        sql(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '1 second' WHERE id='{expired_media}';",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.purge_expired_trashed_items(repeat('a',64));",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.albums WHERE id='{album}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.album_items WHERE album_id='{album}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{expired_media}';",self.database),'trashed')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{media}';",self.database),'t')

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
