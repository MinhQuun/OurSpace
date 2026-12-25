from .db_common import (
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class PhotobooksDiaryCases:
    def test_m05_diary_reference_rechecks_m01_projection_and_never_copies_source(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour');",self.database)
        role='calendar_diary_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.create_diary_entry_with_metadata(text,uuid,date,text,text,text,text[]),app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),app_internal.unlink_calendar_source(text,uuid,uuid,bigint),app_internal.list_calendar_event_sources(text,uuid),app_internal.list_calendar_event_diary_links(text,uuid),app_internal.list_calendar_linkable_diary_entries(text,uuid),app_internal.calendar_search_context(text,uuid[],date,date) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Diary reference','personal',NULL,'confirmed',true,'2028-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','2028-02-01'::date,'Private entry','body must not leak',NULL,ARRAY[]::text[]);",self.database)
        listing=lambda token: sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_diary_links(repeat('{token}',64),'{event}');",self.database)
        choices=lambda token: sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_linkable_diary_entries(repeat('{token}',64),'{event}');",self.database)
        search_links=lambda token: sql(f"SET ROLE {role}; SELECT coalesce((SELECT jsonb_array_length(links) FROM app_internal.calendar_search_context(repeat('{token}',64),ARRAY['{event}'::uuid],'2028-02-01'::date,'2028-02-01'::date)),0);",self.database)
        self.assertEqual(choices('a'),'1')
        self.assertEqual(choices('b'),'0')
        link=sql(f"SET ROLE {role}; SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{entry}','calendar','event',NULL,1,1);",self.database)
        self.assertEqual(listing('a'),'1')
        self.assertEqual(search_links('a'),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_diary_links(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(search_links('b'),'0')
        invitation,space,event_grant,diary_grant=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
 ('{event_grant}','{event}','{owner}','{partner}','{space}','viewer');
UPDATE photobooks.diary_entries SET status='published',published_at=clock_timestamp(),version=version+1 WHERE id='{entry}';
UPDATE account_platform.resources SET version=version+1 WHERE id='{entry}';
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
 ('{diary_grant}','{entry}','{owner}','{partner}','{space}','viewer');
COMMIT;""",self.database)
        self.assertEqual(listing('b'),'1')
        self.assertEqual(search_links('b'),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT title||'|'||event_date::text FROM app_internal.list_calendar_event_diary_links(repeat('b',64),'{event}');",self.database),'Private entry|2028-02-01')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{diary_grant}';",self.database)
        self.assertEqual(listing('b'),'0')
        self.assertEqual(search_links('b'),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.unlink_calendar_source(repeat('a',64),'{uuid.uuid4()}','{link}',1);",self.database),'2')
        self.assertEqual(sql(f"SELECT ((EXISTS(SELECT FROM couple_calendar.events WHERE id='{event}') AND EXISTS(SELECT FROM photobooks.diary_entries WHERE id='{entry}'))::int);",self.database),'1')

    def test_m01_diary_timeline_sharing_history_and_lifecycle(self):
        migrate(database=self.database)
        sql(r"""
DO $test$
DECLARE
  uid uuid:=gen_random_uuid();
  partner uuid:=gen_random_uuid();
  invitation uuid:=gen_random_uuid();
  space_id_value uuid:=gen_random_uuid();
  a text:=md5(uid::text)||md5(uid::text);
  b text:=md5(partner::text)||md5(uid::text);
  entry uuid;
  cmd uuid:=gen_random_uuid();
  target jsonb;
  item uuid;
  media_id_value uuid;
  page_one jsonb;
  page_two jsonb;
BEGIN
  INSERT INTO account_platform.accounts(id,state) VALUES(uid,'active');
  INSERT INTO account_platform.accounts(id,state) VALUES(partner,'active');
  INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
    VALUES(invitation,uid,md5(partner::text)||md5(partner::text));
  UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=partner,accepted_at=clock_timestamp() WHERE id=invitation;
  UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=invitation;
  INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES(space_id_value,invitation);
  INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES(space_id_value,uid,1),(space_id_value,partner,2);
  INSERT INTO account_platform.sessions(id,account_id,token_hash,created_at,expires_at)
    VALUES(gen_random_uuid(),uid,a,statement_timestamp(),clock_timestamp()+interval '1 hour'),
      (gen_random_uuid(),partner,b,statement_timestamp(),clock_timestamp()+interval '1 hour');
  entry:=app_internal.create_diary_entry_with_metadata(a,gen_random_uuid(),'2021-01-12','Private text','First version','Happy',ARRAY['trip']);
  target:=jsonb_build_object('entryId',entry);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,target)) THEN RAISE EXCEPTION 'Draft leaked'; END IF;
  BEGIN
    PERFORM app_internal.change_diary_access(a,cmd,entry,1,'share',space_id_value,NULL,true);
    RAISE EXCEPTION 'Shared an unpublished draft';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  PERFORM app_internal.publish_diary_entry(a,gen_random_uuid(),entry,1);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,'{"query":"Private text"}')) THEN RAISE EXCEPTION 'Private result leaked'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,2,'place',NULL,'Da Lat',true);
  PERFORM app_internal.change_diary_access(a,cmd,entry,3,'share',space_id_value,NULL,true);
  PERFORM app_internal.change_diary_access(a,cmd,entry,3,'share',space_id_value,NULL,true);
  IF (SELECT count(*) FROM app_internal.browse_diary(b,
    '{"from":"2021-01-01","to":"2021-01-31","tag":"TRIP","mood":"happy","place":"lat","author":"partner","query":"first","access":"shared"}'))<>1
    OR (SELECT result->>'version' FROM app_internal.browse_diary(b,target) result) IS DISTINCT FROM '4'
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,'{"from":"2022-01-01"}')) THEN RAISE EXCEPTION 'Diary filters failed'; END IF;
  BEGIN
    PERFORM app_internal.change_diary_access(b,gen_random_uuid(),entry,4,'archive',NULL,NULL,true);
    RAISE EXCEPTION 'Viewer archived entry';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM app_internal.update_diary_entry_with_metadata(a,gen_random_uuid(),entry,4,'2021-01-12','Updated','New text','Happy',ARRAY['trip']);
  IF EXISTS(SELECT FROM app_internal.read_diary_history(b,entry,NULL))
    OR NOT EXISTS(SELECT FROM app_internal.read_diary_history(a,entry,NULL) h WHERE h->>'body'='First version')
    THEN RAISE EXCEPTION 'History boundary failed'; END IF;
  BEGIN
    PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,4,'revoke',NULL,NULL,true);
    RAISE EXCEPTION 'Stale write accepted';
  EXCEPTION WHEN serialization_failure THEN NULL; END;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,5,'revoke',NULL,NULL,true);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,target)) THEN RAISE EXCEPTION 'Revoked entry leaked'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,6,'share',space_id_value,NULL,true);
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,7,'archive',NULL,NULL,true);
  IF EXISTS(SELECT FROM app_internal.list_diary_entries_editor_page(a,NULL,NULL,100))
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,target)) OR EXISTS(SELECT FROM app_internal.browse_diary(a,'{}'))
    THEN RAISE EXCEPTION 'Archive visible on active Timeline'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,8,'unarchive',NULL,NULL,true);
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,9,'trash',NULL,NULL,true);
  SELECT id INTO item FROM app_internal.list_trashed_items(a) WHERE source_id=entry;
  IF item IS NULL OR EXISTS(SELECT FROM app_internal.browse_diary(a,target))
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,'{"status":"trashed"}'))
    THEN RAISE EXCEPTION 'Trash visibility error'; END IF;
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,10,'restore',NULL,NULL,true);
  IF EXISTS(SELECT FROM app_internal.browse_diary(b,target)) OR EXISTS(SELECT FROM app_internal.list_trashed_items(a) WHERE source_id=entry)
    OR (SELECT e.status FROM photobooks.diary_entries e WHERE e.id=entry AND e.version=11) IS DISTINCT FROM 'published'
    THEN RAISE EXCEPTION 'Restore state error'; END IF;
  media_id_value:=app_internal.register_media(a,gen_random_uuid(),'Hidden photo','image/png','media',gen_random_uuid(),3,repeat('a',64));
  PERFORM app_internal.attach_diary_media(a,gen_random_uuid(),entry,11,media_id_value,NULL);
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,12,'share',space_id_value,NULL,true);
  IF (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(b,target) data) IS DISTINCT FROM 0
    OR (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(a,target) data) IS DISTINCT FROM 1
    THEN RAISE EXCEPTION 'Private attachment leaked or missing for owner'; END IF;
  INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),media_id_value,uid,partner,space_id_value,'viewer');
  IF (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(b,target) data) IS DISTINCT FROM 1
    THEN RAISE EXCEPTION 'Authorized attachment missing'; END IF;
  UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=media_id_value;
  IF (SELECT jsonb_array_length(data->'media') FROM app_internal.browse_diary(b,target) data) IS DISTINCT FROM 0
    THEN RAISE EXCEPTION 'Revoked attachment leaked'; END IF;
  FOR n IN 1..28 LOOP
    PERFORM app_internal.create_diary_entry_with_metadata(a,gen_random_uuid(),'2020-04-02','Batch '||n,'body',NULL,'{}');
  END LOOP;
  SELECT jsonb_agg(data) INTO page_one FROM app_internal.browse_diary(a,'{"query":"batch","sort":"created"}') data;
  SELECT jsonb_agg(data) INTO page_two FROM app_internal.browse_diary(a,jsonb_build_object(
    'query','batch','sort','created','before',page_one#>>'{24,sortKey}','beforeId',page_one#>>'{24,id}')) data;
  IF jsonb_array_length(page_one) IS DISTINCT FROM 26 OR jsonb_array_length(page_two) IS DISTINCT FROM 3
    OR page_one#>>'{25,id}' IS DISTINCT FROM page_two#>>'{0,id}'
    OR EXISTS(SELECT FROM app_internal.browse_diary(b,'{"query":"batch"}'))
    THEN RAISE EXCEPTION 'Cursor continuity or private search failed'; END IF;
  IF has_table_privilege('ourspace_runtime','photobooks.diary_entry_history','SELECT') THEN
    RAISE EXCEPTION 'Runtime history table access'; END IF;
  -- Exercise the existing platform retention boundary using fixture timestamps.
  PERFORM app_internal.change_diary_access(a,gen_random_uuid(),entry,13,'trash',NULL,NULL,true);
  SELECT id INTO item FROM app_internal.list_trashed_items(a) WHERE source_id=entry;
  BEGIN
    PERFORM app_internal.purge_trashed_item(a,gen_random_uuid(),item);
    RAISE EXCEPTION 'Early removal should not succeed';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  UPDATE account_platform.trashed_items SET trashed_at=clock_timestamp()-interval '32 days',
    expires_at=clock_timestamp()-interval '1 hour' WHERE id=item;
  PERFORM app_internal.purge_expired_trashed_items(a);
  IF EXISTS(SELECT FROM photobooks.diary_entries WHERE id=entry)
    OR EXISTS(SELECT FROM photobooks.diary_entry_history WHERE entry_id=entry)
    OR NOT EXISTS(SELECT FROM media_library.media_usage_links WHERE consumer_resource_id=entry
      AND media_id=media_id_value AND revoked_at IS NOT NULL AND revoked_by=uid)
    OR NOT EXISTS(SELECT FROM media_library.media WHERE id=media_id_value)
    OR NOT EXISTS(SELECT FROM app_internal.binary_objects WHERE resource_id=media_id_value AND purpose='original')
    THEN RAISE EXCEPTION 'Expired Diary release affected source media or kept old history'; END IF;
END;
$test$;
""", self.database)

    def test_m01_diary_private_owner_event_date_and_version_conflicts(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.list_diary_entries(text),app_internal.read_diary_entry(text,uuid),app_internal.update_diary_entry(text,uuid,uuid,bigint,date,text,text),app_internal.publish_diary_entry(text,uuid,uuid,bigint) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        create=f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{command}','2026-06-18'::date,'Anniversary','A private memory');"
        entry=sql(create,self.database)
        self.assertEqual(sql(create,self.database),entry)
        self.assertEqual(sql(f"SELECT event_date::text||'|'||status||'|'||version::text FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'2026-06-18|draft|1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE module='M01' AND command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M01' AND command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_diary_entries(repeat('a',64));",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_diary_entries(repeat('b',64));",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_diary_entry(repeat('b',64),'{entry}');",self.database),'0')
        update_command=str(uuid.uuid4())
        update=f"SET ROLE {role}; SELECT app_internal.update_diary_entry(repeat('a',64),'{update_command}','{entry}',1,'2026-06-19'::date,'Anniversary','Updated memory');"
        self.assertEqual(sql(update,self.database),'2')
        self.assertEqual(sql(update,self.database),'2')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry(repeat('a',64),'{uuid.uuid4()}','{entry}',1,'2026-06-20'::date,'Stale','Should not overwrite');",self.database)
        blank=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2026-06-18'::date,NULL,'');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.publish_diary_entry(repeat('a',64),'{uuid.uuid4()}','{blank}',1);",self.database)
        self.assertEqual(sql(f"SELECT status FROM photobooks.diary_entries WHERE id='{blank}';",self.database),'draft')
        publish_command=str(uuid.uuid4())
        published=sql(f"SET ROLE {role}; SELECT app_internal.publish_diary_entry(repeat('a',64),'{publish_command}','{entry}',2);",self.database)
        self.assertEqual(published,'3')
        self.assertEqual(sql(f"SELECT status='published' AND published_at IS NOT NULL FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry(repeat('b',64),'{uuid.uuid4()}','{entry}',3,'2026-06-20'::date,'Unauthorized','No');",self.database)

    def test_m01_diary_authoring_metadata_is_owner_scoped_versioned_and_retryable(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_authoring_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry_with_metadata(text,uuid,date,text,text,text,text[]),app_internal.update_diary_entry_with_metadata(text,uuid,uuid,bigint,date,text,text,text,text[]),app_internal.read_diary_entry_editor(text,uuid),app_internal.list_diary_entries_editor_page(text,date,uuid,integer) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        create=f"SET ROLE {role}; SELECT app_internal.create_diary_entry_with_metadata(repeat('a',64),'{command}','2020-02-14'::date,'Anniversary','**A memory**','Joyful',ARRAY['anniversary','trip']);"
        entry=sql(create,self.database)
        self.assertEqual(sql(create,self.database),entry)
        self.assertEqual(sql(f"SELECT mood||'|'||array_to_string(tags,',')||'|'||version::text FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'Joyful|anniversary,trip|1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT mood||'|'||array_to_string(tags,',') FROM app_internal.read_diary_entry_editor(repeat('a',64),'{entry}');",self.database),'Joyful|anniversary,trip')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_diary_entry_editor(repeat('b',64),'{entry}');",self.database),'0')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT mood||'|'||array_to_string(tags,',') FROM app_internal.list_diary_entries_editor_page(repeat('a',64),NULL,NULL,100) WHERE id='{entry}';",self.database),'Joyful|anniversary,trip')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_diary_entries_editor_page(repeat('b',64),NULL,NULL,100) WHERE id='{entry}';",self.database),'0')
        update_command=str(uuid.uuid4())
        update=f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{update_command}','{entry}',1,'2020-02-15'::date,'Anniversary','Edited story','Peaceful',ARRAY['home','family']);"
        self.assertEqual(sql(update,self.database),'2')
        self.assertEqual(sql(update,self.database),'2')
        self.assertEqual(sql(f"SELECT event_date::text||'|'||mood||'|'||array_to_string(tags,',')||'|'||version::text FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'2020-02-15|Peaceful|home,family|2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE actor_id='{owner}' AND command_id='{update_command}' AND action='diary.entry.update';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE actor_id='{owner}' AND command_id='{update_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE actor_id='{owner}' AND command_id='{update_command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',1,'2020-02-16'::date,'Stale','Overwrite','Sad',ARRAY['stale']);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',NULL,'2020-02-16'::date,'Missing version','Overwrite','Sad',ARRAY['missing']);",self.database)
        self.assertEqual(sql(f"SELECT version::text||'|'||body FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'2|Edited story')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('b',64),'{uuid.uuid4()}','{entry}',2,'2020-02-16'::date,'Denied','No','Sad',ARRAY['denied']);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',2,'2020-02-16'::date,'Invalid','No','Sad',ARRAY['trip',' Trip ']);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.update_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','{entry}',2,'2020-02-16'::date,'Invalid','No',repeat('x',201),ARRAY[]::text[]);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM photobooks.diary_entries;",self.database)

    def test_m01_diary_cursor_pagination_reaches_all_entries_without_gaps(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='diary_cursor_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.list_diary_entries_page(text,date,uuid,integer) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        sql(f"SET ROLE {role}; DO $entries$ DECLARE item integer; BEGIN FOR item IN 1..205 LOOP PERFORM app_internal.create_diary_entry(repeat('a',64),gen_random_uuid(),'2026-06-18'::date,item::text,'History item'); END LOOP; END $entries$;",self.database)
        def page(before_date=None,before_id=None):
            date_sql='NULL' if before_date is None else f"'{before_date}'::date"
            id_sql='NULL' if before_id is None else f"'{before_id}'::uuid"
            result=sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(items)),'[]'::json) FROM app_internal.list_diary_entries_page(repeat('a',64),{date_sql},{id_sql},100) items;",self.database)
            return json.loads(result)
        first=page()
        self.assertEqual(len(first),101)
        first_cursor=first[99]
        second=page(first_cursor['event_date'],first_cursor['id'])
        self.assertEqual(len(second),101)
        second_cursor=second[99]
        third=page(second_cursor['event_date'],second_cursor['id'])
        self.assertEqual(len(third),5)
        visible=[*first[:100],*second[:100],*third]
        identifiers=[item['id'] for item in visible]
        self.assertEqual(len(identifiers),205)
        self.assertEqual(len(set(identifiers)),205)
        self.assertTrue(all(visible[index]['id']>visible[index+1]['id'] for index in range(len(visible)-1)))

    def test_m01_diary_media_links_publish_and_unlink(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Diary source','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        role='diary_media_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.publish_diary_entry(text,uuid,uuid,bigint),app_internal.attach_diary_media(text,uuid,uuid,bigint,uuid,uuid),app_internal.unlink_diary_media(text,uuid,uuid,bigint,uuid),app_internal.read_diary_media_usage_links(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def create(body=''):
            return sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2026-06-18'::date,NULL,'{body}');",self.database)
        def attach(token,entry,version,command,media_id=media):
            return sql(f"SET ROLE {role}; SELECT usage_id::text||'|'||version::text FROM app_internal.attach_diary_media(repeat('{token}',64),'{command}','{entry}',{version},'{media_id}',NULL);",self.database)
        def links(token,entry):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(x),'[]'::json) FROM app_internal.read_diary_media_usage_links(repeat('{token}',64),'{entry}') x;",self.database))
        draft=create()
        attach_command=str(uuid.uuid4())
        attached=attach('a',draft,1,attach_command)
        usage,version=attached.split('|')
        self.assertEqual((usage,version),tuple(attach('a',draft,1,attach_command).split('|')))
        self.assertEqual(links('a',draft)[0]['media_id'],media)
        self.assertEqual(links('b',draft),[])
        with self.assertRaises(subprocess.CalledProcessError): attach('b',draft,2,str(uuid.uuid4()))
        with self.assertRaises(subprocess.CalledProcessError): attach('a',draft,1,attach_command,uuid.uuid4())
        unlink_command=str(uuid.uuid4())
        unlink=f"SET ROLE {role}; SELECT app_internal.unlink_diary_media(repeat('a',64),'{unlink_command}','{draft}',2,'{usage}');"
        self.assertEqual(sql(unlink,self.database),'3')
        self.assertEqual(sql(unlink,self.database),'3')
        self.assertEqual(links('a',draft),[])
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media WHERE id='{media}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.binary_objects WHERE resource_id='{media}' AND purpose='original';",self.database),'1')
        media_only=create()
        attach('a',media_only,1,str(uuid.uuid4()))
        published=sql(f"SET ROLE {role}; SELECT app_internal.publish_diary_entry(repeat('a',64),'{uuid.uuid4()}','{media_only}',2);",self.database)
        self.assertEqual(published,'3')
        self.assertEqual(sql(f"SELECT status='published' AND length(btrim(body))=0 FROM photobooks.diary_entries WHERE id='{media_only}';",self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.unlink_diary_media(repeat('a',64),'{uuid.uuid4()}','{media_only}',3,'{links('a',media_only)[0]['id']}');",self.database)
        sql(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}';",self.database)
        self.assertEqual(links('a',media_only),[])

    def test_m01_diary_photobook_snapshot_is_independent_and_owner_scoped(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_snapshot_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.register_photobook(text,uuid,text,text,text),app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean),app_internal.read_diary_entry(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2024-05-06','Private source title','Original story');",self.database)
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Snapshot destination',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        command=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{command}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],false);",self.database)
        denied=sql(f"SET ROLE {role}; SELECT id FROM app_internal.read_diary_entry(repeat('b',64),'{entry}');",self.database)
        self.assertEqual(denied,'')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('b',64),'{uuid.uuid4()}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database)
        partner_entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('b',64),'{uuid.uuid4()}','2024-05-07','Partner source','Partner story');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('b',64),'{uuid.uuid4()}','{partner_entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(page_version))
        snapshot=sql(f"SET ROLE {role}; SELECT snapshot_id::text||'|'||page_version FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{command}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database)
        snapshot_id,updated_page_version=snapshot.split('|')
        self.assertEqual(updated_page_version,str(page_version+1))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}' AND action='diary.snapshot.create';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot_id}' AND source_entry_id='{entry}';",self.database),'1')
        original=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertEqual(len(original),1)
        self.assertIn('Private source title',original[0]['text'])
        self.assertIn('Original story',original[0]['text'])
        sql(f"UPDATE photobooks.pages SET content=jsonb_set(content,'{{elements,0,text}}',to_jsonb((content->'elements'->0->>'text')||E'\\nEdited in Page')) WHERE id='{page}';",self.database)
        self.assertEqual(sql(f"SELECT body FROM photobooks.diary_entries WHERE id='{entry}';",self.database),'Original story')
        edited_snapshot=json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database))
        self.assertIn('Edited in Page',edited_snapshot[0]['text'])
        sql(f"UPDATE photobooks.diary_entries SET body='Changed after snapshot',version=version+1 WHERE id='{entry}'; UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{entry}'; DELETE FROM photobooks.diary_entries WHERE id='{entry}';",self.database)
        self.assertEqual(json.loads(sql(f"SELECT content->'elements' FROM photobooks.pages WHERE id='{page}';",self.database)),edited_snapshot)
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE id='{snapshot_id}' AND source_entry_id IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT snapshot_id::text||'|'||page_version FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{command}','{entry}',1,'{book}','{page}',{page_version},ARRAY[]::uuid[],true);",self.database),f"{snapshot_id}|{updated_page_version}")

    def test_m01_diary_snapshot_rejects_media_unreadable_to_page_audience(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='diary_snapshot_acl_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),app_internal.register_photobook(text,uuid,text,text,text),app_internal.register_media(text,uuid,text,text,text,uuid,bigint,text),app_internal.attach_diary_media(text,uuid,uuid,bigint,uuid,uuid),app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        entry=sql(f"SET ROLE {role}; SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2026-06-18','Private memory','Diary image');",self.database)
        book=sql(f"SET ROLE {role}; SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Shared destination',NULL,'portrait');",self.database)
        page=sql(f"SELECT id FROM photobooks.pages WHERE book_id='{book}' ORDER BY page_order LIMIT 1;",self.database)
        media=sql(f"SET ROLE {role}; SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Private image','image/png','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        usage=sql(f"SET ROLE {role}; SELECT usage_id FROM app_internal.attach_diary_media(repeat('a',64),'{uuid.uuid4()}','{entry}',1,'{media}',NULL);",self.database)
        invitation,space=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{book}','{owner}','{partner}','{space}','viewer');
COMMIT;""",self.database)
        page_version=int(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database))
        denied_command=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{denied_command}','{entry}',2,'{book}','{page}',{page_version},ARRAY['{usage}']::uuid[],true);",self.database)
        self.assertEqual(sql(f"SELECT version FROM photobooks.pages WHERE id='{page}';",self.database),str(page_version))
        self.assertEqual(sql(f"SELECT count(*) FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') element WHERE p.id='{page}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND revoked_at IS NULL;",self.database),'0')
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{uuid.uuid4()}','{media}','{owner}','{partner}','{space}','viewer');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'t')
        accepted=sql(f"SET ROLE {role}; SELECT snapshot_id FROM app_internal.create_diary_photobook_snapshot(repeat('a',64),'{uuid.uuid4()}','{entry}',2,'{book}','{page}',{page_version},ARRAY['{usage}']::uuid[],true);",self.database)
        self.assertTrue(accepted)
        self.assertEqual(sql(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{page}' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');",self.database),'t')
        self.check_confirmed_diary_snapshot(entry, book, page, media, usage, owner, partner, space)
