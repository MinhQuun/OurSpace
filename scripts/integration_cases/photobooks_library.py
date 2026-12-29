from .db_common import (
    ROOT,
    ThreadPoolExecutor,
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class PhotobooksLibraryCases:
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
        sql(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '1 second' WHERE id='{expired_item}';",self.database)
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
        sql(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '1 second' WHERE id='{blocked_item}';",self.database)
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
