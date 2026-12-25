from .db_common import (
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class PhotobooksPublicationCases:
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
