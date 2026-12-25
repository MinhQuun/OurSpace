from .db_common import (
    Path,
    ROOT,
    ThreadPoolExecutor,
    base64,
    hashlib,
    hmac,
    json,
    migrate,
    secrets,
    seed,
    sql,
    subprocess,
    tempfile,
    time,
    uuid,
)


class AccountPlatformCases:
    def test_account_export_artifact_retry_bytes_and_access(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');", self.database)
        role='artifact_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.create_account_export_artifact(text,uuid),app_internal.read_account_export_artifact(text,uuid) TO {role};", self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def create(rollback=False):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.create_account_export_artifact(repeat('a',64),'{command}'); {'ROLLBACK' if rollback else 'COMMIT'};",self.database)
        create(rollback=True)
        self.assertEqual(sql("SELECT count(*) FROM account_platform.account_export_artifacts;",self.database),'0')
        with ThreadPoolExecutor(max_workers=2) as pool:
            identifiers=list(pool.map(lambda _: create(),range(2)))
        self.assertEqual(identifiers[0],identifiers[1])
        artifact=identifiers[0]
        def read(token='a',identifier=artifact):
            return json.loads(sql(f"SET ROLE {role}; SELECT coalesce(json_agg(json_build_object('bytes',encode(payload,'hex'),'sha256',sha256)),'[]') FROM app_internal.read_account_export_artifact(repeat('{token}',64),'{identifier}');",self.database))
        result=read()[0]
        payload=bytes.fromhex(result['bytes'])
        self.assertEqual(hashlib.sha256(payload).hexdigest(),result['sha256'])
        self.assertEqual(json.loads(payload)['account_id'],a)
        self.assertEqual(json.loads(payload)['section'],'m10.account_profile_preferences')
        self.assertEqual(read('b'),[])
        self.assertEqual(read('c'),[])
        self.assertEqual(read(identifier=str(uuid.uuid4())),[])
        for statement in [f"UPDATE account_platform.account_export_artifacts SET payload=convert_to('changed','UTF8') WHERE id='{artifact}'", f"UPDATE account_platform.account_export_artifacts SET account_id='{b}' WHERE id='{artifact}'"]:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        sql(f"UPDATE account_platform.profiles SET bio='new profile version' WHERE user_id='{a}';",self.database)
        self.assertEqual(create(),artifact)
        self.assertEqual(read()[0],result)
        expired=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.account_export_artifacts(id,account_id,section,payload,created_at,expires_at) VALUES ('{expired}','{a}','m10.account_profile_preferences',convert_to('expired','UTF8'),now()-interval '2 hours',now()-interval '1 hour');",self.database)
        self.assertEqual(read(identifier=expired),[])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM account_platform.account_export_artifacts;",self.database)
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table};",self.database),'1')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        self.assertEqual(read(),[])
        with self.assertRaises(subprocess.CalledProcessError): create()
        self.assertEqual(sql("SELECT count(*) FROM account_platform.export_jobs;",self.database),'0')

    def test_account_export_section_live_owner_allowlist(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');", self.database)
        sql(f"UPDATE account_platform.profiles SET display_name='Synthetic A',nickname='A only',birthday='2000-02-29',bio='Private A' WHERE user_id='{a}'; UPDATE account_platform.profiles SET bio='Private B sentinel' WHERE user_id='{b}'; INSERT INTO account_platform.personal_preferences(user_id,theme,font_scale) VALUES ('{a}','dark',1.25);", self.database)
        role='export_section_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role};", self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='a'):
            return json.loads(sql(f"SET ROLE {role}; SELECT app_internal.export_my_account_section(repeat('{token}',64));",self.database))
        with self.assertRaises(subprocess.CalledProcessError): read()
        sql(f"GRANT EXECUTE ON FUNCTION app_internal.export_my_account_section(text) TO {role};",self.database)
        section=read()
        self.assertEqual(set(section),{'schema_version','section','account_id','profile','personal_preferences'})
        self.assertEqual(section['account_id'],a)
        self.assertEqual(section['section'],'m10.account_profile_preferences')
        self.assertEqual(section['schema_version'],1)
        self.assertEqual(section['profile'],{'display_name':'Synthetic A','nickname':'A only','birthday':'2000-02-29','bio':'Private A','version':'2'})
        self.assertEqual(set(section['personal_preferences']),{'theme','language','timezone','date_format','hour_cycle','reduced_motion','font_scale','version'})
        self.assertEqual(section['personal_preferences']['font_scale'],'1.25')
        self.assertNotIn('Private B sentinel',json.dumps(section))
        self.assertEqual(read('b')['profile']['bio'],'Private B sentinel')
        self.assertIsNone(read('b')['personal_preferences'])
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"SET ROLE {role}; SELECT * FROM account_platform.profiles;",self.database)
        with self.assertRaises(subprocess.CalledProcessError): read('c')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): read()
        # A historical session must still satisfy expires_at > created_at.
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,created_at,expires_at) VALUES ('{uuid.uuid4()}','{b}',repeat('d',64),now()-interval '2 hours',now()-interval '1 hour');",self.database)
        with self.assertRaises(subprocess.CalledProcessError): read('d')
        self.assertEqual(read('b')['account_id'],b)
        self.assertEqual(sql("SELECT count(*) FROM account_platform.export_jobs;",self.database),'0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.command_receipts;",self.database),'0')

    def test_personal_preference_commands_session_isolation_and_retry(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b'),(a,'c')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='preference_commands_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_personal_preferences(text),app_internal.update_personal_preferences(text,uuid,bigint,text,text,text,text,text,text,numeric) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='a'):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(p),'[]') FROM app_internal.read_personal_preferences(repeat('{token}',64)) p; COMMIT;",self.database))
        def update(token='a',version=0,theme='dark',command=None,scale='1.5',rollback=False):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.update_personal_preferences(repeat('{token}',64),'{command or uuid.uuid4()}',{version},'{theme}','vi-VN','UTC','yyyy-MM-dd','h12','reduce',{scale}); {'ROLLBACK' if rollback else 'COMMIT'};",self.database)
        initial=read()
        self.assertEqual(initial[0]['version'],0)
        self.assertEqual(read('b'),initial)
        self.assertEqual(read('d'),[])
        update(rollback=True)
        self.assertEqual(read(),initial)
        command=str(uuid.uuid4())
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _: update(command=command),range(2))),[a,a])
        self.assertEqual(update(command=command,scale='1.50'),a)
        self.assertEqual(read('c')[0]['version'],1)
        self.assertEqual(read('b'),initial)
        for args in [dict(command=command,theme='light'),dict(version=0),dict(token='d'),dict(version=1,scale='1.555'),dict(version=1,theme='invalid')]:
            with self.assertRaises(subprocess.CalledProcessError): update(**args)
        def compete(token):
            try: update(token=token,version=1); return True
            except subprocess.CalledProcessError: return False
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sum(pool.map(compete,['a','c'])),1)
        self.assertEqual(read()[0]['version'],2)
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};',self.database),'2')
        update(token='b')
        self.assertEqual(read()[0]['version'],2)
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        self.assertEqual(read(),[])
        with self.assertRaises(subprocess.CalledProcessError): update(command=command)
        self.assertEqual(read('b')[0]['version'],1)

    def test_personal_preferences_constraints_identity_and_isolation(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        before=sql('SELECT json_agg(p ORDER BY user_id) FROM account_platform.profiles p;',self.database)
        sql(f"INSERT INTO account_platform.personal_preferences(user_id,version) VALUES ('{a}',99),('{b}',99);",self.database)
        def read(actor):
            return json.loads(sql(f"SELECT row_to_json(p) FROM account_platform.personal_preferences p WHERE user_id='{actor}';",self.database))
        initial=read(a)
        self.assertEqual(initial['version'],1)
        self.assertEqual(initial['theme'],'system')
        self.assertEqual(initial['language'],'vi-VN')
        self.assertEqual(initial['timezone'],'Asia/Ho_Chi_Minh')
        other=read(b)
        sql(f"UPDATE account_platform.personal_preferences SET theme='dark',timezone='America/New_York',date_format='yyyy-MM-dd',hour_cycle='h12',reduced_motion='reduce',font_scale=1.5,version=100 WHERE user_id='{a}';",self.database)
        self.assertEqual(read(a)['version'],2)
        self.assertEqual(read(a)['font_scale'],1.5)
        self.assertEqual(read(b),other)
        for field,value in [('theme',"'invalid'"),('language',"'unknown'"),('timezone',"'EST'"),('timezone',"'Not/AZone'"),('timezone',"'posix/UTC'"),('date_format',"'invalid'"),('hour_cycle',"'h25'"),('reduced_motion',"'force-animation'"),('font_scale','0.9'),('font_scale','2.1'),('user_id',f"'{uuid.uuid4()}'")]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"UPDATE account_platform.personal_preferences SET {field}={value} WHERE user_id='{a}';",self.database)
        sql(f"BEGIN; UPDATE account_platform.personal_preferences SET theme='light' WHERE user_id='{a}'; ROLLBACK;",self.database)
        self.assertEqual(read(a)['theme'],'dark')
        self.assertEqual(read(a)['version'],2)
        sql(f"UPDATE account_platform.personal_preferences SET timezone='UTC',font_scale=2 WHERE user_id='{a}';",self.database)
        self.assertEqual(read(a)['version'],3)
        self.assertEqual(sql('SELECT json_agg(p ORDER BY user_id) FROM account_platform.profiles p;',self.database),before)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        role='preferences_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.personal_preferences TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.personal_preferences; COMMIT;',self.database),'0')

    def test_partner_profile_projects_exact_fields_and_live_source_rights(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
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
        sql(f"UPDATE account_platform.profiles SET nickname='Synthetic nickname',birthday='2000-02-29',bio='Synthetic private bio' WHERE user_id='{a}';",self.database)
        role='profile_read_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_partner_profile(text,uuid),app_internal.list_my_profile_field_grants(text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='b',target=space):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.read_partner_profile(repeat('{token}',64),'{target}'); COMMIT;",self.database))
        def listing(token):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(g),'[]') FROM app_internal.list_my_profile_field_grants(repeat('{token}',64)) g; COMMIT;",self.database))
        self.assertEqual(read(),{})
        for field in ['nickname','birthday','avatar_ref']:
            sql(f"INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{uuid.uuid4()}','{a}','{field}','{b}','{space}');",self.database)
        expected={'nickname':'Synthetic nickname','birthday':'2000-02-29'}
        self.assertEqual(read(),expected)
        self.assertEqual(read('a'),{})
        self.assertEqual(read('c'),{})
        self.assertEqual(read(target=str(uuid.uuid4())),{})
        self.assertEqual(len(listing('a')),3)
        self.assertEqual(listing('b'),[])
        self.assertEqual(listing('c'),[])
        media,source_grant=str(uuid.uuid4()),str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{media}','M02','media','{a}'); UPDATE account_platform.profiles SET avatar_ref='{media}' WHERE user_id='{a}';",self.database)
        self.assertEqual(read(),expected)
        sql(f"INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('{source_grant}','{media}','{a}','{b}','{space}','viewer');",self.database)
        self.assertEqual(read(),dict(expected,avatar_ref=media))
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{source_grant}';",self.database)
        self.assertEqual(read(),expected)
        sql("UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp() WHERE field='birthday';",self.database)
        self.assertEqual(read(),{'nickname':'Synthetic nickname'})
        sql(f"UPDATE account_platform.profiles SET nickname=NULL WHERE user_id='{a}';",self.database)
        self.assertEqual(read(),{'nickname':None})
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{b}';",self.database)
        self.assertEqual(read(),{})
        sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{b}',repeat('d',64),now()+interval '1 hour');",self.database)
        self.assertEqual(read('d'),{'nickname':None})
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        self.assertEqual(read('d'),{})  # No processing window authorizes this fixture.
        visible=json.loads(sql(f"BEGIN; INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{a}'); SET LOCAL ROLE {role}; SELECT app_internal.read_partner_profile(repeat('d',64),'{space}'); ROLLBACK;",self.database))
        self.assertEqual(visible,{'nickname':None})
        sql(f"INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{space}','{a}',clock_timestamp()-interval '31 days');",self.database)
        self.assertEqual(read('d'),{})
        self.assertEqual(len(listing('a')),3)  # Owner can still inspect/revoke history.

    def test_profile_field_revoke_owner_atomicity_and_frozen_space(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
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
        grants=[str(uuid.uuid4()),str(uuid.uuid4())]
        for i,field in enumerate(['birthday','bio']):
            sql(f"INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{grants[i]}','{a}','{field}','{b}','{space}');",self.database)
        role='profile_revoke_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.revoke_profile_field_grant(text,uuid,uuid,uuid,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def revoke(token='a',cmd=command,profile=a,target=grants[0],version=1,confirmed='true',ending='COMMIT'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.revoke_profile_field_grant(repeat('{token}',64),'{cmd}','{profile}','{target}',{version},{confirmed}); {ending};",self.database)
        for args in [dict(token='b'),dict(token='c'),dict(profile=b),dict(target=str(uuid.uuid4())),dict(version=2),dict(confirmed='false'),dict(confirmed='NULL')]:
            with self.assertRaises(subprocess.CalledProcessError): revoke(**args)
        revoke(ending='ROLLBACK')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'2')
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _:revoke(),range(2))),[grants[0],grants[0]])
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): revoke(target=grants[1])
        with self.assertRaises(subprocess.CalledProcessError): revoke(cmd=str(uuid.uuid4()),version=2)
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        second=str(uuid.uuid4())
        self.assertEqual(revoke(cmd=second,target=grants[1],version=2),grants[1])
        self.assertEqual(revoke(),grants[0])
        self.assertEqual(sql(f"SELECT version FROM account_platform.profiles WHERE user_id='{a}';",self.database),'3')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'0')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): revoke()

    def test_profile_field_issue_confirmation_concurrency_and_lifecycle(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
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
        role='profile_issue_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.issue_profile_field_grant(text,uuid,uuid,uuid,uuid,text,bigint,boolean) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        command=str(uuid.uuid4())
        def issue(token='a',cmd=command,profile=a,recipient=b,field='birthday',version=1,confirmed='true',target_space=space,ending='COMMIT'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.issue_profile_field_grant(repeat('{token}',64),'{cmd}','{profile}','{target_space}','{recipient}','{field}',{version},{confirmed}); {ending};",self.database)
        for args in [dict(confirmed='false'),dict(confirmed='NULL'),dict(token='c'),dict(token='b'),dict(profile=b),dict(recipient=a),dict(recipient=str(uuid.uuid4())),dict(field='email'),dict(target_space=str(uuid.uuid4())),dict(version=2)]:
            with self.assertRaises(subprocess.CalledProcessError): issue(**args)
        issue(ending='ROLLBACK')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        with ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda _:issue(),range(2)))
        self.assertEqual(results[0],results[1])
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        self.assertEqual(sql(f"SELECT version FROM account_platform.profiles WHERE user_id='{a}';",self.database),'2')
        with self.assertRaises(subprocess.CalledProcessError): issue(field='bio')
        with self.assertRaises(subprocess.CalledProcessError): issue(cmd=str(uuid.uuid4()))
        sql('UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp();',self.database)
        self.assertEqual(issue(),results[0])
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'0')
        new_grant=issue(cmd=str(uuid.uuid4()),version=2)
        self.assertNotEqual(new_grant,results[0])
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): issue()
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): issue(token='b',profile=b,recipient=a,cmd=str(uuid.uuid4()))

    def test_couple_profile_reads_history_and_disconnect_window(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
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
        outsider=str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active'); INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{outsider}',repeat('c',64),now()+interval '1 hour');",self.database)
        role='couple_read_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_couple_profile(text,uuid),app_internal.read_couple_profile_history(text,uuid,bigint) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token='a',history=False,before='NULL',target=space):
            call=f"app_internal.read_couple_profile_history(repeat('{token}',64),'{target}',{before})" if history else f"app_internal.read_couple_profile(repeat('{token}',64),'{target}')"
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(r),'[]') FROM {call} r; COMMIT;",self.database))
        self.assertEqual(read(),[dict(space_id=space,title=None,accent=None,version=0,updated_by=None,updated_at=None)])
        self.assertEqual(read(history=True),[])
        sql(f"INSERT INTO account_platform.couple_profiles(space_id,title,updated_by) VALUES ('{space}','Synthetic first title','{a}');",self.database)
        sql(f"DO $test$ BEGIN FOR i IN 2..52 LOOP UPDATE account_platform.couple_profiles SET title='Synthetic title '||i,updated_by='{b}' WHERE space_id='{space}'; END LOOP; END $test$;",self.database)
        self.assertEqual(read(),read('b'))
        self.assertEqual(read()[0]['version'],52)
        self.assertEqual(read()[0]['updated_by'],b)
        page=read(history=True)
        self.assertEqual([r['version'] for r in page],list(range(52,2,-1)))
        older=read('b',history=True,before=page[-1]['version'])
        self.assertEqual([r['version'] for r in older],[2,1])
        self.assertEqual(older[-1]['actor_id'],a)
        self.assertEqual(older[-1]['title'],'Synthetic first title')
        for history in [False,True]:
            self.assertEqual(read('c',history=history),[])  # Valid outsider session.
            self.assertEqual(read('d',history=history),[])
            self.assertEqual(read(history=history,target=str(uuid.uuid4())),[])
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        self.assertEqual(read(),[])
        self.assertEqual(read(history=True),[])
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        self.assertEqual(read('b'),[])
        visible=json.loads(sql(f"BEGIN; INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{space}','{b}'); SET LOCAL ROLE {role}; SELECT json_agg(r) FROM app_internal.read_couple_profile_history(repeat('b',64),'{space}',3) r; ROLLBACK;",self.database))
        self.assertEqual([r['version'] for r in visible],[2,1])
        sql(f"INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{space}','{b}',clock_timestamp()-interval '31 days');",self.database)
        self.assertEqual(read('b'),[])
        self.assertEqual(read('b',history=True),[])

    def test_couple_profile_command_concurrency_and_lifecycle(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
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
        role='couple_update_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.update_couple_profile(text,uuid,uuid,bigint,text,text) TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def update(token='a',version=0,title='Synthetic title',accent='#1a2b3c',command=None,target=space,rollback=False):
            accent_sql='NULL' if accent is None else chr(39)+accent+chr(39)
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.update_couple_profile(repeat('{token}',64),'{command or uuid.uuid4()}','{target}',{version},{'NULL' if title is None else chr(39)+title+chr(39)},{accent_sql}); {'ROLLBACK' if rollback else 'COMMIT'};",self.database)
        for args in [dict(token='c'),dict(target=str(uuid.uuid4())),dict(version=-1),dict(title=' '),dict(title='x'*121),dict(accent='purple'),dict(accent='#12345')]:
            with self.assertRaises(subprocess.CalledProcessError): update(**args)
        update(rollback=True)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profiles;',self.database),'0')
        command=str(uuid.uuid4())
        with ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda _: update(command=command),range(2)))
        self.assertEqual(results,[space,space])
        with self.assertRaises(subprocess.CalledProcessError): update(command=command,title='Changed replay')
        def competing(token):
            try:
                update(token=token,version=1,title='Edit by '+token)
                return token
            except subprocess.CalledProcessError:
                return None
        with ThreadPoolExecutor(max_workers=2) as pool:
            winners=[x for x in pool.map(competing,['a','b']) if x]
        self.assertEqual(len(winners),1)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'2')
        self.assertEqual(sql('SELECT title FROM account_platform.couple_profiles;',self.database),'Edit by '+winners[0])
        self.assertEqual(sql('SELECT accent FROM account_platform.couple_profiles;',self.database),'#1a2b3c')
        update(token='b',version=2,title=None)
        self.assertEqual(sql('SELECT updated_by FROM account_platform.couple_profiles;',self.database),b)
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};',self.database),'3')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'3')
        self.assertEqual(update(command=command),space)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'3')
        sql(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(command=command)
        sql(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space}'; UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError): update(token='b',version=3)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'3')

    def test_couple_profile_revision_history_identity_and_privacy(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        sql(f"INSERT INTO account_platform.couple_profiles(space_id,title,updated_by,version) VALUES ('{space}','Synthetic shared title','{a}',99);",self.database)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'1')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'1')
        sql(f"BEGIN; UPDATE account_platform.couple_profiles SET title='Rolled back title',updated_by='{b}'; ROLLBACK;",self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_profile_revisions;',self.database),'1')
        sql(f"UPDATE account_platform.couple_profiles SET title='Synthetic second title',updated_by='{b}',version=99;",self.database)
        rows=json.loads(sql('SELECT json_agg(r ORDER BY version) FROM (SELECT version,title,actor_id FROM account_platform.couple_profile_revisions) r;',self.database))
        self.assertEqual(rows,[{'version':1,'title':'Synthetic shared title','actor_id':a},{'version':2,'title':'Synthetic second title','actor_id':b}])
        for statement in ["UPDATE account_platform.couple_profiles SET title=' '","UPDATE account_platform.couple_profiles SET title=repeat('x',121)",f"UPDATE account_platform.couple_profiles SET updated_by='{uuid.uuid4()}'",f"UPDATE account_platform.couple_profiles SET space_id='{uuid.uuid4()}'",'DELETE FROM account_platform.couple_profiles',"UPDATE account_platform.couple_profile_revisions SET title='tampered'",'DELETE FROM account_platform.couple_profile_revisions']:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        role='couple_profile_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.couple_profiles,account_platform.couple_profile_revisions TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        for table in ['couple_profiles','couple_profile_revisions']:
            self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.{table}; COMMIT;',self.database),'0')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql('UPDATE account_platform.couple_profiles SET title=NULL;',self.database)
        self.assertEqual(sql('SELECT version FROM account_platform.couple_profiles;',self.database),'3')

    def test_profile_field_grant_binding_and_irreversible_revocation(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        invitation,space,grant=[str(uuid.uuid4()) for _ in range(3)]
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'0')
        sql(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space}','{a}',1),('{space}','{b}',2);
COMMIT;""",self.database)
        def insert(field='birthday',recipient=b,space_id=space,grant_id=None):
            return sql(f"INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ('{grant_id or uuid.uuid4()}','{a}','{field}','{recipient}','{space_id}');",self.database)
        for args in [dict(field='email'),dict(field='*'),dict(recipient=a),dict(recipient=str(uuid.uuid4())),dict(space_id=str(uuid.uuid4()))]:
            with self.assertRaises(subprocess.CalledProcessError): insert(**args)
        insert(grant_id=grant)
        with self.assertRaises(subprocess.CalledProcessError): insert()
        for statement in ["UPDATE account_platform.profile_field_grants SET field='bio'",f"UPDATE account_platform.profile_field_grants SET profile_id='{b}'",'DELETE FROM account_platform.profile_field_grants']:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        role='profile_grant_probe_'+uuid.uuid4().hex
        sql(f'CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA account_platform TO {role}; GRANT SELECT ON account_platform.profile_field_grants TO {role};',self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        self.assertEqual(sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM account_platform.profile_field_grants; COMMIT;',self.database),'0')
        sql('UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp();',self.database)
        for statement in ['UPDATE account_platform.profile_field_grants SET revoked_at=NULL','UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp()']:
            with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
        insert()  # New explicit grant is a new identity, never resurrection.
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants;',self.database),'2')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profile_field_grants WHERE revoked_at IS NULL;',self.database),'1')

    def test_own_profile_private_update_conflict_replay_and_atomicity(self):
        migrate(database=self.database)
        seed(self.database)
        a='10000000-0000-4000-8000-000000000001'
        b='10000000-0000-4000-8000-000000000002'
        sql("UPDATE account_platform.accounts SET state='active';",self.database)
        for actor,token in [(a,'a'),(b,'b')]:
            sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{actor}',repeat('{token}',64),now()+interval '1 hour');",self.database)
        role='profile_probe_'+uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.read_my_profile(text),app_internal.update_my_profile(text,uuid,bigint,text,text,date,text) TO {role};",self.database)
        self.addCleanup(lambda: sql(f'DROP ROLE {role};'))
        def read(token):
            return json.loads(sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT coalesce(json_agg(row_to_json(p)),'[]'::json) FROM app_internal.read_my_profile(repeat('{token}',64)) p; COMMIT;",self.database))
        command=str(uuid.uuid4())
        def update(token='a',cmd=command,version=1,name="'Synthetic name'",nickname="'Synthetic nickname'",birthday="'2000-02-29'",bio="'Synthetic private bio'",ending='COMMIT'):
            return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.update_my_profile(repeat('{token}',64),'{cmd}',{version},{name},{nickname},{birthday}::date,{bio}); {ending};",self.database)
        self.assertEqual(read('a')[0]['user_id'],a)
        self.assertEqual(read('b')[0]['user_id'],b)
        self.assertIsNone(read('b')[0]['bio'])
        self.assertEqual(read('c'),[])
        for args in [dict(token='c'),dict(name="''"),dict(name="E'\\t'"),dict(birthday="'infinity'"),dict(birthday="'2001-02-29'"),dict(nickname="repeat('x',121)"),dict(bio="repeat('x',4001)"),dict(version=2)]:
            with self.assertRaises(subprocess.CalledProcessError): update(**args)
        update(ending='ROLLBACK')
        self.assertEqual(read('a')[0]['version'],1)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{command}';",self.database),'0')
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _:update(),range(2))),[a,a])
        self.assertEqual(read('a')[0],{'user_id':a,'display_name':'Synthetic name','nickname':'Synthetic nickname','birthday':'2000-02-29','bio':'Synthetic private bio','avatar_ref':None,'version':2})
        self.assertIsNone(read('b')[0]['bio'])
        for table in ['command_receipts','audit_events','outbox']:
            self.assertEqual(sql(f"SELECT count(*) FROM app_internal.{table} WHERE command_id='{command}';",self.database),'1')
        with self.assertRaises(subprocess.CalledProcessError): update(name="'changed replay'")
        with self.assertRaises(subprocess.CalledProcessError): update(cmd=str(uuid.uuid4()))
        def competing(_):
            try: return update(cmd=str(uuid.uuid4()),version=2,name="'Next name'",nickname='NULL',birthday='NULL',bio='NULL')
            except subprocess.CalledProcessError: return 'conflict'
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertCountEqual(list(pool.map(competing,range(2))),[a,'conflict'])
        self.assertEqual(read('a')[0]['version'],3)
        self.assertIsNone(read('a')[0]['bio'])
        self.assertEqual(update(),a)  # Replay old receipt never overwrites later profile.
        self.assertEqual(read('a')[0]['display_name'],'Next name')
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f"UPDATE account_platform.profiles SET user_id='{uuid.uuid4()}' WHERE user_id='{a}';",self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT * FROM account_platform.profiles; COMMIT;',self.database)
        sql("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('a',64);",self.database)
        self.assertEqual(read('a'),[])
        with self.assertRaises(subprocess.CalledProcessError): update()
        self.assertEqual(read('b')[0]['user_id'],b)

    def test_pairing_request_budget_concurrency_identity_and_expiry(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        role = 'budget_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.consume_pairing_request(text,text) TO {role}; UPDATE account_platform.accounts SET state='active';",self.database)
        try:
            for account,token in [(a,'a'),(a,'b'),(b,'c')]:
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
            def consume(token='a',action='inspect'):
                return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT allowed::text || ':' || retry_after::text FROM app_internal.consume_pairing_request(repeat('{token}',64),'{action}'); COMMIT;",self.database)
            with self.assertRaises(subprocess.CalledProcessError): consume()
            sql("INSERT INTO app_internal.pairing_request_policies VALUES ('inspect',3,60),('revoke',2,60);",self.database)
            with ThreadPoolExecutor(max_workers=8) as pool:
                results=list(pool.map(lambda i: consume('a' if i%2 else 'b'),range(8)))
            self.assertEqual(results.count('true:0'),3)
            self.assertEqual(sum(value.startswith('false:') for value in results),5)
            self.assertTrue(all(1 <= int(v.split(':')[1]) <= 60 for v in results if v.startswith('false:')))
            self.assertEqual(consume('c'),'true:0')
            self.assertEqual(consume('a','revoke'),'true:0')
            self.assertEqual(sql(f"SELECT requests FROM app_internal.pairing_request_budgets WHERE account_id='{a}' AND action='inspect';",self.database),'3')
            sql(f"UPDATE app_internal.pairing_request_budgets SET window_started_at=now()-interval '61 seconds' WHERE account_id='{a}';",self.database)
            self.assertEqual(consume(),'true:0')
            with self.assertRaises(subprocess.CalledProcessError): consume('d')
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f'BEGIN; SET LOCAL ROLE {role}; SELECT * FROM app_internal.pairing_request_budgets; COMMIT;',self.database)
            sql("UPDATE account_platform.sessions SET revoked_at=now() WHERE token_hash=repeat('a',64);",self.database)
            with self.assertRaises(subprocess.CalledProcessError): consume()
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_pairing_identity_inspection_is_capability_and_participant_scoped(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        c = str(uuid.uuid4())
        key = str(uuid.uuid4())
        role = 'inspect_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.inspect_pairing_invitation(text,uuid,text),app_internal.list_pairing_invitations(text) TO {role}; INSERT INTO account_platform.accounts(id) VALUES ('{c}'); UPDATE account_platform.accounts SET state='active';",self.database)
        try:
            for account,token in [(a,'a'),(b,'b'),(c,'c')]:
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
            sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{key}','{a}',repeat('d',64));",self.database)
            def inspect(actor,digest='e',columns='count(*)'):
                return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT {columns} FROM app_internal.inspect_pairing_invitation(repeat('{actor}',64),'{key}',repeat('{digest}',64)); COMMIT;",self.database)
            def listing(actor):
                return sql(f"BEGIN; SET LOCAL ROLE {role}; SELECT count(*) FROM app_internal.list_pairing_invitations(repeat('{actor}',64)); COMMIT;",self.database)
            self.assertEqual(inspect('a'),'1')
            self.assertEqual(inspect('b'),'0')
            self.assertEqual(inspect('e','d'),'0')
            self.assertEqual(inspect('b','d','creator_id'),a)
            self.assertEqual(inspect('b','d','recipient_id IS NULL'),'t')
            self.assertEqual(listing('b'),'0')
            sql(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{key}';",self.database)
            self.assertEqual(inspect('c','d'),'0')
            self.assertEqual(inspect('b'),'1')
            self.assertEqual(listing('b'),'1')
            fields=json.loads(inspect('a',columns='row_to_json(inspect_pairing_invitation)'))
            self.assertEqual(set(fields),{'id','state','expires_at','version','creator_id','creator_name','recipient_id','recipient_name','space_id'})
            self.assertEqual(fields['recipient_id'],b)
            sql(f"UPDATE account_platform.accounts SET state='deactivated' WHERE id='{b}';",self.database)
            self.assertEqual(inspect('b'),'0')
            self.assertEqual(inspect('a',columns='recipient_name IS NULL'),'t')
            sql(f"UPDATE account_platform.pairing_invitations SET state='revoked',ended_at=clock_timestamp() WHERE id='{key}';",self.database)
            self.assertEqual(inspect('c','d'),'0')
            self.assertEqual(inspect('a',columns='state'),'revoked')
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_final_pairing_confirmation_runtime_concurrency_and_rollback(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        c = str(uuid.uuid4())
        role = 'confirm_test_' + uuid.uuid4().hex
        sql(f"CREATE ROLE {role} NOLOGIN; GRANT USAGE ON SCHEMA app_internal TO {role}; GRANT EXECUTE ON FUNCTION app_internal.confirm_pairing(text,uuid,uuid,uuid,bigint,boolean) TO {role}; INSERT INTO account_platform.accounts(id) VALUES ('{c}'); UPDATE account_platform.accounts SET state='active';",self.database)
        try:
            for account,token in [(a,'a'),(b,'b'),(c,'c')]:
                sql(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{account}',repeat('{token}',64),now()+interval '1 hour');",self.database)
            def invite(creator):
                key=str(uuid.uuid4())
                sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{key}','{creator}','{secrets.token_hex(32)}'); UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp() WHERE id='{key}';",self.database)
                return key
            first,second=invite(a),invite(c)
            def command(key=first,actor='a',recipient=b,version=2,confirmed='true',receipt=None,suffix=''):
                return f"BEGIN; SET LOCAL ROLE {role}; SELECT app_internal.confirm_pairing(repeat('{actor}',64),'{receipt or uuid.uuid4()}','{key}','{recipient}',{version},{confirmed}); {suffix} COMMIT;"
            def denied(statement):
                with self.assertRaises(subprocess.CalledProcessError): sql(statement,self.database)
            for statement in [command(actor='b'),command(recipient=c),command(version=1),command(confirmed='false'),command(suffix='SELECT 1/0;')]:
                denied(statement)
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;',self.database),'0')
            self.assertEqual(sql('SELECT count(*) FROM app_internal.audit_events;',self.database),'0')
            self.assertEqual(sql(f"SELECT state FROM account_platform.pairing_invitations WHERE id='{first}';",self.database),'awaiting_confirmation')
            receipt1,receipt2=str(uuid.uuid4()),str(uuid.uuid4())
            statements=[command(receipt=receipt1),command(key=second,actor='c',receipt=receipt2)]
            def attempt(statement):
                try: return sql(statement,self.database)
                except subprocess.CalledProcessError: return 'denied'
            with ThreadPoolExecutor(max_workers=2) as pool:
                outcomes=list(pool.map(attempt,statements))
            self.assertEqual(outcomes.count('denied'),1)
            winner=0 if outcomes[0]!='denied' else 1
            self.assertEqual(sql(statements[winner],self.database),outcomes[winner])
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_spaces;',self.database),'1')
            self.assertEqual(sql('SELECT count(*) FROM account_platform.couple_memberships;',self.database),'2')
            for table in ['command_receipts','audit_events','outbox']:
                self.assertEqual(sql(f'SELECT count(*) FROM app_internal.{table};',self.database),'1')
            denied(f'BEGIN; SET LOCAL ROLE {role}; SELECT * FROM account_platform.couple_memberships; COMMIT;')
            self.assertEqual(sql("SELECT count(*) FROM account_platform.pairing_invitations WHERE state='awaiting_confirmation';",self.database),'1')
        finally:
            sql(f'DROP OWNED BY {role}; DROP ROLE {role};',self.database)

    def test_pairing_invitation_consent_expiry_and_immutability(self):
        migrate(database=self.database)
        seed(self.database)
        a = '10000000-0000-4000-8000-000000000001'
        b = '10000000-0000-4000-8000-000000000002'
        invitation = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{invitation}','{a}',repeat('a',64));", self.database)
        self.assertEqual(sql("SELECT expires_at-created_at = interval '48 hours' FROM account_platform.pairing_invitations;", self.database), 't')
        def denied(statement):
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        denied("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp();")
        denied(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{a}',accepted_at=clock_timestamp();")
        denied("UPDATE account_platform.pairing_invitations SET state='expired',ended_at=clock_timestamp();")
        sql(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=clock_timestamp();", self.database)
        self.assertEqual(sql("SELECT state || ':' || version FROM account_platform.pairing_invitations;", self.database), 'awaiting_confirmation:2')
        denied("UPDATE account_platform.pairing_invitations SET state='pending',accepted_by=NULL,accepted_at=NULL;")
        sql("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp();", self.database)
        denied("UPDATE account_platform.pairing_invitations SET state='pending',confirmed_at=NULL,ended_at=NULL,accepted_by=NULL,accepted_at=NULL;")
        denied(f"DELETE FROM account_platform.accounts WHERE id='{a}';")
        expired = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash,created_at,expires_at) VALUES ('{expired}','{a}',repeat('b',64),now()-interval '3 days',now()-interval '1 day');", self.database)
        denied(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{b}',accepted_at=created_at+interval '1 hour' WHERE id='{expired}';")
        sql(f"UPDATE account_platform.pairing_invitations SET state='expired',ended_at=clock_timestamp() WHERE id='{expired}';", self.database)
        self.assertEqual(sql("SELECT relrowsecurity AND relforcerowsecurity FROM pg_class WHERE oid='account_platform.pairing_invitations'::regclass;", self.database), 't')

    def test_mfa_transitions_revoke_only_own_sessions_atomically(self):
        migrate(database=self.database)
        seed(self.database)
        sql("UPDATE account_platform.accounts SET state='active';", self.database)
        account = '10000000-0000-4000-8000-000000000001'
        other = '10000000-0000-4000-8000-000000000002'
        enrollment = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{enrollment}','{account}');", self.database)
        def add_session(owner, digest):
            sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
VALUES ('{uuid.uuid4()}','{owner}',repeat('{digest}',64),clock_timestamp()+interval '1 hour');""", self.database)
        add_session(account, 'a')
        add_session(account, 'b')
        add_session(other, 'c')
        verify = f"UPDATE account_platform.mfa_enrollments SET state='verified',provider_factor_id='{uuid.uuid4()}',verified_at=clock_timestamp();"
        with self.assertRaises(subprocess.CalledProcessError):
            sql('BEGIN;' + verify + 'SELECT 1/0; COMMIT;', self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '0')
        self.assertEqual(sql('SELECT state FROM account_platform.mfa_enrollments;', self.database), 'pending')
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('a',64));", self.database), account)
        sql(verify, self.database)
        self.assertEqual(sql("SELECT count(*) FROM account_platform.session_revocations WHERE reason='mfa_changed';", self.database), '2')
        for digest in ['a', 'b']:
            self.assertEqual(sql(f"SELECT app_internal.session_actor(repeat('{digest}',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('c',64));", self.database), other)
        add_session(account, 'd')
        sql("UPDATE account_platform.mfa_enrollments SET recovery_issued_at=clock_timestamp();", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('d',64));", self.database), account)
        sql("UPDATE account_platform.mfa_enrollments SET recovery_acknowledged_at=clock_timestamp(),enabled_at=clock_timestamp(),state='enabled';", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('d',64)) IS NULL;", self.database), 't')
        add_session(account, 'e')
        sql("UPDATE account_platform.mfa_enrollments SET state='disabling';", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('e',64)) IS NULL;", self.database), 't')
        add_session(account, 'f')
        sql("UPDATE account_platform.mfa_enrollments SET state='disabled';", self.database)
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('f',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '5')
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('c',64));", self.database), other)

    def test_domain_schema_upgrade_preserves_existing_accounts_and_acl(self):
        migrations = ROOT / 'db/migrations'
        cutover = '0256_platform_rename_domain_schemas.sql'
        with tempfile.TemporaryDirectory() as directory:
            baseline = Path(directory)
            for path in migrations.glob('*.sql'):
                if path.name < cutover:
                    (baseline / path.name).write_bytes(path.read_bytes())
            migrate(baseline, self.database)
            account = str(uuid.uuid4())
            sql(f"INSERT INTO m10.accounts(id) VALUES ('{account}');", self.database)
            history = f"SELECT name, checksum FROM app_migrations.history WHERE name < '{cutover}' ORDER BY name"
            checksums = sql(history, self.database)

            def table_identity(table):
                return sql(f"""
                    SELECT oid, relowner, relacl, relrowsecurity, relforcerowsecurity
                    FROM pg_class WHERE oid = '{table}'::regclass;
                """, self.database)

            before = [table_identity(table) for table in ('m10.accounts', 'm02.album', 'm02.media_album')]
            (baseline / cutover).write_bytes((migrations / cutover).read_bytes())
            migrate(baseline, self.database)
            migrate(baseline, self.database)
            after = [table_identity(table) for table in (
                'account_platform.accounts', 'media_library.albums', 'media_library.album_items'
            )]
            self.assertEqual(after, before)
            self.assertEqual(sql(history, self.database), checksums)
            self.assertEqual(sql("SELECT id FROM account_platform.accounts;", self.database), account)
            self.assertEqual(sql("SELECT count(*) FROM pg_namespace WHERE nspname ~ '^m(0[1-9]|10)$';", self.database), '0')
            self.assertEqual(sql("SELECT count(*) FROM pg_trigger WHERE tgname = 'album_items_position_before_insert';", self.database), '1')
            self.assertEqual(sql("SELECT count(*) FROM pg_trigger WHERE tgname = 'media_album_position_before_insert';", self.database), '0')

    def test_unprivileged_actor_cannot_read_seeded_accounts(self):
        migrate(database=self.database)
        seed(self.database)
        role = 'probe_' + uuid.uuid4().hex
        result = sql(f'''BEGIN;
CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA account_platform TO {role};
GRANT SELECT ON account_platform.accounts, account_platform.profiles TO {role};
SET LOCAL ROLE {role};
SELECT count(*) FROM account_platform.accounts;
SELECT count(*) FROM account_platform.profiles;
ROLLBACK;''', self.database)
        self.assertEqual(result.splitlines(), ['0', '0'])

    def test_profile_requires_name_and_account_deletion_does_not_cascade(self):
        migrate(database=self.database)
        seed(self.database)
        for statement in ["UPDATE account_platform.profiles SET display_name = ' ';", 'DELETE FROM account_platform.accounts;']:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.profiles;', self.database), '2')

    def test_session_authentication_and_revocation_boundaries(self):
        migrate(database=self.database)
        seed(self.database)
        sql('''UPDATE account_platform.accounts SET state = 'active';
INSERT INTO account_platform.sessions(id, account_id, token_hash, created_at, expires_at) VALUES
('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',repeat('a',64),now()-interval '1 minute',now()+interval '1 hour'),
('50000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002',repeat('b',64),now()-interval '1 minute',now()+interval '1 hour'),
('50000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001',repeat('c',64),now()-interval '2 hours',now()-interval '1 hour');''', self.database)
        role = 'probe_' + uuid.uuid4().hex
        with self.assertRaises(subprocess.CalledProcessError):
            sql(f'''BEGIN; CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA app_internal TO {role}; SET LOCAL ROLE {role};
SELECT app_internal.session_actor(repeat('a',64)); COMMIT;''', self.database)
        result = sql(f'''BEGIN; CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA app_internal TO {role};
GRANT EXECUTE ON FUNCTION app_internal.session_actor(text), app_internal.revoke_session(text,uuid) TO {role};
SET LOCAL ROLE {role};
SELECT app_internal.session_actor(repeat('a',64));
SELECT app_internal.session_actor(repeat('c',64)) IS NULL;
SELECT app_internal.session_actor('invalid') IS NULL;
SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000002');
SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000001');
SELECT app_internal.session_actor(repeat('a',64)) IS NULL;
SELECT app_internal.session_actor(repeat('b',64));
SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000001');
RESET ROLE;
SELECT count(*) FROM account_platform.session_revocations;
ROLLBACK;''', self.database)
        self.assertEqual(result.splitlines(), [
            '10000000-0000-4000-8000-000000000001', 't', 't', 'f', 't', 't',
            '10000000-0000-4000-8000-000000000002', 'f', '1'])
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '0')
        for state in ['pending_verification', 'deactivated', 'deletion_requested', 'deletion_processing', 'deleted']:
            self.assertEqual(sql(f"BEGIN; UPDATE account_platform.accounts SET state = '{state}'; SELECT app_internal.session_actor(repeat('a',64)) IS NULL; ROLLBACK;", self.database), 't')
        sql("UPDATE account_platform.accounts SET state = 'active';", self.database)
        revoke = "SELECT app_internal.revoke_session(repeat('a',64),'50000000-0000-4000-8000-000000000001');"
        with ThreadPoolExecutor(max_workers=2) as pool:
            attempts = [pool.submit(sql, revoke, self.database) for _ in range(2)]
            self.assertEqual(sorted(attempt.result() for attempt in attempts), ['f', 't'])
        # Fresh database connections observe committed revocation immediately.
        self.assertEqual(sql("SELECT app_internal.session_actor(repeat('a',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '1')

    def test_issuance_requires_signed_identity_and_preserves_account_state(self):
        migrate(database=self.database)
        key = secrets.token_urlsafe(48)
        sql(f"INSERT INTO app_internal.auth_verifier VALUES (true, 'https://auth.ourspace.test', '{key}');", self.database)
        account = str(uuid.uuid4())
        claims = dict(iss='https://auth.ourspace.test', aud='authenticated', role='authenticated',
                      sub=account, email='synthetic@ourspace.test', is_anonymous=False,
                      iat=int(time.time())-5, exp=int(time.time())+300)

        def token(payload, signing_key=key, algorithm='HS256'):
            def encode(value):
                return base64.urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip('=')
            body = encode({'alg': algorithm, 'typ': 'JWT'}) + '.' + encode(payload)
            signature = base64.urlsafe_b64encode(hmac.new(signing_key.encode(), body.encode(), hashlib.sha256).digest()).decode().rstrip('=')
            return body + '.' + signature

        def issue(jwt, name='Synthetic user'):
            return sql(f"SELECT app_internal.issue_verified_session('{jwt}','{name}','{uuid.uuid4()}','{secrets.token_hex(32)}');", self.database)

        for invalid in [token(claims, secrets.token_urlsafe(48)), token(claims, algorithm='none'),
                        token({**claims, 'exp': 1}), token({**claims, 'iss': 'https://wrong.test'}),
                        token({**claims, 'role': 'service_role'}), token({**claims, 'is_anonymous': True}),
                        token({**claims, 'sub': str(uuid.uuid4())}, secrets.token_urlsafe(48))]:
            with self.assertRaises(subprocess.CalledProcessError):
                issue(invalid)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.accounts;', self.database), '0')
        with self.assertRaises(subprocess.CalledProcessError):
            issue(token(claims), ' ')
        self.assertEqual(sql('SELECT count(*) FROM account_platform.accounts;', self.database), '0')
        issue(token(claims))
        self.assertEqual(sql('SELECT account_id FROM account_platform.sessions;', self.database), account)
        enrollment = str(uuid.uuid4())
        sql(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{enrollment}','{account}');", self.database)
        issue(token(claims))  # Unverified setup does not enable MFA.
        verify = f"UPDATE account_platform.mfa_enrollments SET provider_factor_id='{uuid.uuid4()}',verified_at=clock_timestamp(),state='verified';"
        # Both requests start independently. Either issuance wins and its session
        # is revoked by verification, or verification wins and issuance denies.
        with ThreadPoolExecutor(max_workers=2) as pool:
            changing = pool.submit(sql, verify, self.database)
            logging_in = pool.submit(issue, token(claims))
            changing.result()
            try:
                logging_in.result()
            except subprocess.CalledProcessError:
                pass
        self.assertEqual(sql('SELECT count(*) FROM account_platform.sessions WHERE revoked_at IS NULL;', self.database), '0')
        for assurance in [None, 'aal1', 'aal3', 'AAL2']:
            with self.assertRaises(subprocess.CalledProcessError):
                issue(token({**claims, 'aal': assurance}))
        issue(token({**claims, 'aal': 'aal2'}))
        sql("UPDATE account_platform.mfa_enrollments SET state='cancelling';", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            issue(token(claims))
        sql("UPDATE account_platform.mfa_enrollments SET state='cancelled';", self.database)
        issue(token(claims))
        self.assertEqual(sql('SELECT security_version FROM account_platform.accounts;', self.database), '4')
        sql("UPDATE account_platform.accounts SET state='deactivated';", self.database)
        with self.assertRaises(subprocess.CalledProcessError):
            issue(token(claims))
        self.assertEqual(sql('SELECT state FROM account_platform.accounts;', self.database), 'deactivated')
        for state in ['deactivated', 'deletion_requested', 'deletion_processing', 'deleted']:
            sql(f"UPDATE account_platform.accounts SET state='{state}';", self.database)
            with self.assertRaises(subprocess.CalledProcessError):
                sql(f"SELECT app_internal.begin_credential_change('{token(claims)}','{uuid.uuid4()}','{secrets.token_hex(32)}');", self.database)
            self.assertEqual(sql('SELECT state FROM account_platform.accounts;', self.database), state)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.credential_changes;', self.database), '0')

    def test_account_reactivation_cannot_resurrect_sessions(self):
        migrate(database=self.database)
        seed(self.database)
        sql('''UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.sessions(id, account_id, token_hash, created_at, last_seen, expires_at)
VALUES ('50000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001',
repeat('a',64), now()-interval '1 hour', now()-interval '1 hour', now()+interval '1 hour');''', self.database)
        self.assertEqual(sql("SELECT app_internal.authenticate_session(repeat('a',64));", self.database), '10000000-0000-4000-8000-000000000001')
        self.assertEqual(sql('SELECT last_seen > created_at FROM account_platform.sessions;', self.database), 't')
        sql("UPDATE account_platform.accounts SET state='deactivated'; UPDATE account_platform.accounts SET state='active';", self.database)
        self.assertEqual(sql("SELECT app_internal.authenticate_session(repeat('a',64)) IS NULL;", self.database), 't')
        self.assertEqual(sql("SELECT count(*) FROM account_platform.session_revocations WHERE reason='account_inactive';", self.database), '1')
        sql("UPDATE account_platform.accounts SET state='deletion_requested';", self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.session_revocations;', self.database), '1')

    def test_session_constraints_and_private_storage(self):
        migrate(database=self.database)
        seed(self.database)
        insert = """INSERT INTO account_platform.sessions(id, account_id, token_hash, created_at, expires_at)
VALUES ('50000000-0000-4000-8000-000000000001',
'10000000-0000-4000-8000-000000000001', repeat('a',64),
'2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z');"""
        sql(insert, self.database)
        for statement in [
            "UPDATE account_platform.sessions SET token_hash = 'raw-bearer-token';",
            "UPDATE account_platform.sessions SET expires_at = created_at;",
            "UPDATE account_platform.sessions SET revoked_at = created_at - interval '1 second';",
            insert.replace('50000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000002'),
        ]:
            with self.assertRaises(subprocess.CalledProcessError):
                sql(statement, self.database)
        role = 'probe_' + uuid.uuid4().hex
        result = sql(f'''BEGIN;
CREATE ROLE {role} NOLOGIN;
GRANT USAGE ON SCHEMA account_platform TO {role};
GRANT SELECT ON account_platform.sessions TO {role};
SET LOCAL ROLE {role};
SELECT count(*) FROM account_platform.sessions;
ROLLBACK;''', self.database)
        self.assertEqual(result, '0')
        sql("UPDATE account_platform.sessions SET revoked_at = '2026-01-01T12:00:00Z';", self.database)
        self.assertEqual(sql('SELECT count(*) FROM account_platform.sessions WHERE revoked_at IS NOT NULL;', self.database), '1')
