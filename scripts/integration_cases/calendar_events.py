from .db_common import (
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class CalendarEventsCases:
    def test_duplicate_command_cannot_create_second_event(self):
        migrate(database=self.database)
        seed(self.database)
        sql('BEGIN;' + self.command_and_event() + 'COMMIT;', self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql('BEGIN;' + self.command_and_event() + 'COMMIT;', self.database)
        for table in ['command_receipts', 'outbox', 'audit_events']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};', self.database), '1')

    def test_m05_canonical_event_timing_acl_and_idempotency(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='calendar_event_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.list_calendar_events(text,date,date),app_internal.read_calendar_event_detail(text,uuid),app_internal.set_calendar_event_attendance(text,uuid,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def register(token='a',command_id=command,title='Anniversary',all_day='true',start_date='2026-02-28',time_zone='NULL',start_local='NULL',start_at='NULL',offset='NULL'):
            return sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('{token}',64),'{command_id}','{title}','anniversary',NULL,'tentative',{all_day},'{start_date}'::date,NULL,{time_zone},{start_local},{start_at},{offset}::smallint,NULL,NULL,NULL);",self.database)
        event=register()
        self.assertEqual(register(),event)
        with self.assertRaises(subprocess.CalledProcessError): register(token='z',command_id=str(uuid.uuid4()))
        self.assertEqual(sql(f"SELECT is_all_day::text||'|'||start_date::text||'|'||coalesce(time_zone,'NULL')||'|'||coalesce(start_at::text,'NULL') FROM couple_calendar.events WHERE id='{event}';",self.database),'true|2026-02-28|NULL|NULL')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE module='M05' AND command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M05' AND command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): register(title='Changed retry')
        with self.assertRaises(subprocess.CalledProcessError): register(command_id=str(uuid.uuid4()),all_day='false',time_zone="'Asia/Ho_Chi_Minh'",start_local="'2026-01-15 19:30'::timestamp",start_at="'2026-01-15 12:30:00+00'::timestamptz",offset='360',start_date='2026-01-15')
        timed=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Dinner','couple_date',NULL,'confirmed',false,'2026-01-15'::date,NULL,'Asia/Ho_Chi_Minh','2026-01-15 19:30'::timestamp,'2026-01-15 12:30:00+00'::timestamptz,420::smallint,NULL,NULL,NULL);",self.database)
        self.assertEqual(sql(f"SELECT start_at='2026-01-15 12:30:00+00'::timestamptz AND start_local='2026-01-15 19:30'::timestamp AND start_offset_minutes=420 FROM couple_calendar.events WHERE id='{timed}';",self.database),'t')
        def listing(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(e),'[]') FROM app_internal.list_calendar_events(repeat('{token}',64),'2026-01-01'::date,'2026-12-31'::date) e;",self.database))
        self.assertEqual({entry['id'] for entry in listing()},{event,timed})
        self.assertEqual(listing('b'),[])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"DELETE FROM account_platform.resources WHERE id='{event}';",self.database)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{event}','{owner}','{partner}','{space}','viewer');
COMMIT;""",self.database)
        self.assertIn(event,{entry['id'] for entry in listing('b')})
        # Read sharing is not an attendance invitation.
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.invite_calendar_participant(text,uuid,uuid,boolean) TO {role};",self.database)
        for participant in [owner,partner]:
            sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('a',64),'{event}','{participant}',true);",self.database)
        partner_detail=json.loads(sql(f"SET ROLE {role}; SELECT row_to_json(e) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}') e;",self.database))
        self.assertEqual({person['response'] for person in partner_detail['attendees']},{'no_response'})
        self.assertEqual(sum(person['is_self'] for person in partner_detail['attendees']),1)
        self.assertEqual(sum(person['is_owner'] for person in partner_detail['attendees']),1)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database),'going')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','maybe');",self.database),'maybe')
        partner_detail=json.loads(sql(f"SET ROLE {role}; SELECT row_to_json(e) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}') e;",self.database))
        self.assertEqual({person['response'] for person in partner_detail['attendees'] if person['is_self']},{'maybe'})
        self.assertEqual({person['response'] for person in partner_detail['attendees'] if person['is_owner']},{'no_response'})
        sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('a',64),'{event}','{partner}',true);",self.database)
        self.assertEqual(sql(f"SELECT response FROM couple_calendar.event_attendance WHERE event_id='{event}' AND participant_id='{partner}';",self.database),'maybe')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('b',64),'{event}','{owner}',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('a',64),'{event}',NULL);",self.database)
        self.assertEqual(sql(f"SELECT version::text FROM account_platform.resources WHERE id='{event}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM couple_calendar.event_attendance;",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';",self.database)
        self.assertEqual(listing('b'),[])
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)

        # Regranting read access must not resurrect an old invitation or answer.
        renewed_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{renewed_grant}','{event}','{owner}','{partner}','{space}','viewer');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('b',64),'{event}','going');",self.database)
        sql(f"SET ROLE {role}; SELECT app_internal.invite_calendar_participant(repeat('a',64),'{event}','{partner}',true);",self.database)
        self.assertEqual(sql(f"SELECT response FROM couple_calendar.event_attendance WHERE event_id='{event}' AND participant_id='{partner}';",self.database),'no_response')
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';",self.database)
        for token in ['a','b']:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_attendance(repeat('{token}',64),'{event}','going');",self.database)

    def test_m05_event_cancel_is_versioned_confirmed_and_idempotent(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='calendar_cancel_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.cancel_calendar_event(text,uuid,uuid,bigint,text,boolean),app_internal.list_calendar_event_revisions(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Cancel me','personal',NULL,'confirmed',true,'2026-01-10'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        command=str(uuid.uuid4())
        cancel=f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{command}','{event}',1,'event',true);"
        self.assertEqual(sql(cancel,self.database),'2')
        self.assertEqual(sql(cancel,self.database),'2')
        self.assertEqual(sql(f"SELECT status||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'cancelled|2')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_revisions WHERE event_id='{event}';",self.database),'2')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT string_agg(action,',' ORDER BY revision) FROM app_internal.list_calendar_event_revisions(repeat('a',64),'{event}');",self.database),'created,cancelled')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_revisions(repeat('b',64),'{event}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{uuid.uuid4()}','{event}',1,'event',true);",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{uuid.uuid4()}','{event}',2,'event',false);",self.database)

    def test_m05_event_history_loads_on_open_and_filters_current_access(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
          VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
                 ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour');""",self.database)
        role='calendar_history_probe_'+uuid.uuid4().hex
        sql(f"""CREATE ROLE {role} NOLOGIN;
          GRANT USAGE ON SCHEMA app_internal TO {role};
          GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),
            app_internal.cancel_calendar_event(text,uuid,uuid,bigint,text,boolean),
            app_internal.calendar_event_history(text,uuid) TO {role};""",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','History event','personal',NULL,'confirmed',true,'2028-01-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        history=f"SET ROLE {role}; SELECT kind||'|'||actor_role||'|'||action FROM app_internal.calendar_event_history(repeat('a',64),'{event}') ORDER BY occurred_at;"
        self.assertEqual(sql(history,self.database),'event|self|created')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.calendar_event_history(repeat('b',64),'{event}');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.calendar_event_history(repeat('c',64),'{event}');",self.database)
        command=str(uuid.uuid4())
        sql(f"SET ROLE {role}; SELECT app_internal.cancel_calendar_event(repeat('a',64),'{command}','{event}',1,'event',true);",self.database)
        self.assertEqual(sql(history,self.database),'event|self|created\nevent|self|cancelled')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM app_internal.calendar_event_history(repeat('b',64),'{event}');",self.database)

    def test_m05_calendar_preferences_are_private_versioned_and_idempotent(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='calendar_preferences_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_calendar_preferences(text),app_internal.update_calendar_preferences(text,uuid,bigint,text,text,boolean,boolean,boolean,integer[]) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        read=f"SET ROLE {role}; SELECT week_start||'|'||default_view||'|'||show_personal::text||'|'||show_shared::text||'|'||version::text FROM app_internal.read_calendar_preferences(repeat('a',64));"
        self.assertEqual(sql(read,self.database),'monday|month|true|true|0')
        command=str(uuid.uuid4())
        update=f"SET ROLE {role}; SELECT app_internal.update_calendar_preferences(repeat('a',64),'{command}',0,'sunday','agenda',false,true,false,ARRAY[10,60]);"
        self.assertEqual(sql(update,self.database),'1')
        self.assertEqual(sql(update,self.database),'1')
        self.assertEqual(sql(read,self.database),'sunday|agenda|false|true|1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(update.replace("'agenda'","'day'"),self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.read_calendar_preferences(repeat('b',64));",self.database),'0')
