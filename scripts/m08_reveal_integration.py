"""Synthetic PostgreSQL checks for M08 Secret Surprise reveal authorization."""
from concurrent.futures import ThreadPoolExecutor
from subprocess import CalledProcessError
import time
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from seed_local import seed


class SecretSurpriseRevealTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.database = 'ourspace_m08_' + uuid.uuid4().hex[:16]
        compose('exec', '-T', 'db', 'createdb', '-U', 'ourspace_owner', cls.database)
        try:
            migrate(database=cls.database)
            seed(cls.database)
            cls.owner = '10000000-0000-4000-8000-000000000001'
            cls.recipient = '10000000-0000-4000-8000-000000000002'
            cls.outsider = '10000000-0000-4000-8000-000000000003'
            cls.space = str(uuid.uuid4())
            invitation = str(uuid.uuid4())
            sql(f"""BEGIN;
INSERT INTO account_platform.accounts(id) VALUES ('{cls.outsider}');
UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
  VALUES ('{invitation}','{cls.owner}',repeat('c',64));
UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{cls.recipient}',
  accepted_at=clock_timestamp() WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),
  ended_at=clock_timestamp() WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{cls.space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
  VALUES ('{cls.space}','{cls.owner}',1),('{cls.space}','{cls.recipient}',2);
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{cls.owner}',repeat('a',64),clock_timestamp()+interval '2 hours'),
    ('{uuid.uuid4()}','{cls.recipient}',repeat('b',64),clock_timestamp()+interval '2 hours'),
    ('{uuid.uuid4()}','{cls.outsider}',repeat('c',64),clock_timestamp()+interval '2 hours');
COMMIT;""", cls.database)
        except Exception:
            compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', '--if-exists', cls.database)
            raise

    @classmethod
    def tearDownClass(cls):
        compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', '--if-exists', cls.database)

    def test_workspace_plan_delivery_clock_retry_and_archives(self):
        from m08_delivery_worker import tick
        import json
        q = lambda query: sql(query, self.database)
        item, cancelled, race = uuid.uuid4(), uuid.uuid4(), uuid.uuid4()
        def plan(key, v, state, mode="secret"):
            teaser = "'Ready soon'" if mode == 'teaser' else 'NULL'
            due = "clock_timestamp()+interval '1 hour'" if state == "scheduled" else "NULL"
            return f"""SELECT app_internal.m08_plan_surprise(repeat('a',64),'{uuid.uuid4()}','{key}',
                {v},'{state}','Private title','Gift','Planning only','{self.recipient}',NULL,{due},
                'UTC','{mode}',{teaser});"""
        def action(key, actor, op, version='NULL'):
            return f"""SELECT app_internal.m08_surprise_action(repeat('{actor}',64),
              '{uuid.uuid4()}','{key}',{version},'{op}');"""
        def inbox(key, actor='b'):
            raw = q(f"""SELECT entry FROM app_internal.m08_surprise_inbox(repeat('{actor}',64)) entry
              WHERE entry->>'id'='{key}';""")
            return json.loads(raw) if raw else None

        create = plan(item, 0, 'draft')
        self.assertEqual(q(create), q(create))
        self.assertIsNone(inbox(item))
        q(plan(item, 1, 'preparing', 'teaser'))
        self.assertIsNone(inbox(item))
        q(plan(item, 2, 'scheduled', 'teaser'))
        self.assertEqual(inbox(item), {'id':str(item),'state':'scheduled','mode':'teaser','teaser_text':'Ready soon'})
        with self.assertRaises(CalledProcessError):
            q(plan(item, 2, 'scheduled'))
        q(plan(item, 3, 'scheduled'))
        self.assertIsNone(inbox(item))
        with self.assertRaises(CalledProcessError):
            q(action(item, 'b', 'open'))
        with self.assertRaises(CalledProcessError):
            q(action(item, 'b', 'cancel', 4))
        q(plan(cancelled, 0, 'scheduled'))
        cancel = action(cancelled, 'a', 'cancel', 1)
        self.assertEqual(q(cancel), q(cancel))
        q(plan(race, 0, 'scheduled'))
        self.assertEqual(q(f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{item}';"), '0')
        assert self.database.startswith('ourspace_m08_')
        def clock(seconds):
            q(f"""CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
              LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
              SELECT clock_timestamp()+make_interval(secs=>{seconds}) $$;""")
        self.addCleanup(clock, 0)
        clock(7200)
        with ThreadPoolExecutor(max_workers=3) as pool:
            ending = pool.submit(q, action(race, 'a', 'cancel', 1))
            workers = [pool.submit(tick,self.database) for _ in range(2)]
            for job in workers:
                job.result()
            try:
                ending.result()
                final = 'cancelled'
            except CalledProcessError:
                final = 'revealed'
        self.assertEqual(q(f"SELECT state FROM special_moments.secret_surprises WHERE id='{race}';"), final)
        self.assertEqual(q(f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{race}';"),
            '1' if final == 'revealed' else '0')
        self.assertEqual(q(f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{cancelled}';"), '0')
        self.assertIsNone(inbox(cancelled))
        self.assertFalse(inbox(item)['opened'])
        self.assertNotIn('Planning only', str(inbox(item)))
        self.assertEqual(q(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{item}' AND action='surprise.reveal';"), '1')
        q(f"UPDATE app_internal.outbox SET completed_at=NULL WHERE source_id='{item}';")
        self.assertEqual(tick(self.database), (0,0))
        self.assertEqual(q(f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{item}';"), '1')
        notifications = "SELECT count(*) FROM app_internal.read_notifications(repeat('b',64),100,true)"
        unread = "SELECT app_internal.unread_notification_count(repeat('b',64));"
        self.assertEqual(q(notifications+f" WHERE source_id='{item}' AND link_href='/special-moments/surprises/{item}';"), '1')
        count = int(q(unread))
        opened = action(item, 'b', 'open')
        self.assertEqual(q(opened), q(opened))
        self.assertTrue(inbox(item)['opened'])
        self.assertNotIn('opened',inbox(item,'a'))
        q(action(item, 'b', 'archive'))
        self.assertTrue(inbox(item)['archived'])
        self.assertFalse(inbox(item,'a')['archived'])
        q(action(item, 'a', 'archive'))
        self.assertTrue(inbox(item,'a')['archived'])
        q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{item}';")
        self.assertIsNone(inbox(item))
        self.assertEqual(q(notifications+f" WHERE source_id='{item}';"), '0')
        self.assertEqual(int(q(unread)), count-1)
        q(f"UPDATE app_internal.outbox SET completed_at=NULL WHERE source_id='{item}' AND event_type='surprise.revealed';")
        self.assertEqual(tick(self.database), (0,0))
        with self.assertRaises(CalledProcessError):
            q(opened)

    def test_write_fence(self):
        for revoke in [True, False]:
            command, target = uuid.uuid4(), uuid.uuid4()
            token = 'd' if revoke else 'e'
            sql(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
                VALUES(gen_random_uuid(),'{self.owner}',repeat('{token}',64),now()+interval '1 hour');""", self.database)
            change = (f"UPDATE account_platform.sessions SET revoked_at=now() WHERE token_hash=repeat('{token}',64);"
                      if revoke else f"""UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
                      UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';""")
            gate = f"""BEGIN; {change}
                SELECT pg_advisory_xact_lock(71061);
                DO $$ BEGIN
                  FOR i IN 1..300 LOOP
                    PERFORM pg_stat_clear_snapshot();
                    IF EXISTS (SELECT FROM pg_stat_activity WHERE pg_backend_pid()=ANY(pg_blocking_pids(pid))
                      AND query LIKE '%{command}%') THEN RETURN; END IF;
                    PERFORM pg_sleep(0.05);
                  END LOOP;
                  RAISE EXCEPTION 'writer did not wait for authorization';
                END $$; COMMIT;"""
            with ThreadPoolExecutor(1) as pool:
                blocker = pool.submit(sql, gate, self.database)
                for _ in range(30):
                    if sql("SELECT NOT pg_try_advisory_lock(71061)", self.database) == 't':
                        break
                    time.sleep(.05)
                else:
                    self.fail("lock not acquired")
                with self.assertRaises(CalledProcessError):
                    sql(f"""SELECT app_internal.register_secret_surprise(repeat('{token}',64),'{command}','{target}',
                        '{self.recipient}',NULL,'Title','Body',now()+interval '1 day','UTC','secret',NULL);""", self.database)
                blocker.result()
            self.assertEqual(sql(f"""SELECT count(*) FROM (
                SELECT FROM account_platform.resources WHERE id='{target}'
                UNION ALL SELECT FROM special_moments.secret_surprises WHERE id='{target}'
                UNION ALL SELECT FROM app_internal.command_receipts WHERE command_id='{command}'
                UNION ALL SELECT FROM app_internal.audit_events WHERE command_id='{command}') residue;""", self.database), '0')

    def test_secret_schedule_reveals_once_and_revoke_removes_access(self):
        surprise = str(uuid.uuid4())
        command = str(uuid.uuid4())
        anniversary = sql(f"""SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}',
          'Linked M05 Anniversary','relationship','2028-05-01','Asia/Ho_Chi_Minh',true,'feb_28','elapsed');""", self.database)
        sql(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES ('{uuid.uuid4()}','{anniversary}','{self.owner}','{self.recipient}','{self.space}','viewer');""", self.database)
        reveal_at = '2030-05-01T15:30:00Z'
        sql(f"""SELECT app_internal.register_secret_surprise(repeat('a',64),'{command}','{surprise}',
          '{self.recipient}','{anniversary}','Private title','Protected body','{reveal_at}'::timestamptz,
          'America/New_York','secret',NULL);""", self.database)
        replay = sql(f"""SELECT app_internal.register_secret_surprise(repeat('a',64),'{command}','{surprise}',
          '{self.recipient}','{anniversary}','Private title','Protected body','{reveal_at}'::timestamptz,
          'America/New_York','secret',NULL);""", self.database)
        self.assertEqual(replay, surprise)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.list_secret_surprises(repeat('b',64));", self.database), '0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');", self.database), '0')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_secret_surprise(repeat('c',64),'{surprise}');", self.database), '0')
        sql(f"UPDATE special_moments.secret_surprises SET reveal_at=clock_timestamp()-interval '1 second' WHERE id='{surprise}';", self.database)
        self.assertEqual(sql("SELECT id||':'||title||':'||state FROM app_internal.list_secret_surprises(repeat('b',64));", self.database),
                         f"{surprise}:Private title:revealed")
        self.assertEqual(sql(f"SELECT content||':'||opened::text FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');", self.database),
                         'Protected body:false')
        self.assertEqual(sql(f"SELECT anniversary_date::text FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');", self.database), '2028-05-01')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_secret_surprise(repeat('c',64),'{surprise}');", self.database), '0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{surprise}' AND revoked_at IS NULL;", self.database), '1')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE result_ref='{surprise}' AND action='surprise.reveal';", self.database), '1')
        sql(f"SELECT app_internal.read_secret_surprise(repeat('b',64),'{surprise}');", self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{surprise}' AND revoked_at IS NULL;", self.database), '1')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{anniversary}' AND grantee_id='{self.recipient}' AND revoked_at IS NULL;", self.database)
        self.assertEqual(sql(f"SELECT content||':'||coalesce(anniversary_date::text,'hidden') FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');", self.database),
                         'Protected body:hidden')
        sql(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{surprise}' AND revoked_at IS NULL;", self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');", self.database), '0')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.list_secret_surprises(repeat('b',64));", self.database), '0')

    def test_teaser_allowlist_and_cancel_fence(self):
        teaser = str(uuid.uuid4())
        sql(f"""SELECT app_internal.register_secret_surprise(repeat('a',64),'{uuid.uuid4()}','{teaser}',
          '{self.recipient}',NULL,'Do not reveal title','Secret body',clock_timestamp()+interval '10 minutes',
          'Asia/Ho_Chi_Minh','teaser','A sanitized note');""", self.database)
        self.assertEqual(sql(f"""SELECT coalesce(title,'')||':'||coalesce(content,'')||':'||teaser_text||':'||coalesce(revealed_at::text,'')
          FROM app_internal.read_secret_surprise(repeat('b',64),'{teaser}');""", self.database), '::A sanitized note:')
        self.assertEqual(sql("SELECT count(*) FROM app_internal.list_secret_surprises(repeat('b',64));", self.database), '1')
        self.assertEqual(sql(f"SELECT app_internal.cancel_secret_surprise(repeat('a',64),'{teaser}')::text;", self.database), 'true')
        self.assertEqual(sql(f"SELECT app_internal.cancel_secret_surprise(repeat('a',64),'{teaser}')::text;", self.database), 'true')
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.command_receipts WHERE result_ref='{teaser}' AND action='surprise.cancel';", self.database), '1')
        sql(f"UPDATE special_moments.secret_surprises SET reveal_at=clock_timestamp()-interval '1 second' WHERE id='{teaser}';", self.database)
        self.assertEqual(sql(f"SELECT count(*) FROM app_internal.read_secret_surprise(repeat('b',64),'{teaser}');", self.database), '0')
        self.assertEqual(sql(f"SELECT state FROM special_moments.secret_surprises WHERE id='{teaser}';", self.database), 'cancelled')


if __name__ == '__main__':
    unittest.main(verbosity=2)
