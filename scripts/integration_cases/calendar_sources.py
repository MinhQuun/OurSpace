from .db_common import (
    Barrier,
    ThreadPoolExecutor,
    json,
    migrate,
    seed,
    sql,
    subprocess,
    uuid,
)


class CalendarSourcesCases:
    def test_m05_add_to_calendar_atomically_links_each_authorized_source(self):
        migrate(database=self.database)
        seed(self.database)
        def run(statement):
            return sql(statement,self.database)
        owner='10000000-0000-4000-8000-000000000001'
        other='10000000-0000-4000-8000-000000000002'
        run("UPDATE account_platform.accounts SET state='active';")
        for actor,token in [(owner,'a'),(other,'b')]:
            run(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES (gen_random_uuid(),'{actor}',repeat('{token}',64),now()+interval '1 hour');")
        schedule='[false,"2028-02-29",null,"Asia/Ho_Chi_Minh","2028-02-29T19:00","2028-02-29T12:00Z",420,null,null,null]'
        def add(source,command,token='a',version=1,title='Plan'):
            return f"SELECT app_internal.add_calendar_source_event(repeat('{token}',64),'{command}','{source}',{version},'{title}','personal',NULL,'confirmed','{schedule}',NULL);"
        def counts():
            return run("SELECT (SELECT count(*) FROM couple_calendar.events)||':'||(SELECT count(*) FROM couple_calendar.event_source_links)||':'||(SELECT count(*) FROM app_internal.outbox)||':'||(SELECT count(*) FROM app_internal.command_receipts);")
        for module,kind in [('M03','date_plan'),('M04','activity')]:
            source,command=str(uuid.uuid4()),str(uuid.uuid4())
            run(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{source}','{module}','{kind}','{owner}');")
            before=counts()
            for denied in [add(source,command,'b'),add(source,command,version=2),
                           add(source,command).replace('12:00Z','13:00Z')]:
                with self.assertRaises(subprocess.CalledProcessError):
                    run(denied)
            self.assertEqual(counts(),before)
            statement=add(source,command)
            with ThreadPoolExecutor(max_workers=2) as pool:
                event,replayed=pool.map(run,[statement,statement])
            self.assertEqual(event,replayed)
            link=run(f"SELECT id FROM couple_calendar.event_source_links WHERE event_id='{event}' AND source_resource_id='{source}' AND source_module='{module}' AND purpose='calendar';")
            self.assertTrue(link)
            self.assertEqual(run(f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}');"),'f')
            after=counts()
            for duplicate in [add(source,str(uuid.uuid4())),add(source,command,title='Changed')]:
                with self.assertRaises(subprocess.CalledProcessError):
                    run(duplicate)
            self.assertEqual(counts(),after)
            competing=str(uuid.uuid4())
            run(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{competing}','{module}','{kind}','{owner}');")
            with ThreadPoolExecutor(max_workers=2) as pool:
                requests=[pool.submit(run,add(competing,str(uuid.uuid4()))) for _ in range(2)]
            errors=[future.exception() for future in requests if future.exception()]
            self.assertEqual(len(errors),1)
            self.assertIsInstance(errors[0],subprocess.CalledProcessError)
            self.assertIn('already linked',errors[0].stderr)
            self.assertEqual(run(f"SELECT count(*) FROM couple_calendar.event_source_links WHERE source_resource_id='{competing}';"),'1')
            self.assertEqual(int(counts().split(':')[0]),int(after.split(':')[0])+1)
            run(f"SELECT app_internal.unlink_calendar_source(repeat('a',64),gen_random_uuid(),'{event}','{link}',1);")
            with self.assertRaises(subprocess.CalledProcessError):
                run(statement)
            self.assertEqual(run(f"SELECT count(*) FROM account_platform.resources WHERE id='{source}' AND version=1 AND deleted_at IS NULL;"),'1')

    def test_m05_source_link_requires_both_acls_is_idempotent_and_unlinks_without_deleting(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        outsider='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),('{uuid.uuid4()}','{outsider}',repeat('b',64),now()+interval '1 hour');",self.database)
        role='calendar_source_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),app_internal.unlink_calendar_source(text,uuid,uuid,bigint),app_internal.list_calendar_event_sources(text,uuid) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        event=sql(f"SET ROLE {role}; SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Linked Event','personal',NULL,'confirmed',true,'2026-01-10'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",self.database)
        source=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ('{source}','M03','date_plan','{owner}','standard');",self.database)
        command=str(uuid.uuid4())
        link=f"SET ROLE {role}; SELECT app_internal.link_calendar_source(repeat('a',64),'{command}','{event}','{source}','calendar','event',NULL,1,1);"
        link_id=sql(link,self.database)
        self.assertEqual(sql(link,self.database),link_id)
        self.assertEqual(sql(f"SET ROLE {role}; SELECT source_module||'|'||scope FROM app_internal.list_calendar_event_sources(repeat('a',64),'{event}');",self.database),'M03|event')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');",self.database),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT app_internal.link_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{source}','calendar','event',NULL,1,1);",self.database)
        unlink_command=str(uuid.uuid4())
        unlink=f"SET ROLE {role}; SELECT app_internal.unlink_calendar_source(repeat('a',64),'{unlink_command}','{link_id}',1);"
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.calendar_search_context(text,uuid[],date,date) TO {role};",self.database)
        def context(token):
            return sql(f"SET ROLE {role}; SELECT shared::int||'|'||jsonb_array_length(links) FROM app_internal.calendar_search_context(repeat('{token}',64),ARRAY['{event}'::uuid], '2026-01-01','2026-01-31');",self.database)
        self.assertEqual(context('a'),'0|1')
        self.assertEqual(context('b'),'')
        self.assertEqual(context('c'),'')
        self.assertEqual(sql(unlink,self.database),'2')
        self.assertEqual(sql(unlink,self.database),'2')
        self.assertEqual(context('a'),'0|0')
        self.assertEqual(sql(f"SELECT ((EXISTS(SELECT FROM couple_calendar.events WHERE id='{event}') AND EXISTS(SELECT FROM account_platform.resources WHERE id='{source}'))::int);",self.database),'1')
        self.assertEqual(sql(f"SELECT state||'|'||version::text FROM couple_calendar.event_source_links WHERE id='{link_id}';",self.database),'unlinked|2')
        self.assertEqual(sql(f"SET ROLE {role}; SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{event}');",self.database),'0')

    def test_m05_source_schedule_sync_conflicts_pending_permissions_and_replay(self):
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
        role='calendar_schedule_probe_'+uuid.uuid4().hex
        edit_signature='text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint,jsonb'
        sql(f"""CREATE ROLE {role} NOLOGIN;
          GRANT USAGE ON SCHEMA app_internal TO {role};
          GRANT EXECUTE ON FUNCTION
            app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),
            app_internal.edit_calendar_event({edit_signature}),
            app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),
            app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint),
            app_internal.list_calendar_event_sources(text,uuid),
            app_internal.calendar_source_review(text,uuid,uuid),
            app_internal.sync_calendar_source_time(text,uuid,uuid,uuid,bigint,bigint,bigint,text,jsonb),
            app_internal.calendar_event_history(text,uuid) TO {role};""",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def run(token,statement):
            return sql(f"SET ROLE {role}; {statement}",self.database)
        event=run('a',f"SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Source schedule Event','personal',NULL,'confirmed',true,'2026-01-10'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);")
        source=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ('{source}','M03','date_plan','{owner}','standard');",self.database)
        link_id=run('a',f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{source}','calendar','event',NULL,1,1);")
        def review(token='a'):
            raw=sql(f"SELECT app_internal.calendar_source_review(repeat('{token}',64),'{event}','{link_id}');",self.database)
            return json.loads(raw) if raw else None
        def sync(token,action,event_version,link_version,source_version,schedule=None,command=None):
            command=command or uuid.uuid4()
            payload='NULL' if schedule is None else f"'{json.dumps(schedule)}'::jsonb"
            raw=sql(f"SET ROLE {role}; SELECT app_internal.sync_calendar_source_time(repeat('{token}',64),'{command}','{event}','{link_id}',{event_version},{link_version},{source_version},'{action}',{payload});",self.database)
            return json.loads(raw)
        def link_state():
            return sql(f"SELECT state||'|'||version||'|'||confirmed_event_version||'|'||confirmed_source_version||'|'||(pending_schedule IS NULL)::text||'|'||coalesce(proposed_source_version::text,'null') FROM couple_calendar.event_source_links WHERE id='{link_id}';",self.database)
        def event_state():
            return sql(f"""SELECT version||'|'||is_all_day::text||'|'||start_date::text||'|'||
              coalesce(time_zone,'-')||'|'||coalesce(to_char(start_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS'),'-')||'|'||
              coalesce(to_char(end_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS'),'-')
              FROM couple_calendar.events WHERE id='{event}';""",self.database)
        def edit_event(expected,title,day,command=None):
            command=command or uuid.uuid4()
            return sql(f"""SET ROLE {role}; SELECT app_internal.edit_calendar_event(repeat('a',64),'{command}','{event}',{expected},
              '{title}','personal',NULL,true,'{day}'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{{}}'::jsonb);""",self.database)
        def history_count(token,action):
            return sql(f"SELECT count(*) FROM app_internal.calendar_event_history(repeat('{token}',64),'{event}') WHERE action='{action}';",self.database)

        self.assertEqual(link_state(),'linked|1|1|1|true|null')
        initial=review()
        self.assertEqual({key:initial[key] for key in ['state','linkVersion','eventVersion','sourceVersion',
            'lastConfirmedEventVersion','lastConfirmedSourceVersion','proposal','proposalStale','canPropose','canResolve']},
            {'state':'linked','linkVersion':1,'eventVersion':1,'sourceVersion':1,
             'lastConfirmedEventVersion':1,'lastConfirmedSourceVersion':1,'proposal':None,'proposalStale':False,
             'canPropose':True,'canResolve':False})
        self.assertIsNone(review('c'))

        invitation,space,event_grant,source_grant=[str(uuid.uuid4()) for _ in range(4)]
        sql(f"""BEGIN;
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('d',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
          UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
          INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
            ('{event_grant}','{event}','{owner}','{partner}','{space}','viewer'),
            ('{source_grant}','{source}','{owner}','{partner}','{space}','editor');
          COMMIT;""",self.database)
        partner_view=review('b')
        self.assertEqual((partner_view['canPropose'],partner_view['canResolve']),(True,False))
        self.assertIsNotNone(history_count('b','calendar.source.link'))

        invalid_schedules=[
            '[true,"2026-01-12","2026-01-10",null,null,null,null,null,null,null]',
            '[false,"2026-11-01",null,"Asia/Ho_Chi_Minh","2026-11-01T01:30:00","2026-11-01T05:30:00+00:00",-240,null,null,null]',
            '[false,"2026-11-01",null,"Mars/Olympus","2026-11-01T01:30:00","2026-11-01T05:30:00+00:00",-240,null,null,null]',
            '[true,"2026-01-12"]',
        ]
        for invalid in invalid_schedules:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SET ROLE {role}; SELECT app_internal.sync_calendar_source_time(repeat('a',64),'{uuid.uuid4()}','{event}','{link_id}',1,1,1,'propose','{invalid}'::jsonb);",self.database)
        self.assertEqual(link_state(),'linked|1|1|1|true|null')

        fold_schedule=[False,'2026-11-01',None,'America/New_York','2026-11-01T01:30:00',
            '2026-11-01T05:30:00+00:00',-240,'2026-11-01T02:30:00','2026-11-01T07:30:00+00:00',-300]
        proposal_command=str(uuid.uuid4())
        proposed=sync('b','propose',1,1,1,fold_schedule,proposal_command)
        self.assertEqual(proposed,{'state':'conflict','outcome':'conflict','version':2,'eventVersion':1})
        self.assertEqual(sync('b','propose',1,1,1,fold_schedule,proposal_command),proposed)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','propose',1,1,1,fold_schedule[:-1]+[-240],proposal_command)
        self.assertEqual(link_state(),'conflict|2|1|1|false|1')
        self.assertEqual(event_state(),'1|true|2026-01-10|-|-|-')
        conflict=review('a')
        self.assertEqual((conflict['state'],conflict['proposal'],conflict['proposalStale'],conflict['canResolve']),
            ('conflict',fold_schedule,False,True))
        self.assertEqual(review('b')['canResolve'],False)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{link_id}' AND event_type='calendar.source.schedule.conflict';",self.database),'1')
        self.assertEqual(history_count('a','calendar.source.schedule.conflict'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','apply',1,2,1)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('c','apply',1,2,1)

        applied=sync('a','apply',1,2,1,command=str(uuid.uuid4()))
        self.assertEqual(applied,{'state':'linked','outcome':'applied','version':3,'eventVersion':2})
        self.assertEqual(link_state(),'linked|3|2|1|true|null')
        self.assertEqual(event_state(),'2|false|2026-11-01|America/New_York|2026-11-01T05:30:00|2026-11-01T07:30:00')
        self.assertEqual(sql(f"SELECT version::text||'|'||(deleted_at IS NULL)::text FROM account_platform.resources WHERE id='{source}';",self.database),'1|true')
        self.assertEqual(history_count('a','calendar.source.schedule.applied'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',1,2,1)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',2,3,1)

        all_day=[True,'2026-01-12',None,None,None,None,None,None,None,None]
        applied_fast=sync('a','propose',2,3,1,all_day,command=str(uuid.uuid4()))
        self.assertEqual(applied_fast,{'state':'linked','outcome':'applied','version':4,'eventVersion':3})
        self.assertEqual(event_state(),'3|true|2026-01-12|-|-|-')
        self.assertEqual(link_state(),'linked|4|3|1|true|null')
        self.assertEqual(history_count('a','calendar.source.schedule.applied'),'2')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','propose',2,3,1,all_day,command=str(uuid.uuid4()))

        self.assertEqual(edit_event(3,'Source schedule Event','2026-01-13'),'4')
        self.assertEqual(link_state(),'pending_sync|5|3|1|true|null')
        pending=review('a')
        self.assertEqual((pending['state'],pending['lastConfirmedEventVersion'],pending['lastConfirmedSourceVersion'],
            pending['canResolve']),('pending_sync',3,1,True))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{link_id}' AND event_type='calendar.source.schedule.pending';",self.database),'1')
        self.assertEqual(history_count('a','calendar.source.schedule.pending'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','keep',4,5,1)
        confirmed=sync('b','confirm',4,5,1,command=str(uuid.uuid4()))
        self.assertEqual(confirmed,{'state':'linked','outcome':'confirmed','version':6,'eventVersion':4})
        self.assertEqual(link_state(),'linked|6|4|1|true|null')
        self.assertEqual(history_count('a','calendar.source.schedule.confirmed'),'1')
        self.assertEqual(edit_event(4,'Source schedule Event','2026-01-14'),'5')
        self.assertEqual(link_state(),'pending_sync|7|4|1|true|null')
        next_day=[True,'2026-01-15',None,None,None,None,None,None,None,None]
        conflict_again=sync('b','propose',5,7,1,next_day,command=str(uuid.uuid4()))
        self.assertEqual(conflict_again,{'state':'conflict','outcome':'conflict','version':8,'eventVersion':5})
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','keep',5,8,1)
        kept=sync('a','keep',5,8,1,command=str(uuid.uuid4()))
        self.assertEqual(kept,{'state':'linked','outcome':'kept','version':9,'eventVersion':5})
        self.assertEqual(link_state(),'linked|9|5|1|true|null')
        self.assertEqual(event_state(),'5|true|2026-01-14|-|-|-')
        self.assertEqual(history_count('a','calendar.source.schedule.kept'),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',5,8,1)

        sql(f"UPDATE account_platform.resources SET version=2 WHERE id='{source}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sync('b','propose',5,9,1,next_day,command=str(uuid.uuid4()))
        stale_ok=sync('b','propose',5,9,2,next_day,command=str(uuid.uuid4()))
        self.assertEqual(stale_ok,{'state':'conflict','outcome':'conflict','version':10,'eventVersion':5})
        sql(f"UPDATE account_platform.resources SET version=3 WHERE id='{source}';",self.database)
        stale=review('a')
        self.assertEqual((stale['state'],stale['proposal'],stale['proposalStale']),('conflict',None,True))
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',5,10,3)
        rejected=sync('a','keep',5,10,3,command=str(uuid.uuid4()))
        self.assertEqual(rejected,{'state':'linked','outcome':'kept','version':11,'eventVersion':5})
        self.assertEqual(link_state(),'linked|11|5|3|true|null')

        self.assertEqual(edit_event(5,'Source schedule Event','2026-01-18'),'6')
        substitute=[True,'2026-01-19',None,None,None,None,None,None,None,None]
        partner_conflict=sync('b','propose',6,12,3,substitute,command=str(uuid.uuid4()))
        self.assertEqual(partner_conflict,{'state':'conflict','outcome':'conflict','version':13,'eventVersion':6})
        applied_again=sync('a','apply',6,13,3,command=str(uuid.uuid4()))
        self.assertEqual(applied_again,{'state':'linked','outcome':'applied','version':14,'eventVersion':7})
        self.assertEqual(event_state(),'7|true|2026-01-19|-|-|-')

        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{source_grant}';",self.database)
        self.assertIsNone(review('b'))
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.calendar_event_history(repeat('b',64),'{event}') WHERE action LIKE 'calendar.source.%';",self.database),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        for token in ['b','c']:
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'propose',7,14,3,all_day,command=str(uuid.uuid4()))
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'confirm',7,14,3,command=str(uuid.uuid4()))
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'apply',7,14,3,command=str(uuid.uuid4()))
            with self.assertRaises(subprocess.CalledProcessError):
                sync(token,'keep',7,14,3,command=str(uuid.uuid4()))

        self.assertEqual(edit_event(7,'Source schedule Event','2026-01-20'),'8')
        self.assertEqual(link_state(),'pending_sync|15|7|3|true|null')
        late=[True,'2026-01-21',None,None,None,None,None,None,None,None]
        late_conflict=sync('a','propose',8,15,3,late,command=str(uuid.uuid4()))
        self.assertEqual(late_conflict,{'state':'conflict','outcome':'conflict','version':16,'eventVersion':8})
        self.assertEqual(link_state(),'conflict|16|7|3|false|3')
        unlinked=run('a',f"SELECT app_internal.unlink_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{link_id}',16);")
        self.assertEqual(unlinked,'17')
        self.assertEqual(link_state(),'unlinked|17|7|3|true|null')
        self.assertIsNone(review('a'))
        with self.assertRaises(subprocess.CalledProcessError):
            sync('a','apply',8,16,3)
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{event}');"),'0')
        self.assertEqual(sql(f"SELECT ((EXISTS(SELECT FROM couple_calendar.events WHERE id='{event}') AND EXISTS(SELECT FROM account_platform.resources WHERE id='{source}' AND version=3 AND deleted_at IS NULL))::int);",self.database),'1')
        self.assertEqual(history_count('a','calendar.source.unlink'),'1')
        self.assertEqual(history_count('a','calendar.source.schedule.pending'),'4')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{link_id}' AND event_type='calendar.source.unlinked' AND source_revision=17;",self.database),'1')

    def test_m05_sealed_capsule_recipient_clock_cancel_revoke_and_replay(self):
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

        outsider=uuid.uuid4()
        run(f"""INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active');
          INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
          VALUES (gen_random_uuid(),'{outsider}',repeat('d',64),now()+interval '1 hour');""")
        def seal(cmd,at,recipient=other,zone='America/New_York'):
            return f"""SELECT app_internal.register_time_capsule(repeat('a',64),'{cmd}',
              '{recipient}','{created}','Private title','Sealed body','{at}','{zone}');"""

        def act(key,action,token='b'):
            return f"SELECT app_internal.act_on_time_capsule(repeat('{token}',64),'{key}','{action}');"

        for invalid in [seal(uuid.uuid4(),'infinity'),seal(uuid.uuid4(),'2000-01-01T00:00Z'),
                        seal(uuid.uuid4(),'2099-01-01T00:00Z',zone='No/Zone'),
                        seal(uuid.uuid4(),'2099-01-01T00:00Z',recipient=outsider)]:
            with self.assertRaises(subprocess.CalledProcessError):
                run(invalid)
        self.assertEqual(run("SELECT count(*) FROM special_moments.time_capsules;"),'0')
        due=run("SELECT clock_timestamp()+interval '6 seconds';")
        request=seal(uuid.uuid4(),due)
        key=run(request)
        cancelled=run(seal(uuid.uuid4(),due))
        revoked=run(seal(uuid.uuid4(),due))
        self.assertEqual(run(act(key,'cancel')),'')
        self.assertEqual(run(act(key,'open')),'')
        self.assertEqual(run(act(revoked,'revoke','a')),'{"revoked": true}')
        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes=list(pool.map(run,[act(cancelled,'cancel','a'),act(cancelled,'open')]))
        self.assertEqual(outcomes,['{"cancelled": true}',''])
        with self.assertRaises(subprocess.CalledProcessError):
            run(f"UPDATE special_moments.time_capsules SET unlock_at=now(),content='edited' WHERE id='{key}';")
        with self.assertRaises(subprocess.CalledProcessError):
            run(request.replace('Sealed body','Changed'))
        run(f"SELECT pg_sleep(greatest(0,extract(epoch FROM '{due}'::timestamptz-clock_timestamp())));")
        self.assertEqual(run(request),key)
        self.assertEqual(run(act(cancelled,'open')),'')
        self.assertEqual(run(act(revoked,'open')),'')
        self.assertEqual(run(act(key,'open','a')),'')
        self.assertEqual(run(act(key,'open','d')),'')
        self.assertEqual(run(act(key,'cancel','a')),'')
        listing="SELECT anniversary_id||':'||opened::text FROM app_internal.available_time_capsules(repeat('b',64));"
        self.assertEqual(run(listing),created+':false')
        with ThreadPoolExecutor(max_workers=2) as pool:
            for result in pool.map(run,[act(key,'open')]*2):
                self.assertEqual(json.loads(result),dict(opened=True,title='Private title',content='Sealed body'))
        self.assertEqual(run(listing),created+':true')
        self.assertEqual(run(f"SELECT count(*) FROM app_internal.audit_events WHERE action='capsule.open' AND resource_id='{key}';"),'1')
        self.assertEqual(run(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{key}';"),'0')
        run(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant}';")
        self.assertEqual(run("SELECT anniversary_id IS NULL FROM app_internal.available_time_capsules(repeat('b',64));"),'t')
        self.assertEqual(run(act(key,'revoke','a')),'{"revoked": true}')
        self.assertEqual(run(act(key,'open')),'')
        self.assertEqual(run(listing),'')

    def test_m05_cross_module_contracts_ownership_roles_and_disconnect(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        partner='10000000-0000-4000-8000-000000000002'
        outsider='10000000-0000-4000-8000-000000000003'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active') ON CONFLICT (id) DO NOTHING;",self.database)
        sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES
            ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{partner}',repeat('b',64),now()+interval '1 hour'),
            ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');""",self.database)
        role='calendar_contract_probe_'+uuid.uuid4().hex
        sql(f"""CREATE ROLE {role} NOLOGIN;
          GRANT USAGE ON SCHEMA app_internal TO {role};
          GRANT EXECUTE ON FUNCTION
            app_internal.register_calendar_event(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint),
            app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint),
            app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint),
            app_internal.list_calendar_event_sources(text,uuid),
            app_internal.can_read_resource(text,uuid),
            app_internal.read_calendar_event_detail(text,uuid),
            app_internal.issue_resource_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean),
            app_internal.revoke_resource_grant(text,uuid,uuid,uuid,bigint,boolean),
            app_internal.resource_sharing_options(text,uuid),
            app_internal.process_due_calendar_reminders(text),
            app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean)
          TO {role};""",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def run(token,statement):
            return sql(f"SET ROLE {role}; {statement}",self.database)

        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE (table_schema='bucket_list' AND table_name NOT IN ('items','memberships','history','goals','goal_wishes','contributor_scopes','milestones','tasks','task_assignees','goal_confirmations','achievements','goal_sources','calendar_links','pins','export_requests','trash_contents')) OR (table_schema='couple_interaction' AND table_name NOT IN ('reaction_types','target_settings','source_capabilities','reactions','comments','comment_revisions','comment_mentions','activity_events','notification_refs','audit_events','export_requests','backup_snapshots')) OR (table_schema='special_moments' AND table_name NOT IN ('secret_surprises','time_capsules','reconnect_consents','moments','moment_perspectives','collections','collection_memberships','milestones','love_letters','letter_revisions','letter_recipient_state','time_capsule_items','time_capsule_recipients','time_capsule_confirmations','time_capsule_cancel_confirmations','time_capsule_snapshots','backup_snapshots','export_requests','time_capsule_collaborators','story_links','deletion_requests'));",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema='special_moments' AND table_name='secret_surprises';",self.database),'1')
        self.assertEqual(sql("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE (n.nspname='bucket_list' AND (p.prosecdef OR has_function_privilege('public',p.oid,'execute'))) OR n.nspname IN ('special_moments','couple_interaction');",self.database),'0')
        self.assertEqual(sql("SELECT string_agg(role,',' ORDER BY role) FROM app_internal.resource_role_policies WHERE module='M05' AND kind='event';",self.database),'editor,viewer')
        self.assertEqual(sql("SELECT string_agg(role,',' ORDER BY role) FROM app_internal.resource_role_policies WHERE module='M05' AND kind='anniversary';",self.database),'editor,viewer')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.resource_role_policies WHERE module='M05' AND role NOT IN ('viewer','editor');",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.resources WHERE module='M10';",self.database),'0')
        for table in ['couple_calendar.events','couple_calendar.event_source_links','couple_calendar.event_reminder_configs']:
            self.assertEqual(sql(f"SELECT (has_table_privilege('ourspace_runtime','{table}','INSERT') OR has_table_privilege('ourspace_runtime','{table}','UPDATE') OR has_table_privilege('ourspace_runtime','{table}','DELETE') OR has_table_privilege('ourspace_runtime','{table}','TRUNCATE'))::text;",self.database),'false')

        event=run('a',f"SELECT app_internal.register_calendar_event(repeat('a',64),'{uuid.uuid4()}','Contract Event','personal',NULL,'confirmed',true,'2028-04-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);")
        resources={key:str(uuid.uuid4()) for key in ['m06','m08','m09','m02','m03wrong']}
        sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES
            ('{resources['m06']}','M06','wish','{owner}'),
            ('{resources['m08']}','M08','capsule','{owner}'),
            ('{resources['m09']}','M09','comment','{owner}'),
            ('{resources['m02']}','M02','media','{owner}'),
            ('{resources['m03wrong']}','M03','wish','{owner}');""",self.database)
        for key in ['m06','m08','m09','m02','m03wrong']:
            with self.assertRaises(subprocess.CalledProcessError):
                run('a',f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{resources[key]}','calendar','event',NULL,1,1);")
        self.assertEqual(sql("SELECT count(*) FROM couple_calendar.event_source_links;",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.command_receipts WHERE action='calendar.source.link';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.audit_events WHERE action='calendar.source.link';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.outbox WHERE event_type LIKE 'calendar.source.%';",self.database),'0')
        source_ids=','.join(f"'{value}'" for value in resources.values())
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resources WHERE id IN ({source_ids}) AND deleted_at IS NULL AND version=1;",self.database),'5')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{uuid.uuid4()}','M10','account','{owner}');",self.database)

        def make_space(invitation,space,token):
            sql(f"""BEGIN;
              INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{owner}',repeat('{token}',64));
              UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{partner}',accepted_at=clock_timestamp() WHERE id='{invitation}';
              UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
              INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
              INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{owner}',1),('{space}','{partner}',2);
              COMMIT;""",self.database)
        invitation1,space1=[str(uuid.uuid4()) for _ in range(2)]
        make_space(invitation1,space1,'d')
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}');"),'2')
        self.assertEqual(run('a',f"SELECT string_agg(DISTINCT role,',' ORDER BY role) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}');"),'editor,viewer')
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}') o WHERE o.recipient_id='{outsider}';"),'0')
        self.assertEqual(run('a',f"SELECT recipient_name FROM app_internal.resource_sharing_options(repeat('a',64),'{event}') LIMIT 1;"),'Test Account B')

        commenter_command=str(uuid.uuid4())
        with self.assertRaises(subprocess.CalledProcessError):
            run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{commenter_command}','{event}','{space1}','{partner}','commenter',1,true);")
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{event}';",self.database),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{commenter_command}';",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.outbox WHERE event_type='permission.granted';",self.database),'0')

        viewer_command=str(uuid.uuid4())
        grant_viewer=run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{viewer_command}','{event}','{space1}','{partner}','viewer',1,true);")
        self.assertEqual(run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{viewer_command}','{event}','{space1}','{partner}','viewer',1,true);"),grant_viewer)
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{event}' AND role='viewer' AND revoked_at IS NULL;",self.database),'1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE event_type='permission.granted' AND source_id='{event}';",self.database),'1')
        self.assertEqual(sql(f"SELECT version FROM account_platform.resources WHERE id='{event}';",self.database),'2')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'1')
        self.assertEqual(run('c',f"SELECT app_internal.can_read_resource(repeat('c',64),'{event}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');"),'1')
        self.assertEqual(run('c',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('c',64),'{event}');"),'0')
        with self.assertRaises(subprocess.CalledProcessError):
            run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','viewer',1,true);")
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{event}' AND revoked_at IS NULL;",self.database),'1')

        revoke_command=str(uuid.uuid4())
        self.assertEqual(run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{revoke_command}','{event}','{grant_viewer}',2,true);"),grant_viewer)
        self.assertEqual(run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{revoke_command}','{event}','{grant_viewer}',2,true);"),grant_viewer)
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');"),'0')
        self.assertEqual(sql(f"SELECT version FROM account_platform.resources WHERE id='{event}';",self.database),'3')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.outbox WHERE event_type='permission.revoked' AND source_id='{event}';",self.database),'1')
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event}');"),'2')
        viewer_grant2=run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','viewer',3,true);")
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'1')

        plan,activity,activity2=[str(uuid.uuid4()) for _ in range(3)]
        sql(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES
            ('{plan}','M03','date_plan','{owner}'),('{activity}','M04','activity','{owner}'),('{activity2}','M04','activity','{owner}');""",self.database)
        link1=run('a',f"SELECT app_internal.link_calendar_source(repeat('a',64),'{uuid.uuid4()}','{event}','{plan}','calendar','event',NULL,1,1);")
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        plan_grant=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{plan_grant}','{plan}','{owner}','{partner}','{space1}','viewer');",self.database)
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'1')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;"),'1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{plan_grant}';",self.database)
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{plan}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event}');"),'1')

        run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{viewer_grant2}',4,true);")
        event_editor_grant=run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','editor',5,true);")
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
            ('{uuid.uuid4()}','{plan}','{owner}','{partner}','{space1}','editor'),
            ('{uuid.uuid4()}','{activity}','{owner}','{partner}','{space1}','editor'),
            ('{uuid.uuid4()}','{activity2}','{owner}','{partner}','{space1}','editor');""",self.database)
        link2=run('b',f"SELECT app_internal.link_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{activity}','calendar','event',NULL,1,1);")
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'2')
        self.assertEqual(run('b',f"SELECT app_internal.unlink_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{link1}',1);"),'2')
        self.assertEqual(sql(f"SELECT state||'|'||version FROM couple_calendar.event_source_links WHERE id='{link1}';",self.database),'unlinked|2')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{activity}' AND grantee_id='{partner}' AND role='editor' AND revoked_at IS NULL;",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            run('b',f"SELECT app_internal.unlink_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{link2}',1);")
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_source_links WHERE id='{link2}';",self.database),'linked')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('b',64),'{event}');"),'0')
        run('a',f"SELECT app_internal.revoke_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{event_editor_grant}',6,true);")
        run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event}','{space1}','{partner}','viewer',7,true);")
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event}')::int;"),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            run('b',f"SELECT app_internal.link_calendar_source(repeat('b',64),'{uuid.uuid4()}','{event}','{activity2}','calendar','event',NULL,1,1);")
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.event_source_links WHERE event_id='{event}';",self.database),'2')

        def register_due(token,title):
            return sql(f"""SET ROLE {role}; WITH t AS (SELECT date_trunc('minute',now())+interval '30 minutes' AS a)
              SELECT app_internal.register_calendar_event(repeat('{token}',64),'{uuid.uuid4()}','{title}','personal',NULL,'confirmed',
                false,(a AT TIME ZONE 'UTC')::date,NULL,'UTC',a AT TIME ZONE 'UTC',a,0::smallint,
                (a+interval '1 hour') AT TIME ZONE 'UTC',a+interval '1 hour',0::smallint) FROM t;""",self.database)
        event2=register_due('a','Frozen reminder')
        run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{space1}','{partner}','viewer',1,true);")
        day2=sql(f"SELECT start_date::text FROM couple_calendar.events WHERE id='{event2}';",self.database)
        run('b',f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[60],true);")
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'scheduled')
        sql(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space1}','{owner}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space1}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space1}';
          COMMIT;""",self.database)
        self.assertEqual(sql(f"SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id='{event2}' AND recipient_id='{partner}' AND offset_minutes=60;",self.database),'cancelled')
        self.assertEqual(run('b',"SELECT app_internal.process_due_calendar_reminders(repeat('b',64));"),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{partner}' AND source_id='{event2}';",self.database),'0')
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event2}')::int;"),'1')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event2}');"),'1')
        with self.assertRaises(subprocess.CalledProcessError):
            run('b',f"SELECT app_internal.configure_calendar_reminders(repeat('b',64),'{uuid.uuid4()}','{event2}','{day2}',1,NULL,NULL,NULL,ARRAY[120],true);")
        with self.assertRaises(subprocess.CalledProcessError):
            run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event2}','{space1}','{partner}','editor',2,true);")
        self.assertEqual(run('a',f"SELECT count(*) FROM app_internal.resource_sharing_options(repeat('a',64),'{event2}');"),'0')

        invitation2,space2=[str(uuid.uuid4()) for _ in range(2)]
        make_space(invitation2,space2,'e')
        event3=register_due('a','Expired grace reminder')
        run('a',f"SELECT app_internal.issue_resource_grant(repeat('a',64),'{uuid.uuid4()}','{event3}','{space2}','{partner}','viewer',1,true);")
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event3}')::int;"),'1')
        sql(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
            VALUES ('{space2}','{owner}',now()-interval '31 days');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space2}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space2}';
          COMMIT;""",self.database)
        self.assertEqual(run('b',f"SELECT app_internal.can_read_resource(repeat('b',64),'{event3}')::int;"),'0')
        self.assertEqual(run('b',f"SELECT count(*) FROM app_internal.read_calendar_event_detail(repeat('b',64),'{event3}');"),'0')
        self.assertEqual(sql("SELECT count(*) FROM couple_calendar.event_source_links WHERE source_module NOT IN ('M01','M03','M04');",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE (table_schema='bucket_list' AND table_name NOT IN ('items','memberships','history','goals','goal_wishes','contributor_scopes','milestones','tasks','task_assignees','goal_confirmations','achievements','goal_sources','calendar_links','pins','export_requests','trash_contents')) OR (table_schema='couple_interaction' AND table_name NOT IN ('reaction_types','target_settings','source_capabilities','reactions','comments','comment_revisions','comment_mentions','activity_events','notification_refs','audit_events','export_requests','backup_snapshots')) OR (table_schema='special_moments' AND table_name NOT IN ('secret_surprises','time_capsules','reconnect_consents','moments','moment_perspectives','collections','collection_memberships','milestones','love_letters','letter_revisions','letter_recipient_state','time_capsule_items','time_capsule_recipients','time_capsule_confirmations','time_capsule_cancel_confirmations','time_capsule_snapshots','backup_snapshots','export_requests','time_capsule_collaborators','story_links','deletion_requests'));",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM information_schema.tables WHERE table_schema='special_moments' AND table_name='secret_surprises';",self.database),'1')

    def test_m05_purge_releases_sources_only_once_even_during_unlink(self):
        migrate(database=self.database); seed(self.database)
        owner='10000000-0000-4000-8000-000000000001'
        def query(statement):
            return sql(statement,self.database)
        query(f"""UPDATE account_platform.accounts SET state='active';
            INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{uuid.uuid4()}','{owner}',repeat('a',64),now()+interval '1 hour');""")
        def call(name,args):
            return f"SELECT app_internal.{name}(repeat('a',64),'{uuid.uuid4()}',{args});"
        def event():
            return query(call('register_calendar_event',"'Reference','personal',NULL,'confirmed',true,'2028-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL"))
        first,second,third=event(),event(),event()
        entry=query(call('create_diary_entry_with_metadata',"'2028-02-01'::date,'Private entry','Original',NULL,ARRAY[]::text[]"))
        media=query(call('register_media',f"'Private photo','image/jpeg','media','{uuid.uuid4()}',3,repeat('a',64)"))
        query(call('register_media_usage_link',f"'{media}',NULL,'M05','{first}','{uuid.uuid4()}','event',true"))
        def attach(target,source):
            return query(call('link_calendar_source',f"'{target}','{source}','calendar','event',NULL,1,1"))
        def choices():
            return query(f"SELECT count(*) FROM app_internal.list_calendar_linkable_diary_entries(repeat('a',64),'{third}') WHERE entry_id='{entry}';")
        diary_link=attach(first,entry)
        plan,activity=uuid.uuid4(),uuid.uuid4()
        query(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id)
            VALUES ('{plan}','M03','date_plan','{owner}'),('{activity}','M04','activity','{owner}');""")
        plan_link=attach(first,plan)
        activity_link=attach(first,activity)
        query(f"UPDATE couple_calendar.event_source_links SET state=CASE WHEN id='{plan_link}' THEN 'pending_sync' ELSE 'conflict' END WHERE id IN ('{plan_link}','{activity_link}');")
        trashed=query(call('trash_calendar_event',f"'{first}',1,'event',true"))
        self.assertEqual(choices(),'0')
        query(call('restore_trashed_item',f"'{trashed}'"))
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{first}');"),'3')
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.list_calendar_event_media(repeat('a',64),'{first}');"),'1')
        item=query(call('trash_calendar_event',f"'{first}',3,'event',true"))
        query(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '2 days' WHERE id='{item}'")
        purge=call('purge_trashed_item',f"'{item}'")
        def race(statement):
            gate.wait(timeout=10)
            return query(statement)
        for target,link,statement in [(first,plan_link,purge),(second,None,"SELECT app_internal.purge_expired_trashed_items(repeat('a',64));")]:
            if target==second:
                link=attach(second,entry)
                expired=query(call('trash_calendar_event',f"'{second}',1,'event',true"))
                query(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=clock_timestamp()-interval '1 second' WHERE id='{expired}';")
            gate=Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                cleanup=pool.submit(race,statement)
                unlink=pool.submit(race,call('unlink_calendar_source',f"'{link}',1"))
                self.assertEqual(cleanup.result(),item if target==first else '1')
                try:
                    self.assertEqual(unlink.result(),'2')
                except subprocess.CalledProcessError as error:
                    self.assertIn('calendar unlink conflict',str(error.stderr))
            self.assertEqual(query(statement),item if target==first else '0')
            self.assertEqual(choices(),'1')
            self.assertEqual(query(f"""SELECT count(*) FROM couple_calendar.event_source_links l
                JOIN app_internal.outbox o ON o.source_id=l.id AND o.source_revision=l.version
                JOIN app_internal.audit_events a ON a.command_id=o.command_id AND a.resource_id=l.event_id
                WHERE l.event_id='{target}' AND l.state='unlinked' AND l.version=2
                AND o.event_type='calendar.source.unlinked';"""),'3' if target==first else '1')
        self.assertEqual(query(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{first}' AND revoked_by='{owner}' AND revoked_at IS NOT NULL;"),'1')
        self.assertEqual(query(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{entry}','{media}','{plan}','{activity}') AND deleted_at IS NULL AND version=1;"),'4')
        self.assertNotEqual(attach(third,entry),diary_link)
        self.assertNotEqual(attach(third,plan),plan_link)
        active_link=attach(third,activity)
        self.assertNotEqual(active_link,activity_link)
        self.assertEqual(query(call('cancel_calendar_event',f"'{third}',1,'event',true")),'2')
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.list_calendar_event_sources(repeat('a',64),'{third}');"),'3')
        self.assertEqual(query(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{plan}','{activity}') AND deleted_at IS NULL AND version=1;"),'2')
        final_item=query(call('trash_calendar_event',f"'{third}',2,'event',true"))
        query(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '2 days' WHERE id='{final_item}'")
        runtime_unlink="SET ROLE ourspace_runtime; "+call('unlink_calendar_source',f"'{third}','{active_link}',1")
        gate=Barrier(2)
        with ThreadPoolExecutor(max_workers=2) as pool:
            cleanup=pool.submit(race,call('purge_trashed_item',f"'{final_item}'"))
            denied=pool.submit(race,runtime_unlink)
            self.assertEqual(cleanup.result(),final_item)
            with self.assertRaises(subprocess.CalledProcessError) as rejection:
                denied.result()
            self.assertIn('calendar unlink denied',str(rejection.exception.stderr))
        self.assertEqual(query(f"SELECT count(*) FROM app_internal.outbox WHERE source_id='{active_link}' AND event_type='calendar.source.unlinked' AND source_revision=2;"),'1')
