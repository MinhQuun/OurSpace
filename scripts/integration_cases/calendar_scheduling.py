from .db_common import (
    ThreadPoolExecutor,
    date,
    json,
    migrate,
    seed,
    sql,
    subprocess,
    time,
    uuid,
)


class CalendarSchedulingCases:
    def test_m05_reminder_dispatch_rechecks_acl_isolates_recipients_and_redacts_linked_sources(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        outsider='10000000-0000-4000-8000-000000000003'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active') ON CONFLICT (id) DO NOTHING;",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES
            ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');
          INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ('{owner}','UTC'),('{partner}','UTC')
            ON CONFLICT (user_id) DO UPDATE SET timezone='UTC';""",self.database)

        def register_due_event(title):
            return sql(f"""WITH t AS (SELECT date_trunc('minute',now())+interval '30 minutes' AS a)
              SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','{title}','couple_date',
                'Secret surprise','confirmed',false,(a AT TIME ZONE 'UTC')::date,NULL,'UTC',a AT TIME ZONE 'UTC',a,
                0::smallint,(a+interval '1 hour') AT TIME ZONE 'UTC',a+interval '1 hour',0::smallint) FROM t;""",self.database)

        event=register_due_event('Private dinner')
        plan,activity=[str(uuid.uuid4()) for _ in range(2)]
        sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id)
          VALUES ('{plan}','M03','date_plan','{owner}'),('{activity}','M04','activity','{owner}');""",self.database)
        for source in [plan,activity]:
            sql(f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{source}','calendar','event',NULL,1,1);",self.database)
        diary=sql(f"SELECT app_internal.create_diary_entry_with_metadata(repeat('a',64),'{uuid.uuid4()}','2028-02-01'::date,'M01 Secret diary title','M01 Secret diary body',NULL,ARRAY[]::text[]);",self.database)
        sql(f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{diary}','calendar','event',NULL,1,1);",self.database)
        media=sql(f"SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','M02 Secret media title','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64));",self.database)
        sql(f"SELECT app_internal.register_media_usage_link(repeat('a',64),'{uuid.uuid4()}','{media}',NULL,'M05','{event}','{uuid.uuid4()}','event',true);",self.database)

        invitation,space,event_grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
          UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
          INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
            VALUES ('{event_grant}','{event}','{owner}','{partner}','{space}','viewer');
          COMMIT;""",self.database)

        day=sql(f"SELECT start_date::text FROM couple_calendar.events WHERE id='{event}';",self.database)
        sql(f"SELECT app_internal.configure_calendar_reminders(repeat('a',64),'{uuid.uuid4()}','{event}','{day}',1,NULL,NULL,NULL,ARRAY[60],true);",self.database)
        sql(f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event}','{day}',1,NULL,NULL,NULL,ARRAY[60],true);",self.database)
        def process(token):
            return sql(f"SELECT app_internal.process_due_calendar_reminders(repeat('{token}',64));",self.database)
        self.assertEqual(process('b'),'1')
        self.assertEqual(process('b'),'0')
        self.assertEqual(process('c'),'0')
        self.assertEqual(process('a'),'1')
        self.assertEqual(process('a'),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE notification_type='calendar_reminder' AND source_module='M05' AND source_id='{event}';",self.database),'2')
        for actor in [owner,partner]:
            self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE notification_type='calendar_reminder' AND recipient_id='{actor}' AND source_id='{event}' AND title_key='calendar.reminder.title' AND body_key='calendar.reminder.body' AND link_href='/calendar/events/{event}' AND dedup_key LIKE 'm05:%';",self.database),'1')
        self.assertEqual(sql(f"""SELECT count(*) FROM account_platform.notifications n
          JOIN couple_calendar.event_reminder_configs c ON n.dedup_key='m05:'||c.id::text AND n.recipient_id=c.recipient_id
          WHERE n.notification_type='calendar_reminder' AND n.source_id='{event}';""",self.database),'2')
        secrets=['Private dinner','Secret surprise','M01 Secret diary title','M01 Secret diary body','M02 Secret media title',plan,activity,diary,media]
        leaked=sql(f"""SELECT count(*) FROM account_platform.notifications n
          WHERE n.notification_type='calendar_reminder' AND n.source_id='{event}'
            AND ({' OR '.join(["position('"+s+"' in row_to_json(n)::text)>0" for s in secrets])});""",self.database)
        self.assertEqual(leaked,'0')
        partner_feed=sql("SELECT coalesce(json_agg(row_to_json(n)),'[]'::json)::text FROM app_internal.read_notifications(repeat('b',64)) n;",self.database)
        self.assertEqual(len(json.loads(partner_feed)),1)
        for secret in secrets:
            self.assertNotIn(secret,partner_feed)
        self.assertEqual(sql("SELECT count(*) FROM app_internal.read_notifications(repeat('c',64));",self.database),'0')
        self.assertEqual(sql(f"SELECT (app_internal.can_read_resource(repeat('b',64),'{event}') AND NOT app_internal.can_read_resource(repeat('b',64),'{plan}'))::int;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_media(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_diary_links(repeat('b',64),'{event}');",self.database),'0')

        plan_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{plan_grant}','{plan}','{owner}','{partner}','{space}','viewer');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'1')
        self.assertEqual(process('b'),'0')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{plan_grant}';",self.database)
        self.assertEqual(sql(f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'0')
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('b',64)) WHERE source_id='{event}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE notification_type='calendar_reminder' AND source_id='{event}';",self.database),'2')

        event2=register_due_event('Second dinner')
        grant2=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant2}','{event2}','{owner}','{partner}','{space}','viewer');",self.database)
        day2=sql(f"SELECT start_date::text FROM couple_calendar.events WHERE id='{event2}';",self.database)
        sql(f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[60],true);",self.database)
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'scheduled')
        sql(f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{grant2}',1,true);",self.database)
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'cancelled')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[120],true);",self.database)
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event2}';",self.database),'0')
        sql(f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{space}','{partner}','viewer',2,true);",self.database)
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'cancelled')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event2}';",self.database),'0')

        sql(f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{event_grant}',1,true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('b',64)) WHERE source_id='{event}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event}' AND hidden_at IS NOT NULL;",self.database),'1')
        sql(f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space}','{partner}','viewer',2,true);",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('b',64)) WHERE source_id='{event}';",self.database),'0')
        self.assertEqual(process('b'),'0')
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'processed')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_notifications(repeat('a',64)) WHERE source_id='{event}';",self.database),'1')
        self.assertEqual(sql("SELECT count(*) FROM couple_calendar.event_source_links WHERE source_module NOT IN ('M01','M03','M04');",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema='special_moments' AND table_name='secret_surprises';",self.database),'1')
        self.assertEqual(sql("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='special_moments';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.notifications WHERE row_to_json(notifications)::text ~* 'M08|reveal|capsule';",self.database),'0')

    def test_m05_anniversary_reminders_respect_zone_access_quiet_hours_and_replay(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        command=str(uuid.uuid4())
        created=sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Together','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database)
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{other}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{other}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{created}','{owner}','{other}','{space}','viewer');
COMMIT;""",self.database)
        def run(statement):
            return sql(statement,self.database)

        for day,policy,expected in [('2027-02-28','feb_28','t'),('2027-03-01','mar_1','t'),
                                    ('2028-02-28','feb_28','f'),('2028-02-29','mar_1','t'),
                                    ('2023-03-01','mar_1','f')]:
            self.assertEqual(run(f"SELECT app_internal.anniversary_matches('2024-02-29',true,'{policy}','{day}');"),expected)
        run(f"UPDATE couple_calendar.anniversaries SET original_date=(now() AT TIME ZONE reference_timezone)::date+1 WHERE id='{created}';")
        def configure(token,days):
            return f"SELECT app_internal.set_anniversary_reminders(repeat('{token}',64),'{uuid.uuid4()}','{created}',0,ARRAY[{days}]);"
        save=configure('b','0,1')
        self.assertEqual(run(save),'t')
        self.assertEqual(run(save),'t')
        with self.assertRaises(subprocess.CalledProcessError):
            run(configure('b','7'))
        self.assertEqual(run(configure('a','0')),'t')
        process="SELECT app_internal.process_anniversary_reminders(repeat('b',64));"
        self.assertEqual(run(process.replace("'b'","'a'")),'0')
        run(f"""INSERT INTO account_platform.notification_preferences(account_id,quiet_hours_enabled,
            quiet_start_minutes,quiet_end_minutes,type_preferences)
            SELECT '{other}',true,(m+1430)%1440,(m+10)%1440,'{{"calendar_defer":true}}'::jsonb
            FROM (SELECT floor(extract(epoch FROM (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::time)/60)::int AS m) t;""")
        self.assertEqual(run(process),'0')
        run(f"UPDATE account_platform.notification_preferences SET quiet_hours_enabled=false WHERE account_id='{other}';")
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(run,[process,process])),['0','1'])
        notifications="SELECT count(*) FROM app_internal.read_notifications(repeat('b',64));"
        self.assertEqual(run(notifications),'1')
        # A revocation holding the owner lock must serialize with the partner save.
        with ThreadPoolExecutor(max_workers=2) as pool:
            revoke=pool.submit(run,f"""BEGIN;
                SELECT id FROM account_platform.accounts WHERE id='{owner}' FOR UPDATE;
                SELECT pg_sleep(1);
                SELECT app_internal.revoke_resource_grant(repeat('a',64),gen_random_uuid(),
                    '{created}','{grant}',1,true);
                COMMIT;""")
            time.sleep(0.2)
            concurrent=pool.submit(run,configure('b','7').replace(",0,ARRAY",",1,ARRAY"))
            revoke.result()
            try:
                self.assertEqual(concurrent.result(),'t')
            except subprocess.CalledProcessError as error:
                self.assertIn('denied',error.stderr)
        self.assertEqual(run(notifications),'0')
        self.assertEqual(run(process),'0')
        self.assertEqual(run("SELECT count(*) FROM app_internal.my_anniversary_reminders(repeat('b',64));"),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            run(save)
        self.assertEqual(run("SELECT days_before FROM app_internal.my_anniversary_reminders(repeat('a',64));"),'{0}')

    def test_m05_link_original_recurrence_keys(self):
        migrate(database=self.database)
        for anchor, rule, days in [
            ('2027-01-04', '{"frequency":"weekly","interval":1,"count":2}', ['2027-01-04', '2027-01-11']),
            ('2027-01-04', '{"frequency":"custom","unit":"week","weekdays":[0,2],"interval":2,"count":3}',
             ['2027-01-05', '2027-01-17', '2027-01-19']),
            ('2027-01-01', '{"frequency":"monthly","interval":1,"weekdays":[1],"weekOfMonth":5,"count":2}',
             ['2027-03-29', '2027-05-31']),
            ('2028-02-29', '{"frequency":"yearly","interval":1,"count":2}', ['2028-02-29', '2029-02-28']),
        ]:
            self.assertEqual(sql(f"""SELECT d::date FROM generate_series('{anchor}'::date,
                '{anchor}'::date+800,interval '1 day') d
                WHERE app_internal.calendar_root_matches('{anchor}','{rule}',d::date);""", self.database).splitlines(), days)

    def test_m05_return_to_previous_reminder_date(self):
        migrate(database=self.database)
        seed(self.database)
        owner = '10000000-0000-4000-8000-000000000001'
        sql(f"""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES(gen_random_uuid(),'{owner}',repeat('a',64),now()+interval '1 hour');""", self.database)
        for processed in [False, True]:
            event = sql("""SELECT app_internal.register_calendar_event(repeat('a',64),gen_random_uuid(),
                'Dinner','personal',NULL,'confirmed',true,'2031-04-01',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);""", self.database)
            for version, day, target in [(1, 1, 2), (2, 2, 1)]:
                sql(f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
                    '{event}','2031-04-0{day}',{version},NULL,'2031-04-0{day} 00:00Z','2031-04-0{day+1} 00:00Z',ARRAY[10],true);""", self.database)
                if version == 1:
                    status = "state='processed',processed_at=now()" if processed else "state='cancelled'"
                    sql(f"UPDATE couple_calendar.event_reminder_configs SET enabled=false,{status} WHERE event_id='{event}';", self.database)
                sql(f"""SELECT app_internal.edit_calendar_event(repeat('a',64),gen_random_uuid(),'{event}',{version},
                    'Dinner','personal',NULL,true,'2031-04-0{target}',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{{}}'::jsonb);""", self.database)
            self.assertEqual(sql(f"""SELECT occurrence_date,state,enabled FROM couple_calendar.event_reminder_configs
                WHERE event_id='{event}' AND (enabled OR processed_at IS NOT NULL);""", self.database),
                '2031-04-01|processed|f' if processed else '2031-04-01|scheduled|t')

    def test_m05_event_edit_is_versioned_and_preserves_reminders(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
                   ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour');""", self.database)
        role='calendar_edit_probe_'+uuid.uuid4().hex
        signature='text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.edit_calendar_event({signature}),app_internal.edit_calendar_event({signature},jsonb),app_internal.calendar_event_attributes(text,uuid),app_internal.register_calendar_event_with_recurrence(text,uuid,text,text,text,text,boolean,date,date,text,timestamp,timestamptz,smallint,timestamp,timestamptz,smallint,jsonb,text),app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean),app_internal.list_calendar_event_revisions(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"""SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}',
            'Dinner','personal',NULL,'confirmed',false,'2028-02-29'::date,NULL,'Europe/Paris',
            '2028-02-29 18:30'::timestamp,'2028-02-29 17:30Z'::timestamptz,60::smallint,
            '2028-02-29 19:30'::timestamp,'2028-02-29 18:30Z'::timestamptz,60::smallint);""",self.database)
        sql(f"""SET ROLE {role}; SELECT app_internal.configure_calendar_reminders(repeat('a',64),'{uuid.uuid4()}',
            '{event}','2028-02-29'::date,1,NULL,'2028-02-29 17:30Z'::timestamptz,'2028-02-29 18:30Z'::timestamptz,ARRAY[60],true);""",self.database)
        command=str(uuid.uuid4())
        edit=f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('a',64),'{command}','{event}',1,
            'Dinner moved','personal','Updated plan',false,'2028-03-01'::date,NULL,'Europe/Paris',
            '2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,
            '2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);"""
        self.assertEqual(sql(edit,self.database),'2')
        self.assertEqual(sql(edit,self.database),'2')
        self.assertEqual(sql(f"SELECT title||'|'||version::text||'|'||start_at::text FROM couple_calendar.events WHERE id='{event}';",self.database),'Dinner moved|2|2028-03-01 18:00:00+00')
        self.assertEqual(sql(f"SELECT state||'|'||enabled::text||'|'||occurrence_date::text||'|'||starts_at::text FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'scheduled|true|2028-03-01|2028-03-01 18:00:00+00')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT string_agg(action,',' ORDER BY revision) FROM app_internal.list_calendar_event_revisions(repeat('a',64),'{event}');",self.database),'created,updated')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(edit.replace(f"'{command}'", f"'{uuid.uuid4()}'"),self.database)

        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{event}','{owner}','{partner}','{space}','editor');
COMMIT;""",self.database)
        editor_command=str(uuid.uuid4())
        editor_edit=f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{editor_command}','{event}',2,
            'Partner edit','personal','Updated by editor',false,'2028-03-01'::date,NULL,'Europe/Paris',
            '2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,
            '2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);"""
        with self.assertRaises(subprocess.CalledProcessError):
            sql(editor_edit[:-2] + """,'{"status":"completed"}'::jsonb);""",self.database)
        editor_edit = editor_edit[:-2] + """,'{"location":"Gallery","status":"tentative"}'::jsonb);"""
        self.assertEqual(sql(editor_edit,self.database),'3')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT location||'|'||shared::text FROM app_internal.calendar_event_attributes(repeat('b',64),'{event}');",self.database),'Gallery|true')
        self.assertEqual(sql(f"SELECT title||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'Partner edit|3')
        self.assertEqual(sql(f"SELECT actor_id::text FROM couple_calendar.event_revisions WHERE event_id='{event}' AND revision=3;",self.database),partner)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{uuid.uuid4()}','{event}',2,
                'Stale edit','personal',NULL,false,'2028-03-01'::date,NULL,'Europe/Paris',
                '2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,
                '2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);""",self.database)
        # Owner and editor opened revision 2. The editor changed details at v3.
        # The owner's date change must preserve every editor field and move reminders.
        moved = edit.replace(command, str(uuid.uuid4())).replace(f"'{event}',1,", f"'{event}',2,").replace("2028-03-01", "2028-03-02")
        moved = moved[:-2] + """,'{"status":"confirmed","location":null}'::jsonb);"""
        self.assertEqual(sql(moved,self.database),'4')
        self.assertEqual(sql(f"SELECT title||'|'||description||'|'||location||'|'||status||'|'||start_date FROM couple_calendar.events WHERE id='{event}';",self.database),'Partner edit|Updated by editor|Gallery|tentative|2028-03-02')
        self.assertEqual(sql(f"SELECT starts_at FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'2028-03-02 18:00:00+00')
        # Same stale time, different proposed date: reject instead of overwriting.
        with self.assertRaises(subprocess.CalledProcessError):
            sql(moved.replace("2028-03-02", "2028-03-03").replace("repeat('a',64)", "repeat('b',64)"),self.database)
        rename = editor_edit.replace(editor_command,str(uuid.uuid4())).replace(f"'{event}',2,", f"'{event}',3,").replace("Partner edit","Latest title")
        self.assertEqual(sql(rename,self.database),'5')
        self.assertEqual(sql(moved,self.database),'4')
        self.assertEqual(sql(f"SELECT title||'|'||version||'|'||start_date FROM couple_calendar.events WHERE id='{event}';",self.database),'Latest title|5|2028-03-02')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{event}' AND event_type='calendar.event.edited';",self.database),'4')
        viewer_grant=str(uuid.uuid4())
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{viewer_grant}','{event}','{owner}','{partner}','{space}','viewer');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{uuid.uuid4()}','{event}',3,'Denied','personal',NULL,false,'2028-03-01'::date,NULL,'Europe/Paris','2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,'2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);",self.database)
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{viewer_grant}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(editor_edit,self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('b',64),'{uuid.uuid4()}','{event}',3,'Revoked','personal',NULL,false,'2028-03-01'::date,NULL,'Europe/Paris','2028-03-01 19:00'::timestamp,'2028-03-01 18:00Z'::timestamptz,60::smallint,'2028-03-01 20:00'::timestamp,'2028-03-01 19:00Z'::timestamptz,60::smallint);",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.calendar_event_attributes(repeat('b',64),'{event}');",self.database),'0')
        complete = editor_edit.replace("repeat('b',64)", "repeat('a',64)").replace(editor_command,str(uuid.uuid4())).replace(f"'{event}',2,",f"'{event}',5,").replace('tentative','completed').replace('Partner edit','Latest title').replace('2028-03-01','2028-03-02')
        self.assertEqual(sql(complete,self.database),'6')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_reminder_configs WHERE event_id='{event}' AND enabled;",self.database),'0')
        create = f"""SET ROLE {role}; SELECT app_internal.register_calendar_event_with_recurrence(repeat('a',64),'{uuid.uuid4()}',
            'Test place','personal',NULL,'confirmed',true,'2029-02-01',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'Park');"""
        place = sql(create,self.database)
        self.assertEqual(sql(create,self.database),place)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(create.replace("'Park'", "'Cafe'"),self.database)
        self.assertEqual(sql(f"SELECT snapshot->>'location' FROM couple_calendar.event_revisions WHERE event_id='{place}' AND revision=1;",self.database),'Park')
        item = sql(f"SELECT app_internal.trash_calendar_event(repeat('a',64),'{uuid.uuid4()}','{place}',1,'event',true);",self.database)
        sql(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{uuid.uuid4()}','{item}');",self.database)

        def change_place(version, title, day, location):
            details = json.dumps({"location": location, "status": "confirmed"})
            return sql(f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(
                repeat('a',64),'{uuid.uuid4()}','{place}',{version},'{title}','personal',NULL,true,
                '{day}'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{details}'::jsonb);""",self.database)

        with self.assertRaises(subprocess.CalledProcessError):
            change_place(1, 'Before Trash', '2029-02-01', 'Park')
        self.assertEqual(change_place(3, 'Restored', '2029-02-01', 'Cafe'), '4')
        self.assertEqual(change_place(3, 'Test place', '2029-02-02', 'Park'), '5')
        self.assertEqual(sql(f"SELECT title||'|'||location||'|'||start_date FROM couple_calendar.events WHERE id='{place}';",self.database),'Restored|Cafe|2029-02-02')

    def test_m05_event_trash_restore_preserves_identity_and_future_reminders(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');",self.database)
        role='calendar_trash_probe_'+uuid.uuid4().hex
        signature='text,uuid,uuid,bigint,text,boolean'
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean),app_internal.trash_calendar_event({signature}),app_internal.restore_trashed_item(text,uuid,uuid),app_internal.purge_trashed_item(text,uuid,uuid),app_internal.purge_expired_trashed_items(text),app_internal.list_trashed_items(text) TO {role};",self.database)
        event=sql(f"""SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Trash me','appointment',NULL,'confirmed',false,'2028-06-01'::date,NULL,'UTC','2028-06-01 10:00'::timestamp,'2028-06-01 10:00Z'::timestamptz,0::smallint,'2028-06-01 11:00'::timestamp,'2028-06-01 11:00Z'::timestamptz,0::smallint);""",self.database)
        sql(f"SET ROLE {role}; SELECT app_internal.configure_calendar_reminders(repeat('a',64),'{uuid.uuid4()}','{event}','2028-06-01'::date,1,NULL,'2028-06-01 10:00Z'::timestamptz,'2028-06-01 11:00Z'::timestamptz,ARRAY[60],true);",self.database)
        command=str(uuid.uuid4())
        trash=f"SET ROLE {role}; SELECT app_internal.trash_calendar_event(repeat('a',64),'{command}','{event}',1,'event',true);"
        item=sql(trash,self.database)
        self.assertEqual(sql(trash,self.database),item)
        self.assertEqual(sql(f"SELECT source_module||':'||source_type||':'||state FROM account_platform.trashed_items WHERE id='{item}';",self.database),'M05:event:trashed')
        self.assertEqual(sql(f"SELECT expires_at-trashed_at=interval '30 days' FROM account_platform.trashed_items WHERE id='{item}';",self.database),'t')
        self.assertEqual(sql(f"SELECT status||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'confirmed|2')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{event}';",self.database),'t')
        self.assertEqual(sql(f"SELECT state||'|'||enabled::text FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'cancelled|false')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_trashed_items(repeat('a',64)) WHERE id='{item}';",self.database),'1')
        restore_command=str(uuid.uuid4())
        restore=f"SET ROLE {role}; SELECT app_internal.restore_trashed_item(repeat('a',64),'{restore_command}','{item}');"
        self.assertEqual(sql(restore,self.database),item)
        self.assertEqual(sql(restore,self.database),item)
        self.assertEqual(sql(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{event}';",self.database),'t')
        self.assertEqual(sql(f"SELECT status||'|'||version::text FROM couple_calendar.events WHERE id='{event}';",self.database),'confirmed|3')
        self.assertEqual(sql(f"SELECT state||'|'||enabled::text FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';",self.database),'scheduled|true')
        self.assertEqual(sql(f"SELECT string_agg(action,',' ORDER BY revision) FROM couple_calendar.event_revisions WHERE event_id='{event}';",self.database),'created,trashed,restored')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.events WHERE id='{event}';",self.database),'1')
        manual_event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Purge me manually','appointment',NULL,'confirmed',true,'2028-06-02'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        manual_item=sql(f"SET ROLE {role}; SELECT app_internal.trash_calendar_event(repeat('a',64),'{uuid.uuid4()}','{manual_event}',1,'event',true);",self.database)
        manual_purge=f"SET ROLE {role}; SELECT app_internal.purge_trashed_item(repeat('a',64),'{uuid.uuid4()}','{manual_item}');"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(manual_purge, self.database)
        sql(f"""UPDATE account_platform.trashed_items
            SET trashed_at=now()-interval '720 hours', expires_at=now()
            WHERE id='{manual_item}'""", self.database)
        self.assertEqual(sql(manual_purge,self.database),manual_item)
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{manual_item}';",self.database),'purged')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{manual_event}';",self.database),'t')
        expired_event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Purge me after expiry','appointment',NULL,'confirmed',true,'2028-06-03'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        expired_item=sql(f"SET ROLE {role}; SELECT app_internal.trash_calendar_event(repeat('a',64),'{uuid.uuid4()}','{expired_event}',1,'event',true);",self.database)
        sql(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=clock_timestamp()-interval '1 second' WHERE id='{expired_item}';",self.database)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT app_internal.purge_expired_trashed_items(repeat('a',64));",self.database),'1')
        self.assertEqual(sql(f"SELECT state FROM account_platform.trashed_items WHERE id='{expired_item}';",self.database),'purged')
        self.assertEqual(sql(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{expired_event}';",self.database),'t')
        sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_m05_reminder_due_now_stale_quiet_and_series_fences(self):
        migrate(database=self.database)
        seed(self.database)
        def query(statement):
            return sql(statement, self.database)

        query("""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            SELECT gen_random_uuid(),id,repeat(CASE WHEN right(id::text,1)='1' THEN 'a' ELSE 'b' END,64),
              now()+interval '1 hour' FROM account_platform.accounts;
            INSERT INTO account_platform.personal_preferences(user_id,timezone)
            SELECT id,'UTC' FROM account_platform.accounts;""")
        event = query("""SELECT app_internal.register_calendar_event(repeat('a',64),gen_random_uuid(),
            'Private','personal',NULL,'confirmed',true,(now() AT TIME ZONE 'UTC')::date,
            NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);""")
        configure = f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
            '{event}',(now() AT TIME ZONE 'UTC')::date,1,NULL,NULL,NULL,ARRAY[0,60],true);"""
        query(configure)
        with self.assertRaises(subprocess.CalledProcessError):
            query(configure.replace("repeat('a',64)", "repeat('b',64)"))
        process = "SELECT app_internal.process_due_calendar_reminders(repeat('a',64));"
        self.assertEqual(query(process), '1')
        self.assertEqual(query(process), '0')
        self.assertEqual(query(f"SELECT string_agg(state,',' ORDER BY offset_minutes) FROM couple_calendar.event_reminder_configs WHERE event_id='{event}';"), 'processed,skipped')
        self.assertEqual(query("SELECT count(*) FROM app_internal.read_notifications(repeat('b',64));"), '0')
        query(f"UPDATE couple_calendar.events SET start_date=start_date+1,version=version+1 WHERE id='{event}';")
        self.assertEqual(query("SELECT count(*) FROM app_internal.read_notifications(repeat('a',64));"), '0')
        series = query("""SELECT app_internal.register_calendar_event_with_recurrence(repeat('a',64),gen_random_uuid(),
            'Weekly','personal',NULL,'confirmed',true,current_date+1,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
            jsonb_build_object('frequency','weekly','interval',1,'count',5));""")
        query(f"""INSERT INTO account_platform.notification_preferences(account_id,quiet_hours_enabled,quiet_start_minutes,quiet_end_minutes)
            SELECT owner_id,true,(floor(extract(epoch FROM (now() AT TIME ZONE 'UTC')::time)/60)::int+1430)%1440,
              (floor(extract(epoch FROM (now() AT TIME ZONE 'UTC')::time)/60)::int+10)%1440
            FROM couple_calendar.events WHERE id='{series}';
            SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),'{series}',
              current_date+d,1,1,NULL,NULL,ARRAY[0,1440],true) FROM unnest(ARRAY[1,8,15]) d;""")
        self.assertEqual(query(process), '0')
        self.assertEqual(query(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{series}' AND occurrence_date=current_date+1 AND offset_minutes=1440;"), 'skipped')
        query(f"""SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),gen_random_uuid(),
            '{series}',current_date+8,'this_occurrence',current_date+9,false);
            SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),gen_random_uuid(),
            '{series}',current_date+15,'this_and_following',NULL,true);""")
        self.assertEqual(query(f"SELECT count(*) FROM couple_calendar.event_reminder_configs WHERE event_id='{series}' AND state='cancelled';"), '4')
        query(f"UPDATE couple_calendar.events SET status='cancelled' WHERE id='{series}';")
        self.assertEqual(query(f"SELECT count(*) FROM couple_calendar.event_reminder_configs WHERE event_id='{series}' AND enabled;"), '0')

    def test_m05_recurrence_pattern_acl_history_and_month_end(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        query("""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            SELECT gen_random_uuid(),id,repeat(CASE WHEN right(id::text,1)='1' THEN 'a' ELSE 'b' END,64),
              now()+interval '1 hour' FROM account_platform.accounts;""")
        event = query("""SELECT app_internal.register_calendar_event_with_recurrence(
            repeat('a',64),gen_random_uuid(),'Month-end','personal',NULL,'confirmed',true,'2032-01-30',NULL,
            NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{"frequency":"daily","interval":1,"count":150}');""")
        query(f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
            '{event}',d,1,1,NULL,NULL,ARRAY[30],true)
            FROM unnest(ARRAY['2032-01-30','2032-02-28','2032-02-29','2032-03-31','2032-04-30']::date[]) AS d;""")
        def save(scope, pattern, day='2032-01-31'):
            return f"""SET ROLE ourspace_runtime;
                SELECT app_internal.apply_calendar_occurrence_change(repeat('a',64),'{uuid.uuid4()}',
                  '{event}','{day}','{scope}',
                  app_internal.calendar_occurrence_impact(repeat('a',64),'{event}','{day}')->'{scope}',
                  jsonb_build_object('pattern','{json.dumps(pattern)}'::jsonb),NULL,NULL);"""
        pattern = {'frequency': 'monthly', 'interval': 1, 'count': 3}
        command = save('this_and_following', pattern)
        for denied in [command.replace("repeat('a',64)", "repeat('b',64)"),
                       save('this_occurrence', pattern), save('entire_series', dict(pattern, interval=0))]:
            with self.assertRaises(subprocess.CalledProcessError):
                query(denied)
        self.assertEqual(query(command), 't')
        self.assertEqual(query(command), 't')
        segments = f"""SET ROLE ourspace_runtime;
            SELECT app_internal.calendar_rule_segments(repeat('a',64),'{event}');"""
        self.assertEqual(json.loads(query(segments)), [{'from': '2032-01-31', 'rule': pattern}])
        self.assertEqual(query(segments.replace("repeat('a',64)", "repeat('b',64)")), '[]')
        self.assertEqual(query(f"""SELECT string_agg(occurrence_date::text,',' ORDER BY occurrence_date)
            FROM couple_calendar.event_reminder_configs WHERE event_id='{event}' AND enabled;"""),
            '2032-01-30,2032-02-29,2032-03-31')
        with self.assertRaises(subprocess.CalledProcessError) as stale:
            query(save('this_and_following', pattern, '2032-02-28'))
        self.assertIn('calendar preview changed', stale.exception.stderr)
        with self.assertRaises(subprocess.CalledProcessError) as stale_reminder:
            query(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
                '{event}','2032-02-28',1,2,NULL,NULL,ARRAY[30],true);""")
        self.assertIn('invalid reminder day', stale_reminder.exception.stderr)
        later = {'frequency': 'weekly', 'interval': 2}
        self.assertEqual(query(save('this_and_following', later, '2032-03-31')), 't')
        self.assertEqual(len(json.loads(query(segments))), 2)
        self.assertEqual(query(save('entire_series', later)), 't')
        self.assertEqual(json.loads(query(segments)), [{'from': '2032-01-30', 'rule': later}])
        self.assertEqual(query(f"""SELECT count(*) FROM couple_calendar.event_occurrence_edits
            WHERE series_event_id='{event}';"""), '3')

        gap = query("""SELECT app_internal.register_calendar_event_with_recurrence(
            repeat('a',64),gen_random_uuid(),'Gap','personal',NULL,'confirmed',false,'2026-03-07',NULL,
            'America/New_York','2026-03-07 02:30','2026-03-07 07:30Z',-300::smallint,
            '2026-03-07 03:30','2026-03-07 08:30Z',-300::smallint,
            '{"frequency":"daily","interval":1,"count":3,"dstGapPolicy":"skip","dstFoldPolicy":"earlier"}');""")
        query(f"""SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),gen_random_uuid(),
            '{gap}','2026-03-07','this_occurrence',NULL,true);""")
        last = save('entire_series', {'frequency': 'daily', 'interval': 1, 'count': 2}, '2026-03-09').replace(event,gap)
        with self.assertRaises(subprocess.CalledProcessError) as empty:
            query(last)
        self.assertIn('no remaining occurrences', empty.exception.stderr)
        self.assertEqual(query(segments.replace(event, gap)), '[]')
        self.assertEqual(query(last.replace('"count": 2', '"count": 3')), 't')

    def test_m05_occurrence_clock_keeps_fold_and_pending_reminders_only(self):
        migrate(database=self.database)
        seed(self.database)

        def query(statement):
            return sql(statement, self.database)

        query("""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            SELECT gen_random_uuid(),id,repeat(CASE WHEN right(id::text,1)='1' THEN 'a' ELSE 'b' END,64),
              now()+interval '1 hour' FROM account_platform.accounts;""")
        series = query("""SELECT app_internal.register_calendar_event_with_recurrence(
            repeat('a',64),gen_random_uuid(),'Fold','personal',NULL,'confirmed',false,'2032-11-07',NULL,
            'America/New_York','2032-11-07 01:30','2032-11-07 06:30Z',-300::smallint,
            '2032-11-07 02:30','2032-11-07 07:30Z',-300::smallint,
            '{"frequency":"weekly","interval":1,"count":3,"dstGapPolicy":"skip","dstFoldPolicy":"earlier"}');""")
        query(f"""SELECT app_internal.configure_calendar_reminders(repeat('a',64),gen_random_uuid(),
              '{series}','2032-11-07',1,1,'2032-11-07 06:30Z','2032-11-07 07:30Z',ARRAY[0,15,60],true);
            UPDATE couple_calendar.event_reminder_configs SET state='processed',processed_at=now()
              WHERE event_id='{series}' AND offset_minutes=15;
            UPDATE couple_calendar.event_reminder_configs SET enabled=false,state='cancelled'
              WHERE event_id='{series}' AND offset_minutes=60;""")
        command = str(uuid.uuid4())
        edit = f"""SET ROLE ourspace_runtime;
            SELECT app_internal.apply_calendar_occurrence_change(repeat('a',64),'{command}',
              '{series}','2032-11-07','this_occurrence',
              app_internal.calendar_occurrence_impact(repeat('a',64),'{series}','2032-11-07')->'this_occurrence',
              jsonb_build_object('timing',jsonb_build_object('start','01:30','end','03:00')),NULL,NULL);"""
        with self.assertRaises(subprocess.CalledProcessError):
            query(edit.replace("repeat('a',64)", "repeat('b',64)"))
        self.assertEqual(query(edit), 't')
        self.assertEqual(query(edit), 't')
        self.assertEqual(query(f"""SELECT count(*) FROM couple_calendar.event_occurrence_edits
            WHERE series_event_id='{series}' AND command_id='{command}';"""), '1')
        self.assertEqual(query(f"""SELECT string_agg(state||'/'||enabled::text||'/'||
            to_char(starts_at AT TIME ZONE 'UTC','HH24:MI')||'/'||
            to_char(ends_at AT TIME ZONE 'UTC','HH24:MI'),',' ORDER BY offset_minutes)
            FROM couple_calendar.event_reminder_configs WHERE event_id='{series}';"""),
            'scheduled/true/06:30/08:00,processed/false/06:30/07:30,cancelled/false/06:30/07:30')

    def test_m05_recurrence_series_exception_acl_and_retry(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(partner,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='calendar_recurrence_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event_with_recurrence(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint,jsonb),app_internal.list_calendar_event_recurrence(text,date,date),app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean),app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        rule="'{\"frequency\":\"weekly\",\"interval\":1,\"weekdays\":[6],\"count\":4,\"dstGapPolicy\":\"skip\",\"dstFoldPolicy\":\"earlier\"}'::jsonb"
        statement=f"SET ROLE {role}; SELECT app_internal.register_calendar_event_with_recurrence(repeat('a',64),'{command}','Saturday walk','personal',NULL,'tentative',true,'2026-06-06'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,{rule});"
        event=sql(statement,self.database)
        self.assertEqual(sql(statement,self.database),event)
        changed_rule="'{\"frequency\":\"weekly\",\"interval\":2,\"weekdays\":[6],\"count\":4,\"dstGapPolicy\":\"skip\",\"dstFoldPolicy\":\"earlier\"}'::jsonb"
        with self.assertRaises(subprocess.CalledProcessError):
            sql(statement.replace(rule,changed_rule),self.database)
        for ending in ('2026-06-05', '2026-02-30'):
            invalid = json.dumps({"frequency":"weekly","interval":1,"endDate":ending})
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement.replace(command,str(uuid.uuid4())).replace(rule,"'"+invalid+"'::jsonb"),self.database)
        rows=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(s)),'[]') FROM app_internal.list_calendar_event_recurrence(repeat('a',64),'2026-06-01'::date,'2026-06-30'::date) s;",self.database))
        self.assertEqual(len(rows),1)
        self.assertEqual(rows[0]['recurrence_rule']['frequency'],'weekly')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}';",self.database),'1')
        exception_command=str(uuid.uuid4())
        exception=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_exception(repeat('a',64),'{exception_command}','{event}','2026-06-13'::date,'2026-06-14'::date,false);"
        self.assertEqual(sql(exception,self.database),'t')
        self.assertEqual(sql(exception,self.database),'t')
        rows=json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(row_to_json(s)),'[]') FROM app_internal.list_calendar_event_recurrence(repeat('a',64),'2026-06-01'::date,'2026-06-30'::date) s;",self.database))
        self.assertEqual(rows[0]['exceptions']['2026-06-13']['startDate'],'2026-06-14')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{exception_command}';",self.database),'1')
        cancelled_date_command=str(uuid.uuid4())
        cancelled_date=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{cancelled_date_command}','{event}','2026-06-20'::date,'this_occurrence',NULL,true);"
        self.assertEqual(sql(cancelled_date,self.database),'t')
        sql(f"SET ROLE {role}; DO $assert$ BEGIN PERFORM app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{uuid.uuid4()}','{event}','2026-06-20'::date,'this_occurrence','2026-06-21'::date,false); RAISE EXCEPTION 'scoped cancellation fence did not reject resurrection' USING ERRCODE='P0001'; EXCEPTION WHEN serialization_failure THEN NULL; END $assert$;",self.database)
        sql(f"SET ROLE {role}; DO $assert$ BEGIN PERFORM app_internal.set_calendar_event_exception(repeat('a',64),'{uuid.uuid4()}','{event}','2026-06-20'::date,'2026-06-21'::date,false); RAISE EXCEPTION 'legacy cancellation fence did not reject resurrection' USING ERRCODE='P0001'; EXCEPTION WHEN serialization_failure THEN NULL; END $assert$;",self.database)
        self.assertEqual(sql(f"SELECT is_cancelled::text FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id='{event}' AND original_date='2026-06-20';",self.database),'true')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_recurrence(repeat('b',64),'2026-06-01'::date,'2026-06-30'::date);",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.set_calendar_event_exception(repeat('b',64),gen_random_uuid(),'{event}','2026-06-20'::date,NULL,true);",self.database)
        def impact(token):
            return sql(f"""SET ROLE ourspace_runtime;
                SELECT app_internal.calendar_occurrence_impact(repeat('{token}',64),'{event}','2026-06-13');""",self.database)
        self.assertEqual(impact('b'),'')
        preview=json.loads(impact('a'))
        self.assertEqual(preview['this_occurrence']['moved'],1)
        self.assertEqual(preview['this_occurrence']['cancelled'],0)
        self.assertEqual(preview['this_and_following']['cancelled'],1)
        self.assertEqual(preview['entire_series']['cancelled'],1)
        expected=json.dumps(preview['this_occurrence'])
        edit_id=str(uuid.uuid4())
        reviewed=f"""SET ROLE ourspace_runtime;
            SELECT app_internal.apply_calendar_occurrence_change(repeat('a',64),'{edit_id}',
            '{event}','2026-06-13','this_occurrence','{expected}'::jsonb,
            jsonb_build_object('title','Reviewed'),NULL,NULL);"""
        self.assertEqual(sql(reviewed,self.database),'t')
        self.assertEqual(sql(reviewed,self.database),'t')
        with self.assertRaises(subprocess.CalledProcessError) as stale:
            sql(reviewed.replace(edit_id,str(uuid.uuid4())),self.database)
        self.assertIn('calendar preview changed',stale.exception.stderr)
        self.assertEqual(json.loads(impact('a'))['this_occurrence']['edited'],1)
        following_command=str(uuid.uuid4())
        following=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{following_command}','{event}','2026-06-20'::date,'this_and_following',NULL,true);"
        self.assertEqual(sql(following,self.database),'t')
        self.assertEqual(sql(following,self.database),'t')
        recurrence=json.loads(sql(f"SELECT recurrence_rule FROM couple_calendar.event_series WHERE event_id='{event}';",self.database))
        self.assertEqual(recurrence['endDate'],'2026-06-19')
        self.assertNotIn('count',recurrence)
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id='{event}';",self.database),'2')
        whole_command=str(uuid.uuid4())
        whole=f"SET ROLE {role}; SELECT app_internal.set_calendar_event_occurrence_scope(repeat('a',64),'{whole_command}','{event}','2026-06-13'::date,'entire_series',NULL,true);"
        self.assertEqual(sql(whole,self.database),'t')
        self.assertEqual(sql(whole,self.database),'t')
        self.assertEqual(sql(f"SELECT status FROM couple_calendar.events WHERE id='{event}';",self.database),'cancelled')
        # A single cancellation and an entire-series cancellation share the same
        # outbox event type, even when the Event itself is still at version 1.
        fresh = sql(statement.replace(command, str(uuid.uuid4())),self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.cancel_calendar_event(repeat('a',64),gen_random_uuid(),'{fresh}',1,'event',true);",self.database)
        first = whole.replace(event,fresh).replace(whole_command,str(uuid.uuid4())).replace('entire_series','this_occurrence')
        last = whole.replace(event,fresh).replace(whole_command,str(uuid.uuid4())).replace('2026-06-13','2026-06-20')
        self.assertEqual(sql(first,self.database),'t')
        self.assertEqual(sql(last,self.database),'t')
        self.assertEqual(sql(last,self.database),'t')
        self.assertEqual(sql(f"SELECT array_agg(source_revision ORDER BY source_revision) FROM app_internal.outbox WHERE source_id='{fresh}' AND event_type='calendar.event.occurrence_scope';",self.database),'{2,3}')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(following.replace(following_command,str(uuid.uuid4())),self.database)

    def test_m05_anniversary_source_date_acl_and_date_only_counter(self):
        migrate(database=self.database)
        seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(owner,'a'),(other,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        command=str(uuid.uuid4())
        created=sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Together','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Together','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database),created)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{command}','Changed','relationship','2024-02-29','Pacific/Kiritimati',true,'mar_1','ordinal');",self.database)
        own=json.loads(sql(f"SELECT json_build_object('id',id,'original_date',original_date,'zone',reference_timezone,'yearly',yearly,'policy',feb_29_policy,'mode',counter_mode,'elapsed',days_elapsed,'local_today',local_today)::text FROM app_internal.list_anniversaries(repeat('a',64));",self.database))
        self.assertEqual(own['id'],created)
        self.assertEqual(own['original_date'],'2024-02-29')
        self.assertEqual(own['zone'],'Pacific/Kiritimati')
        self.assertTrue(own['yearly'])
        self.assertEqual(own['policy'],'mar_1')
        self.assertEqual(own['mode'],'ordinal')
        self.assertEqual(own['elapsed'],max(0,(date.fromisoformat(own['local_today'])-date(2024,2,29)).days))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_anniversaries(repeat('b',64));",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.anniversaries WHERE id='{created}' AND original_date='2024-02-29';",self.database),'1')
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{other}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{other}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{grant}','{created}','{owner}','{other}','{space}','viewer');
COMMIT;""",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_anniversaries(repeat('b',64));",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{uuid.uuid4()}','{created}',1,'2024-03-01');",self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{command}' AND action='anniversary.register';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{command}' AND event_type='anniversary.registered';",self.database),'1')
        edit_command=str(uuid.uuid4())
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}'; INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),'{created}','{owner}','{other}','{space}','editor');",self.database)
        edited=sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{edit_command}','{created}',1,'2024-03-01');",self.database)
        self.assertEqual(edited,'2')
        self.assertEqual(sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{edit_command}','{created}',1,'2024-03-01');",self.database),'2')
        self.assertEqual(sql(f"SELECT original_date::text||':'||version::text FROM couple_calendar.anniversaries WHERE id='{created}';",self.database),'2024-03-01:2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{edit_command}' AND action='anniversary.update_original_date';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{edit_command}' AND event_type='anniversary.original_date_updated';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.update_anniversary_original_date(repeat('a',64),'{uuid.uuid4()}','{created}',1,'2024-03-02');",self.database)
        self.assertEqual(sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{uuid.uuid4()}','{created}',2,'2024-03-02');",self.database),'3')
        replay=f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{edit_command}','{created}',1,'2024-03-01');"
        self.assertEqual(sql(replay,self.database),'2')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE command_id='{edit_command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.audit_events WHERE command_id='{edit_command}';",self.database),'1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{created}' AND revoked_at IS NULL;",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(replay,self.database)
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES (gen_random_uuid(),'{created}','{owner}','{other}','{space}','editor');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}';
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{owner}');""",self.database)
        for state in ('disconnecting','frozen'):
            if state=='frozen':
                sql(f"UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
            with self.assertRaises(subprocess.CalledProcessError):
                sql(replay,self.database)
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SELECT app_internal.update_anniversary_original_date(repeat('b',64),'{uuid.uuid4()}','{created}',3,'2024-03-03');",self.database)
        self.assertEqual(sql(f"SELECT version FROM couple_calendar.anniversaries WHERE id='{created}';",self.database),'3')
        future=sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}','Later','relationship',current_date+30,'UTC',false,'feb_28','elapsed');",self.database)
        self.assertEqual(sql(f"SELECT days_elapsed FROM app_internal.list_anniversaries(repeat('a',64)) WHERE id='{future}' AND NOT yearly AND counter_mode='elapsed';",self.database),'0')
        # Both operations see an initially valid session but must wait for its revocation.
        with ThreadPoolExecutor(max_workers=3) as pool:
            holder=pool.submit(sql,"""BEGIN;
                UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('a',64);
                SELECT pg_sleep(3); COMMIT;""",self.database)
            for _ in range(25):
                if sql("SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND wait_event='PgSleep';",self.database)=='1':
                    break
                time.sleep(0.05)
            else:
                self.fail("did not observe the pending session revocation")
            pending=[
                pool.submit(sql,f"SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}','Late','relationship',current_date,'UTC',false,'feb_28','elapsed');",self.database),
                pool.submit(sql,f"SELECT app_internal.update_anniversary_original_date(repeat('a',64),'{uuid.uuid4()}','{created}',3,'2024-03-04');",self.database),
            ]
            holder.result()
            for result in pending:
                with self.assertRaises(subprocess.CalledProcessError) as denied:
                    result.result()
                self.assertIn('denied',denied.exception.stderr)
        self.assertEqual(sql(f"SELECT version FROM couple_calendar.anniversaries WHERE id='{created}';",self.database),'3')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}','Invalid','relationship','2025-02-29','UTC',true,'feb_28','elapsed');",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SELECT app_internal.register_anniversary(repeat('b',64),'{uuid.uuid4()}','Invalid','relationship','2024-02-29','Not/A_Timezone',true,'feb_28','elapsed');",self.database)
