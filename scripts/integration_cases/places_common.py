import json
import subprocess
import unittest
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from threading import Barrier
from local_db import sql
from migrate_db import migrate
from seed_local import seed

def key():
    return str(uuid.uuid4())

class PlacesCase(unittest.TestCase):
    def setUp(self):
        self.db = 'ourspace_test_' + uuid.uuid4().hex
        role = 'places_' + uuid.uuid4().hex
        self.role = role
        sql(f'CREATE DATABASE {self.db}')
        self.addCleanup(lambda: sql(f'DROP DATABASE {self.db}'))
        migrate(database=self.db)
        seed(self.db)
        self.a, self.b = [f'10000000-0000-4000-8000-00000000000{i}' for i in [1, 2]]
        self.space, invitation = key(), key()
        self.query(f"""BEGIN;
          UPDATE account_platform.accounts SET state='active';
          INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{key()}','{self.a}',repeat('a',64),now()+interval '1 hour'),
                   ('{key()}','{self.b}',repeat('b',64),now()+interval '1 hour');
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
            VALUES ('{invitation}','{self.a}',repeat('c',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',
            accepted_by='{self.b}',accepted_at=now() WHERE id='{invitation}';
          UPDATE account_platform.pairing_invitations SET state='consumed',
            confirmed_at=now(),ended_at=now() WHERE id='{invitation}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{self.space}','{invitation}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
            VALUES ('{self.space}','{self.a}',1),('{self.space}','{self.b}',2);
          CREATE ROLE {role} NOLOGIN;
          GRANT USAGE ON SCHEMA app_internal TO {role};
          GRANT EXECUTE ON FUNCTION app_internal.read_food_places(text,jsonb),
            app_internal.write_food_places(text,uuid,jsonb) TO {role};
          COMMIT;""")
        self.addCleanup(self.remove_role)

    def remove_role(self):
        self.query(f'DROP OWNED BY {self.role}')
        sql(f'DROP ROLE {self.role}')

    def query(self, statement):
        return sql(statement, self.db)

    def write(self, op, who='a', cmd=None, **fields):
        if op == 'grant':
            fields.setdefault('recipient', self.b if who == 'a' else self.a)
            fields.setdefault('space', self.space)
        data = json.dumps(dict(op=op, **fields)).replace("'", "''")
        return self.query(f"SET ROLE {self.role}; SELECT app_internal.write_food_places(repeat('{who}',64),'{cmd or key()}','{data}')")

    def read(self, who='a', **fields):
        data = json.dumps(fields).replace("'", "''")
        return json.loads(self.query(f"SET ROLE {self.role}; SELECT app_internal.read_food_places(repeat('{who}',64),'{data}')"))

    def deny(self, fn, *args, **kwargs):
        with self.assertRaises(subprocess.CalledProcessError) as caught:
            fn(*args, **kwargs)
        self.assertRegex(caught.exception.stderr, 'forbidden|invalid|conflict|denied|different command|possible duplicate|stale version|inactive|unavailable|confirmation required')

    def place(self, **changes):
        return self.write('place', **dict(dict(name='Café', categories=['cafe'], tags=['Gần'], details={}), **changes))

    def schedule(self, start, zone='Asia/Ho_Chi_Minh', end=None):
        fixed = {'Asia/Ho_Chi_Minh': 420, 'America/New_York': -300}

        def parts(value):
            naive = datetime.strptime(value, '%Y-%m-%dT%H:%M')
            offset = fixed[zone]
            aware = naive.replace(tzinfo=timezone(timedelta(minutes=offset)))
            return (naive.strftime('%Y-%m-%d'),
                    naive.strftime('%Y-%m-%dT%H:%M:%S'),
                    aware.astimezone(timezone.utc).strftime('%Y-%m-%dT%H:%M:%S+00:00'),
                    offset)
        start_date, start_local, start_at, start_offset = parts(start)
        if end is None:
            end_local = end_at = end_offset = None
        else:
            _, end_local, end_at, end_offset = parts(end)
        return [False, start_date, None, zone, start_local, start_at, start_offset,
                end_local, end_at, end_offset]

    def time_schedule(self, start_date='2026-12-31', zone='Asia/Ho_Chi_Minh'):
        return [True, start_date, None, None, None, None, None, None, None, None]

    def plan(self, who='a', place=None, **changes):
        if place is None:
            place = self.place()
        return self.write('plan', who, **dict(dict(
            place=place, name='Date night'), **changes))

    def plan_detail(self, who='a', target=None):
        return self.read(who, view='plans', plan=target)
