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
