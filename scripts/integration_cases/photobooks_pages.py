from .db_common import (
    hashlib,
    json,
    migrate,
    secrets,
    seed,
    sql,
    subprocess,
    uuid,
)


class PhotobooksPagesCases:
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
