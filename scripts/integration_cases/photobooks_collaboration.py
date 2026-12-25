from .db_common import (
    ROOT,
    base64,
    hashlib,
    json,
    migrate,
    secrets,
    seed,
    sql,
    subprocess,
    uuid,
)


class PhotobooksCollaborationCases:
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
