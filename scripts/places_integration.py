"""M03 contracts on disposable migrated PostgreSQL with a restricted caller."""
import json
import subprocess
import unittest
import uuid
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

from local_db import sql
from migrate_db import migrate
from seed_local import seed


def key():
    return str(uuid.uuid4())


class PlacesIntegrationTests(unittest.TestCase):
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
        self.assertRegex(caught.exception.stderr, 'forbidden|invalid|conflict|denied|different command|possible duplicate|stale version|inactive')

    def place(self, **changes):
        return self.write('place', **dict(dict(name='Café', categories=['cafe'], tags=['Gần'], details={}), **changes))

    def test_m03_private_directory(self):
        self.deny(self.query, f'SET ROLE {self.role}; SELECT * FROM food_places.places')
        self.deny(self.place, name='  ')
        self.deny(self.place, categories=[])
        self.deny(self.place, categories=['bogus'])
        self.deny(self.place, details={'map': 'javascript:bad'})
        cmd = key()
        with ThreadPoolExecutor(2) as pool:
            first, retry = pool.map(lambda _: self.place(cmd=cmd), range(2))
        self.assertEqual(first, retry)
        self.deny(self.place, cmd=cmd, name='changed')
        self.deny(self.place)
        second = self.place(distinctBranch=True, details={'branch': 'North'})
        self.assertNotEqual(first, second)
        self.assertEqual(self.read('b', text='Café')['count'], 0)
        self.deny(self.read, 'b', id=first)
        self.place(who='b')
        self.assertEqual(self.read(text='North', tag='Gần', category='cafe')['count'], 1)
        self.assertEqual(self.query("SELECT count(*) FROM app_internal.audit_events WHERE module='M03'"), '3')

    def test_m03_concurrent_duplicate_signals(self):
        for field, value in [('map', 'https://example.org/map'),
                             ('address', '12 Đường thử'), ('coordinates', '1,2')]:
            gate = Barrier(2)

            def create(index):
                payload = json.dumps(dict(op='place', name=f'{field} {index}',
                                          categories=['other'], tags=[], details={field: '1.00, 2.0' if field == 'coordinates' and index == 2 else value}))
                gate.wait(timeout=10)
                try:
                    # Keep the successful transaction open while the other
                    # connection reaches the duplicate check.
                    return self.query(f"""BEGIN; SET ROLE {self.role};
                        SELECT app_internal.write_food_places(repeat('a',64),'{key()}','{payload}');
                        SELECT pg_sleep(1);
                        COMMIT;""")
                except subprocess.CalledProcessError as error:
                    self.assertIn('possible duplicate', error.stderr)
                    return None
            with ThreadPoolExecutor(2) as pool:
                results = list(pool.map(create, [1, 2]))
            self.assertEqual(results.count(None), 1)
            self.place(name=field, details={field: value}, distinctBranch=True)
            self.place(name=field, details={field: value}, who='b')
        self.assertEqual(self.read()['count'], 6)
        self.assertEqual(self.read('b')['count'], 3)

    def test_m03_live_grants_and_conflict(self):
        p = self.place()
        self.deny(self.write, 'grant', id=p, version=1, role='viewer', space=key(), confirmed=True)
        self.deny(self.write, 'grant', id=p, version=1, role='viewer', recipient=key(), confirmed=True)
        self.write('grant', id=p, version=1, role='viewer', confirmed=True)
        self.assertEqual(self.read('b', id=p)['role'], 'viewer')
        self.deny(self.place, who='b', id=p, version=2)
        self.write('revoke', id=p, grant=self.read(id=p)['grant']['id'], version=2, confirmed=True)
        self.write('grant', id=p, version=3, role='editor', confirmed=True)
        cmd = key()
        self.place(who='b', cmd=cmd, id=p, version=4, name='New')
        self.deny(self.place, id=p, version=4, name='Lost')
        self.deny(self.write, 'archive', 'b', id=p, version=5, confirmed=True)
        self.write('revoke', id=p, grant=self.read(id=p)['grant']['id'], version=5, confirmed=True)
        self.deny(self.place, who='b', cmd=cmd, id=p, version=4, name='New')
        self.deny(self.place, who='b', id=p, version=6)
        self.write('archive', id=p, version=6, confirmed=True)
        self.assertEqual(self.read()['count'], 0)
        self.assertEqual(self.read(archived=True)['places'][0]['name'], 'New')
        self.write('unarchive', id=p, version=7, confirmed=True)
        self.assertEqual(self.read()['places'][0]['id'], p)
        self.write('grant', id=p, version=8, role='editor', confirmed=True)
        grant = self.read(id=p)['grant']['id']
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{self.space}','{self.a}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        self.assertEqual(self.read('b', id=p)['role'], 'viewer')
        for who in ('a', 'b'):
            self.assertTrue(self.read(who, id=p)['frozen'])
            self.deny(self.place, who=who, id=p, version=9)
        self.write('revoke', id=p, grant=grant, version=9, confirmed=True)
        self.place(id=p, version=10, name='Private again')
        self.deny(self.read, 'b', id=p)
