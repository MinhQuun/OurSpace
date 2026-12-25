from .db_common import (
    Barrier,
    ThreadPoolExecutor,
    hashlib,
    json,
    migrate,
    secrets,
    seed,
    sql,
    subprocess,
    uuid,
)


class PhotobooksCanvasCases:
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
