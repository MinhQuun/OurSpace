"""M03 contracts on disposable migrated PostgreSQL with a restricted caller."""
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

    def test_m03_plan_idea_visibility_and_consent(self):
        place = self.place(name='Plan Place')
        idea = self.plan(place=place, notes='Bring flowers', budget=250000,
                         proposePartner=True)
        detail = self.plan_detail(target=idea)
        self.assertEqual(detail['status'], 'idea')
        self.assertEqual(detail['role'], 'owner')
        self.assertEqual(detail['notes'], 'Bring flowers')
        self.assertEqual(detail['budget'], 250000)
        self.assertEqual(detail['place']['id'], place)
        self.assertEqual(detail['place']['name'], 'Plan Place')
        self.assertIsNone(detail['calendar'])
        self.assertEqual([(p['role'], p['state']) for p in detail['participants']],
                         [('creator', 'confirmed'), ('partner', 'proposed')])
        self.assertEqual(self.query(
            f"SELECT count(*) FROM food_places.places WHERE id='{place}'"), '1')
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '0')
        self.assertEqual(self.read('a', view='plans')['plans'][0]['id'], idea)
        self.assertEqual(self.read('b', view='plans')['plans'], [])
        self.deny(self.plan_detail, 'b', idea)
        self.deny(self.write, 'plan', 'a', place=place, name='Weekend', visibility='shared')
        shared = self.plan(place=place, name='Shared plan', visibility='shared',
                           role='editor', confirmed=True)
        b_view = self.plan_detail('b', shared)
        self.assertEqual(b_view['role'], 'editor')
        self.assertEqual(b_view['place'], {'unavailable': True})
        self.deny(self.plan, 'b', id=shared, version=b_view['version'],
                  place=place, name='No place access')
        self.write('grant', id=place, version=1, role='viewer', confirmed=True)
        self.assertEqual(self.plan_detail('b', shared)['place']['id'], place)
        self.write('plan', 'b', id=shared, version=b_view['version'], place=place,
                   name='Edited by partner', visibility='shared')
        edited = self.plan_detail('a', shared)
        self.assertEqual(edited['name'], 'Edited by partner')
        self.deny(self.plan, 'a', id=shared, version=b_view['version'], place=place, name='Stale')
        self.deny(self.plan, 'a', place=place, name='Negative budget', budget=-1)
        self.write('plan.revoke', id=shared, grant=edited['grant']['id'],
                   version=edited['version'], confirmed=True)
        self.deny(self.plan_detail, 'b', shared)
        self.deny(self.plan, 'b', id=shared, version=edited['version'] + 1,
                  place=place, name='Revoked')
        viewer_plan = self.plan(place=place, name='Viewer plan', visibility='shared',
                                role='viewer', confirmed=True)
        viewer_view = self.plan_detail('b', viewer_plan)
        self.assertEqual(viewer_view['role'], 'viewer')
        self.deny(self.plan, 'b', id=viewer_plan, version=viewer_view['version'],
                  place=place, name='Denied')
        self.write('list.create', name='Plan list', wishlist=True)
        self.deny(self.plan, 'a', place=place, name='Bad collection', collection=key())

    def test_m03_plan_schedule_reschedule_and_direct_m05(self):
        place = self.place(name='Reservation')
        plan = self.plan(place=place, notes='Window seat')
        first = self.schedule('2026-12-31T19:00')
        self.assertEqual(self.write('plan.schedule', id=plan, version=1, schedule=first), plan)
        detail = self.plan_detail(target=plan)
        self.assertEqual((detail['status'], detail['version']), ('scheduled', 2))
        calendar = detail['calendar']
        self.assertEqual(calendar['title'], 'Date night')
        self.assertEqual(calendar['status'], 'confirmed')
        self.assertEqual(calendar['startLocal'], '2026-12-31T19:00:00')
        self.assertEqual(calendar['timeZone'], 'Asia/Ho_Chi_Minh')
        self.assertEqual(calendar['linkState'], 'linked')
        self.assertEqual(calendar['review']['state'], 'linked')
        self.assertEqual(calendar['review']['sourceVersion'], 2)
        event = calendar['id']
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{plan}' AND state='linked'"), '1')

        second = self.schedule('2027-01-02T18:30')
        self.write('plan.schedule', id=plan, version=2, schedule=second)
        moved = self.plan_detail(target=plan)['calendar']
        self.assertEqual(moved['id'], event)
        self.assertEqual(moved['startLocal'], '2027-01-02T18:30:00')
        self.assertEqual(moved['version'], 2)
        self.assertEqual(moved['review']['lastConfirmedEventVersion'], 2)
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{plan}'"), '1')

        self.query(f"GRANT EXECUTE ON FUNCTION app_internal.edit_calendar_event("
                   f"text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,"
                   f"timestamp without time zone,timestamptz,smallint,"
                   f"timestamp without time zone,timestamptz,smallint,jsonb) TO {self.role}")

        def m05_edit(start_local, start_at, start_date, version, command):
            return self.query(f"""SET ROLE {self.role}; SELECT app_internal.edit_calendar_event(
              repeat('a',64)::text,'{command}'::uuid,'{event}'::uuid,{version}::bigint,
              'Date night'::text,'couple_date'::text,'Window seat'::text,false::boolean,
              '{start_date}'::date,NULL::date,'Asia/Ho_Chi_Minh'::text,
              '{start_local}'::timestamp,'{start_at}'::timestamptz,420::smallint,
              NULL::timestamp,NULL::timestamptz,NULL::smallint,'{{}}'::jsonb)""")

        edited_version = m05_edit('2027-01-05T20:00', '2027-01-05T13:00:00+00:00',
                                  '2027-01-05', 2, key())
        self.assertEqual(edited_version, '3')
        direct = self.plan_detail(target=plan)['calendar']
        self.assertEqual(direct['startLocal'], '2027-01-05T20:00:00')
        self.assertEqual((direct['linkState'], direct['review']['state']),
                         ('pending_sync', 'pending_sync'))

        third = self.schedule('2027-01-06T19:30')
        self.write('plan.schedule', id=plan, version=2, schedule=third)
        conflict = self.plan_detail(target=plan)['calendar']
        self.assertEqual(conflict['linkState'], 'conflict')
        self.assertEqual(conflict['review']['state'], 'conflict')
        self.assertEqual(conflict['review']['proposal'], third)
        self.assertTrue(conflict['review']['canResolve'])
        self.assertEqual(conflict['startLocal'], '2027-01-05T20:00:00')
        self.write('plan.event', id=plan, version=2, event=event,
                   link=conflict['link'], action='apply',
                   eventVersion=conflict['version'], linkVersion=conflict['linkVersion'],
                   sourceVersion=conflict['review']['sourceVersion'])
        applied = self.plan_detail(target=plan)['calendar']
        self.assertEqual((applied['linkState'], applied['review']['state']), ('linked', 'linked'))
        self.assertEqual(applied['startLocal'], '2027-01-06T19:30:00')

        confirm_version = m05_edit('2027-01-07T20:00', '2027-01-07T13:00:00+00:00',
                                   '2027-01-07', int(applied['version']), key())
        pending = self.plan_detail(target=plan)['calendar']
        self.assertEqual(pending['linkState'], 'pending_sync')
        self.write('plan.event', id=plan, version=2, event=event,
                   link=pending['link'], action='confirm',
                   eventVersion=pending['version'], linkVersion=pending['linkVersion'],
                   sourceVersion=pending['review']['sourceVersion'])
        confirmed = self.plan_detail(target=plan)['calendar']
        self.assertEqual((confirmed['linkState'], confirmed['startLocal']),
                         ('linked', '2027-01-07T20:00:00'))
        self.assertEqual(int(confirmed['version']), int(confirm_version))

        m05_edit('2027-01-08T20:00', '2027-01-08T13:00:00+00:00',
                 '2027-01-08', int(confirmed['version']), key())
        pending = self.plan_detail(target=plan)['calendar']
        self.write('plan.event', id=plan, version=2, event=event,
                   link=pending['link'], action='keep',
                   eventVersion=pending['version'], linkVersion=pending['linkVersion'],
                   sourceVersion=pending['review']['sourceVersion'])
        kept = self.plan_detail(target=plan)['calendar']
        self.assertEqual((kept['linkState'], kept['startLocal']),
                         ('linked', '2027-01-08T20:00:00'))
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')

    def test_m03_plan_m05_failure_and_retry(self):
        place = self.place(name='Retry place')
        plan = self.plan(place=place)
        schedule = self.schedule('2027-02-01T19:00')
        self.query("ALTER FUNCTION app_internal.add_calendar_source_event("
                   "text,uuid,uuid,bigint,text,text,text,text,jsonb,text) "
                   "RENAME TO add_calendar_source_event_offline")
        try:
            command = key()
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                self.write('plan.schedule', id=plan, version=1, schedule=schedule, cmd=command)
            self.assertRegex(caught.exception.stderr, 'does not exist')
        finally:
            self.query("ALTER FUNCTION app_internal.add_calendar_source_event_offline("
                       "text,uuid,uuid,bigint,text,text,text,text,jsonb,text) "
                       "RENAME TO add_calendar_source_event")
        after_failure = self.plan_detail(target=plan)
        self.assertEqual((after_failure['status'], after_failure['calendar']), ('idea', None))
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{plan}'"), '0')
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '0')
        self.assertEqual(self.write('plan.schedule', id=plan, version=1,
                                    schedule=schedule, cmd=command), plan)
        self.assertEqual(self.write('plan.schedule', id=plan, version=1,
                                    schedule=schedule, cmd=command), plan)
        self.deny(self.write, 'plan.schedule', id=plan, version=1, schedule=schedule)
        self.assertEqual(self.plan_detail(target=plan)['status'], 'scheduled')
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{plan}'"), '1')
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')

        competing = self.plan(place=place, name='Competing')
        barrier = Barrier(2)

        def competing_schedule(_):
            command_id = key()
            barrier.wait(timeout=10)
            try:
                return self.write('plan.schedule', id=competing, version=1,
                                  schedule=schedule, cmd=command_id)
            except subprocess.CalledProcessError as error:
                self.assertRegex(error.stderr, 'stale version|conflict')
                return None
        with ThreadPoolExecutor(2) as pool:
            outcomes = list(pool.map(competing_schedule, range(2)))
        self.assertEqual(outcomes.count(None), 1)
        self.assertEqual(outcomes.count(competing), 1)
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{competing}' AND state='linked'"), '1')

        retried = self.plan(place=place, name='Retried')
        shared_command = key()
        barrier = Barrier(2)

        def same_command(_):
            barrier.wait(timeout=10)
            return self.write('plan.schedule', id=retried, version=1,
                              schedule=schedule, cmd=shared_command)
        with ThreadPoolExecutor(2) as pool:
            self.assertEqual(list(pool.map(same_command, range(2))), [retried, retried])
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{retried}' AND state='linked'"), '1')

    def test_m03_plan_postpone_complete_and_past_time(self):
        place = self.place(name='Lifecycle place')
        wishlist = self.write('list.create', name='Lifecycle wishlist', wishlist=True)
        self.write('list.add', id=wishlist, version=1, places=[place])
        plan = self.plan(place=place, name='Lifecycle plan', notes='Bring flowers',
                         budget=300000, collection=wishlist, proposePartner=True)
        self.write('plan.postpone', id=plan, version=1)
        postponed = self.plan_detail(target=plan)
        self.assertEqual(postponed['status'], 'postponed')
        self.assertEqual(postponed['version'], 2)
        self.assertEqual(postponed['place']['id'], place)
        self.assertEqual(postponed['notes'], 'Bring flowers')
        self.assertEqual(postponed['budget'], 300000)
        self.assertEqual(postponed['collection']['id'], wishlist)
        self.assertEqual([(p['role'], p['state']) for p in postponed['participants']],
                         [('creator', 'confirmed'), ('partner', 'proposed')])
        self.assertEqual(postponed['lastTransition']['action'], 'postpone')
        self.assertIsNone(postponed['calendar'])

        first = self.schedule('2027-04-01T19:00')
        self.write('plan.schedule', id=plan, version=2, schedule=first)
        scheduled = self.plan_detail(target=plan)
        event = scheduled['calendar']['id']
        self.assertEqual((scheduled['status'], scheduled['calendar']['linkState']),
                         ('scheduled', 'linked'))

        self.write('plan.postpone', id=plan, version=scheduled['version'])
        kept = self.plan_detail(target=plan)
        self.assertEqual(kept['status'], 'postponed')
        self.assertEqual(kept['lastTransition']['eventOutcome'], 'kept')
        self.assertEqual(kept['calendar']['id'], event)
        self.assertEqual(kept['calendar']['status'], 'confirmed')

        second = self.schedule('2027-04-03T18:30')
        self.write('plan.schedule', id=plan, version=kept['version'], schedule=second)
        moved = self.plan_detail(target=plan)
        self.assertEqual((moved['status'], moved['calendar']['id']),
                         ('scheduled', event))
        self.assertEqual(moved['calendar']['startLocal'], '2027-04-03T18:30:00')
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')

        # A past planned time never becomes Completed automatically.
        self.write('plan.schedule', id=plan, version=moved['version'],
                   schedule=self.schedule('2020-01-01T19:00'))
        past = self.plan_detail(target=plan)
        self.assertEqual(past['status'], 'scheduled')
        self.assertEqual(past['calendar']['status'], 'confirmed')
        self.deny(self.write, 'plan.postpone', id=plan, version=past['version'] - 1)
        self.deny(self.write, 'plan.complete', id=plan, version=past['version'])
        self.write('plan.complete', id=plan, version=past['version'], confirmed=True)
        completed = self.plan_detail(target=plan)
        self.assertEqual(completed['status'], 'completed')
        self.assertEqual(completed['lastTransition']['action'], 'complete')
        self.assertFalse(completed['lastTransition']['visitCreated'])
        self.assertFalse(completed['lastTransition']['reviewCreated'])
        self.assertEqual(completed['calendar']['id'], event)
        self.assertEqual(completed['calendar']['status'], 'confirmed')
        self.deny(self.write, 'plan.schedule', id=plan, version=completed['version'],
                  schedule=first)
        self.deny(self.write, 'plan.postpone', id=plan, version=completed['version'])
        self.deny(self.write, 'plan.complete', id=plan, version=completed['version'],
                  confirmed=True)
        self.deny(self.write, 'plan.cancel', id=plan, version=completed['version'],
                  confirmed=True, choice='cancel_source_keep_event')
        self.assertEqual(self.plan_detail(target=plan)['place']['id'], place)
        self.assertEqual(len(self.read(view='collections', collection=wishlist)['entries']), 1)
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')

    def test_m03_plan_cancel_dec05_choices(self):
        place = self.place(name='Cancel place')
        wishlist = self.write('list.create', name='Cancel wishlist', wishlist=True)
        self.write('list.add', id=wishlist, version=1, places=[place])

        keep = self.plan(place=place, name='Keep event')
        self.write('plan.schedule', id=keep, version=1,
                   schedule=self.schedule('2027-05-01T19:00'))
        keep_row = self.plan_detail(target=keep)
        elevated = self.plan_detail(target=keep)
        self.deny(self.write, 'plan.cancel', id=keep, version=keep_row['version'],
                  choice='cancel_source_keep_event')
        self.deny(self.write, 'plan.cancel', id=keep, version=elevated['version'],
                  confirmed=True)
        self.deny(self.write, 'plan.cancel', id=keep, version=elevated['version'],
                  confirmed=True, choice='unknown')
        self.deny(self.write, 'plan.cancel', id=keep, version=1,
                  confirmed=True, choice='cancel_source_keep_event')
        keep_event = elevated['calendar']['id']
        command = key()
        self.write('plan.cancel', id=keep, version=elevated['version'], confirmed=True,
                   choice='cancel_source_keep_event', cmd=command)
        cancelled = self.plan_detail(target=keep)
        self.assertEqual(cancelled['status'], 'cancelled')
        self.assertEqual(cancelled['lastTransition']['choice'], 'cancel_source_keep_event')
        self.assertEqual(cancelled['lastTransition']['eventOutcome'], 'kept')
        self.assertEqual(cancelled['lastTransition']['linkOutcome'], 'unlinked')
        self.assertIsNone(cancelled['calendar'])
        self.assertEqual(self.query(
            f"SELECT status FROM couple_calendar.events WHERE id='{keep_event}'"), 'confirmed')
        self.assertEqual(self.query(
            f"SELECT state FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{keep}' ORDER BY created_at DESC LIMIT 1"), 'unlinked')
        self.assertEqual(self.write('plan.cancel', id=keep, version=elevated['version'],
                                    confirmed=True, choice='cancel_source_keep_event',
                                    cmd=command), keep)
        replay = self.plan_detail(target=keep)
        self.assertEqual(replay['version'], cancelled['version'])
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')

        both = self.plan(place=place, name='Cancel both')
        self.write('plan.schedule', id=both, version=1,
                   schedule=self.schedule('2027-05-02T19:00'))
        both_detail = self.plan_detail(target=both)
        both_event = both_detail['calendar']['id']
        self.write('plan.cancel', id=both, version=both_detail['version'], confirmed=True,
                   choice='cancel_source_cancel_event')
        both_cancelled = self.plan_detail(target=both)
        self.assertEqual(both_cancelled['status'], 'cancelled')
        self.assertEqual(both_cancelled['lastTransition']['eventOutcome'], 'cancelled')
        self.assertEqual(both_cancelled['lastTransition']['linkOutcome'], 'unlinked')
        self.assertEqual(self.query(
            f"SELECT status FROM couple_calendar.events WHERE id='{both_event}'"), 'cancelled')
        self.assertEqual(self.query(
            f"SELECT state FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{both}' ORDER BY created_at DESC LIMIT 1"), 'unlinked')

        event_only = self.plan(place=place, name='Event only')
        self.write('plan.schedule', id=event_only, version=1,
                   schedule=self.schedule('2027-05-03T19:00'))
        event_only_detail = self.plan_detail(target=event_only)
        event_only_event = event_only_detail['calendar']['id']
        self.write('plan.cancel', id=event_only, version=event_only_detail['version'],
                   confirmed=True, choice='keep_source_cancel_event')
        kept_source = self.plan_detail(target=event_only)
        self.assertEqual(kept_source['status'], 'scheduled')
        self.assertEqual(kept_source['lastTransition']['action'], 'cancel-event')
        self.assertEqual(kept_source['lastTransition']['eventOutcome'], 'cancelled')
        self.assertIsNone(kept_source['calendar'])
        self.assertEqual(self.query(
            f"SELECT status FROM couple_calendar.events WHERE id='{event_only_event}'"),
            'cancelled')
        replacement = self.write('plan.schedule', id=event_only,
                                 version=kept_source['version'],
                                 schedule=self.schedule('2027-05-04T19:00'))
        rescheduled = self.plan_detail(target=replacement)
        self.assertEqual(rescheduled['status'], 'scheduled')
        self.assertNotEqual(rescheduled['calendar']['id'], event_only_event)
        self.assertEqual(rescheduled['calendar']['startLocal'], '2027-05-04T19:00:00')

        idea = self.plan(place=place, name='No event')
        idea_detail = self.plan_detail(target=idea)
        self.deny(self.write, 'plan.cancel', id=idea, version=idea_detail['version'],
                  confirmed=True, choice='keep_source_cancel_event')
        self.write('plan.cancel', id=idea, version=idea_detail['version'],
                   confirmed=True, choice='cancel_source_keep_event')
        idea_cancelled = self.plan_detail(target=idea)
        self.assertEqual(idea_cancelled['status'], 'cancelled')
        self.assertEqual(idea_cancelled['lastTransition']['eventOutcome'], 'none')
        self.assertEqual(len(self.read(view='collections', collection=wishlist)['entries']), 1)
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '4')

    def test_m03_plan_unavailable_lifecycle_acl_and_freeze(self):
        place = self.place(name='Shared lifecycle place')
        shared = self.plan(place=place, name='Shared lifecycle', visibility='shared',
                           role='editor', confirmed=True)
        b_view = self.plan_detail('b', shared)
        self.write('plan.schedule', 'b', id=shared, version=b_view['version'],
                   schedule=self.schedule('2027-06-01T19:00'))
        a_view = self.plan_detail('a', shared)
        self.assertEqual(a_view['calendar'], {'unavailable': True})
        self.deny(self.write, 'plan.schedule', 'a', id=shared,
                  version=a_view['version'], schedule=self.schedule('2027-06-02T19:00'))
        self.assertEqual(self.query(
            f"SELECT count(*) FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{shared}' AND state='linked'"), '1')
        self.write('plan.cancel', 'a', id=shared, version=a_view['version'],
                   confirmed=True, choice='cancel_source_cancel_event')
        cancelled = self.plan_detail('a', shared)
        self.assertEqual(cancelled['status'], 'cancelled')
        self.assertEqual(cancelled['lastTransition']['eventOutcome'], 'unavailable')
        self.assertEqual(cancelled['lastTransition']['linkOutcome'], 'unavailable')
        self.assertIsNone(cancelled['calendar'])
        event_row = self.query(
            f"SELECT e.status,l.state FROM couple_calendar.event_source_links l "
            f"JOIN couple_calendar.events e ON e.id=l.event_id "
            f"WHERE l.source_resource_id='{shared}' ORDER BY l.created_at DESC LIMIT 1")
        self.assertEqual(event_row, 'confirmed|unavailable')

        viewer_shared = self.plan(place=place, name='Viewer event', visibility='shared',
                                  role='editor', confirmed=True)
        self.write('plan.schedule', 'b', id=viewer_shared,
                   version=self.plan_detail('b', viewer_shared)['version'],
                   schedule=self.schedule('2027-06-03T19:00'))
        shared_event = self.plan_detail('b', viewer_shared)['calendar']['id']
        self.query(f"""INSERT INTO account_platform.resource_grants
          (id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES ('{key()}','{shared_event}','{self.b}','{self.a}','{self.space}','viewer')""")
        visible = self.plan_detail('a', viewer_shared)
        self.assertEqual(visible['calendar']['id'], shared_event)
        self.assertFalse(visible['calendar']['canCancel'])
        self.deny(self.write, 'plan.cancel', 'a', id=viewer_shared,
                  version=visible['version'], confirmed=True,
                  choice='keep_source_cancel_event')
        self.write('plan.cancel', 'a', id=viewer_shared, version=visible['version'],
                   confirmed=True, choice='cancel_source_cancel_event')
        denied = self.plan_detail('a', viewer_shared)
        self.assertEqual(denied['status'], 'cancelled')
        self.assertEqual(denied['lastTransition']['eventOutcome'], 'denied')
        self.assertEqual(denied['lastTransition']['linkOutcome'], 'unlinked')
        self.assertEqual(self.query(
            f"SELECT status FROM couple_calendar.events WHERE id='{shared_event}'"),
            'confirmed')

        viewer_plan = self.plan(place=place, name='Viewer plan', visibility='shared',
                                role='viewer', confirmed=True)
        viewer_plan_detail = self.plan_detail('b', viewer_plan)
        self.deny(self.write, 'plan.postpone', 'b', id=viewer_plan,
                  version=viewer_plan_detail['version'])
        self.deny(self.write, 'plan.cancel', 'b', id=viewer_plan,
                  version=viewer_plan_detail['version'], confirmed=True,
                  choice='cancel_source_keep_event')

        frozen_plan = self.plan(place=place, name='Frozen lifecycle',
                                visibility='shared', role='editor', confirmed=True)
        frozen_start = self.plan_detail(target=frozen_plan)
        self.write('plan.schedule', id=frozen_plan, version=frozen_start['version'],
                   schedule=self.schedule('2027-06-05T19:00'))
        frozen_detail = self.plan_detail(target=frozen_plan)
        frozen_event = frozen_detail['calendar']['id']
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by)
            VALUES ('{self.space}','{self.a}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        for op, fields in [
            ('plan.postpone', dict()),
            ('plan.complete', dict(confirmed=True)),
            ('plan.cancel', dict(confirmed=True, choice='cancel_source_keep_event')),
        ]:
            self.deny(self.write, op, id=frozen_plan, version=frozen_detail['version'], **fields)
        self.assertEqual(self.query(
            f"SELECT status FROM food_places.date_plans WHERE id='{frozen_plan}'"), 'scheduled')
        self.assertEqual(self.query(
            f"SELECT status FROM couple_calendar.events WHERE id='{frozen_event}'"), 'confirmed')
        self.assertEqual(self.query(
            f"SELECT state FROM couple_calendar.event_source_links "
            f"WHERE source_resource_id='{frozen_plan}' AND state='linked'"), 'linked')

    def test_m03_plan_permissions_and_freeze(self):
        place = self.place(name='Frozen place')
        private = self.plan(place=place)
        self.deny(self.plan_detail, 'b', private)
        self.deny(self.write, 'plan', 'b', id=private, version=1, place=place, name='No')
        self.deny(self.write, 'plan.schedule', 'b', id=private, version=1,
                  schedule=self.schedule('2027-03-01T19:00'))
        self.write('grant', id=place, version=1, role='viewer', confirmed=True)
        viewer = self.plan(place=place, name='Viewer', visibility='shared',
                           role='viewer', confirmed=True)
        viewer_version = self.plan_detail('a', viewer)['version']
        self.deny(self.write, 'plan.schedule', 'b', id=viewer, version=viewer_version,
                  schedule=self.schedule('2027-03-01T19:00'))
        editor = self.plan(place=place, name='Editor', visibility='shared',
                           role='editor', confirmed=True)
        editor_version = self.plan_detail('a', editor)['version']
        editor_schedule = self.schedule('2027-03-02T19:00', zone='America/New_York')
        self.write('plan.schedule', 'b', id=editor, version=editor_version,
                   schedule=editor_schedule)
        b_detail = self.plan_detail('b', editor)
        self.assertEqual(b_detail['calendar']['startLocal'], '2027-03-02T19:00:00')
        a_detail = self.plan_detail('a', editor)
        self.assertEqual(a_detail['status'], 'scheduled')
        self.assertEqual(a_detail['calendar'], {'unavailable': True})
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by)
            VALUES ('{self.space}','{self.a}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        frozen_version = a_detail['version']
        for who in ('a', 'b'):
            self.assertTrue(self.plan_detail(who, editor)['frozen'])
            self.deny(self.plan, who, id=editor, version=frozen_version,
                      place=place, name='Frozen')
            self.deny(self.write, 'plan.schedule', who, id=editor,
                      version=frozen_version, schedule=self.schedule('2027-03-03T19:00'))

    def test_m03_collection_acl_and_order(self):
        hidden = self.place(name='Hidden')
        first = self.place(name='Public A')
        second = self.place(name='Public B')
        personal = self.write('list.create', name='Personal', wishlist=True)
        shared = self.write('list.create', name='Weekend', wishlist=False)
        self.deny(self.read, 'b', view='collections', collection=shared)
        self.assertEqual(self.read('b', view='collections')['lists'], [])
        for p in (first, second):
            self.write('grant', id=p, version=1, role='editor', confirmed=True)
        self.write('list.add', id=personal, version=1, places=[first, second])
        self.write('list.add', id=shared, version=1, places=[hidden])
        self.write('list.grant', id=shared, version=1, role='editor',
                   confirmed=True, space=self.space, recipient=self.b)

        def detail(who='b', target=shared):
            return self.read(who, view='collections', collection=target)

        self.assertEqual(detail()['entries'], [])
        self.deny(self.write, 'list.add', 'b', id=shared, version=2, places=[hidden])
        self.deny(self.write, 'list.trash', 'b', id=shared, version=2, confirmed=True)
        cmd = key()

        def add(who):
            return self.write('list.add', who, id=shared, version=2,
                              places=[first if who == 'a' else second], cmd=cmd)

        with ThreadPoolExecutor(2) as pool:
            self.assertEqual(list(pool.map(add, ['a', 'b'])), [shared, shared])
        self.assertEqual(add('b'), shared)
        left, right = detail()['entries']
        self.assertEqual({left['place'], right['place']}, {first, second})
        self.assertNotIn('position', left)
        personal_order = [e['place'] for e in detail('a', personal)['entries']]
        move = dict(id=shared, version=2, place=left['place'], revision=left['revision'],
                    peer=right['place'], peerRevision=right['revision'])
        self.write('list.move', 'b', **move)
        self.deny(self.write, 'list.move', 'a', **move)
        entries = detail()['entries']
        self.assertEqual([e['place'] for e in entries], [right['place'], left['place']])
        self.assertEqual([e['place'] for e in detail('a', personal)['entries']], personal_order)
        self.assertEqual(self.read('b', list=shared)['count'], 2)
        self.assertEqual(self.read('b', list=personal)['count'], 0)
        self.write('list.note', 'b', id=shared, version=2, place=right['place'],
                   revision=entries[0]['revision'], note='Lunch', priority=2)
        edited = detail()['entries'][0]
        self.assertEqual((edited['priority'], edited['note']), (2, 'Lunch'))
        self.write('list.remove', 'b', id=shared, version=2, place=right['place'],
                   revision=edited['revision'])
        self.assertEqual(len(detail()['entries']), 1)
        self.assertEqual([e['place'] for e in detail('a', personal)['entries']], personal_order)
        empty = self.write('list.create', name='Empty', wishlist=False)
        self.assertEqual(detail('a', empty)['entries'], [])
        self.assertEqual(self.read('a', list=shared)['count'], 2)
        self.assertEqual(self.read('b', list=shared)['count'], 1)
        self.assertEqual(self.read('a', list=personal)['count'], 2)
        self.assertEqual(self.read('a')['count'], 3)
        self.write('list.revoke', id=shared, grant=detail('a')['grant']['id'], version=2, confirmed=True)
        self.deny(add, 'b')
        self.deny(detail)
        self.write('list.archive', id=shared, version=3, confirmed=True)
        self.deny(self.write, 'list.add', id=shared, version=4, places=[first])
        self.write('list.unarchive', id=shared, version=4, confirmed=True)
        self.write('list.trash', id=shared, version=5, confirmed=True)
        self.deny(detail, 'a')
        self.assertEqual(self.read()['count'], 3)
        self.write('list.restore', id=shared, version=6, confirmed=True)
        self.assertEqual(len(detail('a')['entries']), 2)
        self.deny(detail)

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

    def test_m03_portability_isolated_restore(self):
        place=self.place(name='Portable garden')
        self.write('grant',id=place,version=1,role='viewer',confirmed=True)
        visit=self.write('visit',place=place,date='2026-12-01')
        listing=self.write('list.create',name='Portable list',wishlist=True)
        self.write('list.add',id=listing,version=1,places=[place])
        shared=self.place(name='Still shared')
        self.write('grant',id=shared,version=1,role='viewer',confirmed=True)
        media=key()
        self.query(f"""BEGIN;
          INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{media}','M02','media','{self.a}');
          INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ('{media}','Photo','image/jpeg','{self.a}');
          COMMIT;""")
        usage=self.write('media.attach',target=visit,kind='visit',media=media,confirmed=True)
        plan=self.plan(place=place)
        self.write('plan.schedule',id=plan,version=1,schedule=self.schedule('2026-12-31T19:00'))
        event=self.plan_detail(target=plan)['calendar']['id']
        diary=self.write('diary.create',target=visit,kind='visit',date='2026-12-01',title='A day',body='Notes',confirmed=True)
        hidden=self.place(who='b',name='Hidden garden')
        backup=self.write('portability.backup',scope='personal',confirmed=True)
        export=self.write('portability.export','b',scope='shared',confirmed=True)
        visible=self.read('b',view='export',job=export)
        self.assertIn(place,json.dumps(visible))
        self.assertNotIn(hidden,json.dumps(visible))
        self.write('revoke',id=place,grant=self.read(id=place)['grant']['id'],version=2,confirmed=True)
        self.assertNotIn(place,json.dumps(self.read('b',view='export',job=export)))
        clone='ourspace_restore_'+uuid.uuid4().hex
        sql(f'CREATE DATABASE {clone} TEMPLATE {self.db}')
        self.addCleanup(lambda: sql(f'DROP DATABASE {clone}'))
        sql(f"""BEGIN;
          DELETE FROM media_library.media_usage_links WHERE id='{usage}';
          DELETE FROM media_library.media WHERE id='{media}';
          UPDATE account_platform.resources SET deleted_at=now() WHERE id='{media}';
          DELETE FROM food_places.diary_links WHERE visit_id='{visit}';
          DELETE FROM food_places.visit_participants WHERE visit_id='{visit}';
          DELETE FROM food_places.visits WHERE id='{visit}';
          DELETE FROM food_places.date_plan_participants WHERE plan_id='{plan}';
          DELETE FROM food_places.date_plans WHERE id='{plan}';
          DELETE FROM food_places.collection_entries WHERE collection_id='{listing}';
          DELETE FROM food_places.collections WHERE id='{listing}';
          DELETE FROM food_places.places WHERE id='{place}';
          COMMIT;""",clone)
        restored=sql(f"SELECT app_internal.write_food_places(repeat('a',64),gen_random_uuid(),jsonb_build_object('op','portability.restore','scope','personal','confirmed',true,'source','{backup}'))",clone)
        self.assertTrue(restored)
        self.assertEqual(sql(f"SELECT name FROM food_places.places WHERE id='{place}'",clone),'Portable garden')
        self.assertEqual(sql(f"SELECT place_id FROM food_places.visits WHERE id='{visit}'",clone),place)
        self.assertEqual(sql(f"SELECT diary_id FROM food_places.diary_links WHERE visit_id='{visit}'",clone),diary)
        self.assertEqual(sql(f"SELECT primary_place_id FROM food_places.date_plans WHERE id='{plan}'",clone),place)
        self.assertEqual(sql(f"SELECT event_id FROM couple_calendar.event_source_links WHERE source_resource_id='{plan}' AND state='linked'",clone),event)
        self.assertEqual(sql(f"SELECT count(*) FROM couple_calendar.events WHERE id='{event}'",clone),'1')
        self.assertEqual(sql(f"SELECT place_id FROM food_places.collection_entries WHERE collection_id='{listing}'",clone),place)
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{place}' AND revoked_at IS NULL",clone),'0')
        self.assertEqual(sql(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{shared}' AND revoked_at IS NULL",clone),'1')
        refs=json.loads(sql(f"SELECT app_internal.read_food_places(repeat('a',64),jsonb_build_object('view','references','target','{visit}','kind','visit'))",clone))
        self.assertTrue(refs['media'][0]['unavailable'])
        self.assertEqual(sql(f"SELECT count(*) FROM food_places.places WHERE id='{hidden}'",clone),'1')

    def test_m03_trash_restore_and_missing_media(self):
        place=self.place(name='Restore garden')
        self.write('grant',id=place,version=1,role='viewer',confirmed=True)
        visit=self.write('visit',place=place,date='2026-12-01')
        media=key()
        self.query(f"""BEGIN;
          INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{media}','M02','media','{self.a}');
          INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ('{media}','Photo','image/jpeg','{self.a}');
          COMMIT;""")
        self.write('media.attach',target=visit,kind='visit',media=media,confirmed=True)
        impact=self.read(view='trash_impact',target=place,kind='place')
        self.assertEqual(impact['visits'],1)
        self.deny(self.write,'place.trash','b',id=place,version=2,confirmed=True)
        cmd=key()
        self.write('place.trash',id=place,version=2,confirmed=True,cmd=cmd)
        self.assertEqual(self.write('place.trash',id=place,version=2,confirmed=True,cmd=cmd),place)
        self.deny(self.read,id=place)
        self.deny(self.read,'b',id=place)
        item=self.query(f"SELECT id FROM account_platform.trashed_items WHERE source_id='{place}' AND state='trashed'")
        self.query(f"SELECT app_internal.restore_trashed_item(repeat('a',64),gen_random_uuid(),'{item}')")
        self.assertEqual(self.read(id=place)['id'],place)
        self.deny(self.read,'b',id=place)
        self.write('visit.delete',id=visit,version=1,confirmed=True)
        item=self.query(f"SELECT id FROM account_platform.trashed_items WHERE source_id='{visit}' AND state='trashed'")
        self.query(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}'")
        self.query(f"SELECT app_internal.restore_trashed_item(repeat('a',64),gen_random_uuid(),'{item}')")
        self.assertTrue(self.read(view='references',target=visit,kind='visit')['media'][0]['unavailable'])
        self.assertEqual(self.read(view='visits',visit=visit)['id'],visit)
        self.write('place.trash',id=place,version=self.read(id=place)['version'],confirmed=True)
        item=self.query(f"SELECT id FROM account_platform.trashed_items WHERE source_id='{place}' AND state='trashed'")
        self.query(f"UPDATE account_platform.trashed_items SET expires_at=now()-interval '1 second' WHERE id='{item}'")
        with self.assertRaises(subprocess.CalledProcessError):
            self.query(f"SELECT app_internal.restore_trashed_item(repeat('a',64),gen_random_uuid(),'{item}')")
        self.query(f"SELECT app_internal.purge_trashed_item(repeat('a',64),gen_random_uuid(),'{item}')")
        self.assertEqual(self.query(f"SELECT name FROM food_places.places WHERE id='{place}'"),'Đã xóa')
        self.assertEqual(self.read(view='visits',visit=visit)['id'],visit)

    def test_m03_trip_and_expense_references(self):
        place=self.place()
        visit=self.write('visit',place=place,date='2026-12-01')
        trip=key()
        self.query(f"""BEGIN;
          INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{trip}','M04','trip','{self.a}');
          INSERT INTO travel_planner.trips(id,title) VALUES ('{trip}','Weekend');
          COMMIT;""")
        options=self.read(view='trip_options',target=place)['trips']
        self.assertEqual(options,[{'id':trip,'title':'Weekend'}])
        self.assertEqual(self.read('b',view='trip_options',target=self.place(who='b'))['trips'],[])
        cmd=key()
        stop=self.write('trip.add',target=place,trip=trip,confirmed=True,cmd=cmd)
        self.assertEqual(self.write('trip.add',target=place,trip=trip,confirmed=True,cmd=cmd),stop)
        self.assertEqual(self.query(f"SELECT place_id FROM travel_planner.trip_stops WHERE id='{stop}'"),place)
        self.assertEqual(self.query(f"SELECT count(*) FROM food_places.visits WHERE place_id='{place}'"),'1')
        other=self.place(who='b',name='Other')
        self.deny(self.write,'trip.add','b',target=other,trip=trip,confirmed=True)
        fields=dict(target=visit,title='Lunch',amount='600000',currency='VND',date='2026-12-01',
                    payer='self',confirmed=True)
        self.deny(self.write,'expense.create',**dict(fields,amount='-1'))
        self.query("""CREATE FUNCTION public.fail_expense() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN RAISE EXCEPTION 'expense unavailable' USING ERRCODE='42501'; END $$;
          CREATE TRIGGER fail_expense BEFORE INSERT ON budget_savings.expenses
          FOR EACH ROW EXECUTE FUNCTION public.fail_expense();""")
        failed=key()
        self.deny(self.write,'expense.create',cmd=failed,**fields)
        self.assertEqual(self.query(f"SELECT count(*) FROM food_places.visits WHERE id='{visit}'"),'1')
        self.assertEqual(self.query(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{failed}'"),'0')
        self.query("DROP TRIGGER fail_expense ON budget_savings.expenses; DROP FUNCTION public.fail_expense()")
        expense=self.write('expense.create',cmd=failed,**fields)
        self.assertEqual(self.write('expense.create',cmd=failed,**fields),expense)
        rows=self.read(view='expenses',target=visit)['expenses']
        self.assertEqual([(r['id'],r['currency']) for r in rows],[(expense,'VND')])
        self.assertEqual(self.query(f"SELECT count(*) FROM budget_savings.expense_payments WHERE expense_id='{expense}'"),'1')
        self.assertEqual(self.query(f"SELECT count(*) FROM budget_savings.expense_allocations WHERE expense_id='{expense}'"),'1')
        self.write('visit.grant',id=visit,version=1,role='editor',confirmed=True,space=self.space,recipient=self.b)
        self.assertEqual(self.read('b',view='expenses',target=visit)['expenses'],[])
        self.deny(self.write,'expense.link','b',target=visit,expense=expense,confirmed=True)
        self.query(f"SELECT app_internal.issue_resource_grant(repeat('a',64),gen_random_uuid(),'{expense}','{self.space}','{self.b}','viewer',1,true)")
        self.assertEqual(self.read('b',view='expenses',target=visit)['expenses'][0]['id'],expense)
        self.write('expense.unlink',target=visit,expense=expense,confirmed=True)
        self.assertEqual(self.read(view='expenses',target=visit)['expenses'],[])
        self.assertTrue(self.query(f"SELECT id FROM budget_savings.expenses WHERE id='{expense}'"))
        self.write('expense.link',target=visit,expense=expense,confirmed=True)
        self.assertEqual(len(self.read(view='expenses',target=visit)['expenses']),1)

    def test_m03_media_and_diary_references(self):
        place=self.place()
        self.write('grant',id=place,version=1,role='viewer',confirmed=True)
        visit=self.write('visit',place=place,date='2026-01-01',visibility='shared',
                         role='viewer',confirmed=True)
        media=key()
        self.query(f"""BEGIN;
          INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{media}','M02','media','{self.a}');
          INSERT INTO media_library.media(id,title,mime_type,uploaded_by)
            VALUES ('{media}','Garden photo','image/jpeg','{self.a}');
          COMMIT;""")
        fields=dict(target=visit,kind='visit',confirmed=True)
        self.deny(self.write,'media.attach',media=media,**fields)
        self.query(f"SELECT app_internal.share_media(repeat('a',64),gen_random_uuid(),'{media}','{self.b}','{self.space}','share_existing',1,true)")
        grant=self.query(f"SELECT id FROM account_platform.resource_grants WHERE resource_id='{media}' AND grantee_id='{self.b}' AND revoked_at IS NULL")
        place_usage=self.write('media.attach',target=place,kind='place',confirmed=True,media=media)
        self.write('media.cover',target=place,kind='place',confirmed=True,usage=place_usage)
        self.assertTrue(self.read(view='references',target=place,kind='place')['media'][0]['cover'])
        cmd=key()
        usage=self.write('media.attach',cmd=cmd,media=media,**fields)
        self.assertEqual(self.write('media.attach',cmd=cmd,media=media,**fields),usage)
        refs=lambda who='a': self.read(who,view='references',target=visit,kind='visit')
        self.assertEqual(refs('b')['media'][0]['title'],'Garden photo')
        self.query(f"SELECT app_internal.revoke_resource_grant(repeat('a',64),gen_random_uuid(),'{media}','{grant}',2,true)")
        self.assertTrue(refs('b')['media'][0]['unavailable'])
        diary_cmd=key()
        diary=self.write('diary.create',cmd=diary_cmd,date='2026-01-01',title='A day',body='Notes',**fields)
        self.assertEqual(self.write('diary.create',cmd=diary_cmd,date='2026-01-01',title='A day',body='Notes',**fields),diary)
        self.assertEqual(refs()['diaries'][0]['id'],diary)
        self.assertEqual(refs('b')['diaries'],[])
        self.write('media.unlink',usage=usage,**fields)
        self.write('diary.unlink',diary=diary,**fields)
        self.assertEqual(refs()['media'],[])
        self.assertEqual(refs()['diaries'],[])
        self.assertTrue(self.query(f"SELECT id FROM photobooks.diary_entries WHERE id='{diary}'"))

    def test_m03_discovery_visible_spending(self):
        place=self.place(name='Spending garden')
        self.write('grant',id=place,version=1,role='viewer',confirmed=True)
        first=self.write('visit',place=place,date='2026-12-01',visibility='shared',
                         role='editor',confirmed=True)
        second=self.write('visit',place=place,date='2026-12-02')
        other=self.write('visit','b',place=place,date='2026-12-03')
        fields=dict(title='Lunch',amount='100',currency='VND',date='2026-12-01',
                    payer='self',confirmed=True)
        expense=self.write('expense.create',target=first,**fields)
        self.write('expense.link',target=second,expense=expense,confirmed=True)
        self.write('expense.create',target=second,**dict(fields,amount='12.50',currency='USD'))
        self.write('expense.create','b',target=other,**dict(fields,amount='999'))
        discover=lambda who='a',**q: self.read(who,view='discover',**q)['insights']['spending']
        self.assertEqual(discover(text='Spending garden'),
                         [{'amount':'12.50','currency':'USD'},{'amount':'100.00','currency':'VND'}])
        self.assertEqual(discover('b',text='Spending garden'),
                         [{'amount':'999.00','currency':'VND'}])
        self.assertEqual(discover(text='unmatched'),[])
        self.query(f"SELECT app_internal.issue_resource_grant(repeat('a',64),gen_random_uuid(),'{expense}','{self.space}','{self.b}','viewer',1,true)")
        self.assertEqual(discover('b',text='Spending garden'),
                         [{'amount':'1099.00','currency':'VND'}])

    def test_m03_discovery_and_visible_insights(self):
        place = self.place(name='Garden', categories=['nature'], tags=['quiet'], details={'area':'District 1'})
        hidden = self.place(name='Private B', who='b')
        self.write('grant', id=place, version=1, role='viewer', confirmed=True)
        visits = [self.write('visit', place=place, date=d, visibility='shared',
                             role='viewer', confirmed=True)
                  for d in ('2025-12-01','2026-01-02')]
        self.write('visit', place=place, date='2026-01-03')
        self.write('preference', place=place, favorite=True, revisit=True)
        b_pref=self.write('preference', 'b', place=place, favorite=True, revisit=False)
        self.write('review', 'b', visit=visits[0], overall=5)
        discover = lambda who='a', **q: self.read(who, view='discover', **q)
        a=discover(category='nature',area='District',tags='quiet',favorite='mine',seed='one')
        self.assertEqual(a['count'], 1)
        self.assertEqual(a['picked']['id'], place)
        self.assertEqual((a['insights']['distinctVisited'],a['insights']['totalVisits'],
                          a['insights']['revisited']), (1,3,1))
        b=discover('b',text='Garden',seed='two')
        self.assertEqual(b['insights']['totalVisits'], 2)
        self.assertEqual(b['places'][0]['rating'], 5)
        self.assertIsNone(a['places'][0]['rating'])
        self.assertEqual(discover(favorite='both')['count'], 0)
        self.write('preference.grant', 'b', place=place, id=b_pref, version=1, confirmed=True,
                   space=self.space, recipient=self.a)
        self.assertEqual(discover(favorite='both')['count'], 1)
        self.assertEqual(discover(text='Private B',seed='x')['picked'], None)
        self.assertEqual(discover('b',text='Private B')['places'][0]['id'], hidden)
        self.assertEqual(discover(tags='quiet,missing',seed='x')['count'], 0)
        self.assertEqual([m['month'] for m in a['insights']['months']], ['2025-12','2026-01'])
        self.assertEqual(discover(since='2026-01-01')['count'], 1)

    def test_m03_menu_snapshots_and_preferences(self):
        place = self.place(categories=['cafe'])
        self.write('grant', id=place, version=1, role='editor', confirmed=True)
        dish = self.write('dish', place=place, name='Matcha', kind='drink', price=30, currency='VND')
        self.write('dish.preference', place=place, dish=dish, want=True, favorite=True)
        menu = lambda who='a', **kw: self.read(who, view='menu', place=place, **kw)
        self.assertTrue(menu()['dishes'][0]['want'])
        self.assertFalse(menu('b')['dishes'][0]['want'])
        first = self.write('visit', place=place, date='2026-12-01', visibility='shared',
                           role='editor', confirmed=True, proposePartner=True)
        self.write('visit.respond', 'b', id=first, version=2, state='confirmed')
        second = self.write('visit', place=place, date='2026-12-02')
        item = self.write('item', visit=first, dish=dish, label='Matcha', quantity=2, price=28, currency='VND')
        self.write('dish', id=dish, version=1, place=place, name='Matcha mới', kind='drink', price=35, currency='VND')
        self.write('item', visit=second, dish=dish, label='Matcha mới', price=35, currency='VND')
        self.assertEqual(menu(visit=first)['items'][0]['observed_price'], 28)
        self.assertEqual(menu(visit=first)['items'][0]['label'], 'Matcha')
        self.assertEqual(menu(visit=second)['items'][0]['observed_price'], 35)
        self.write('item.review', 'b', id=item, visit=first, rating=4.5, notes='Good')
        self.assertEqual(menu('b', visit=first)['items'][0]['myReview']['rating'], 4.5)
        self.assertIsNone(menu(visit=first)['items'][0]['myReview'])
        pref = self.write('preference', place=place, favorite=True, revisit=False, note='Later')
        self.assertEqual(menu('b')['preferences'], [])
        self.write('preference', 'b', place=place, favorite=False, revisit=True)
        self.write('preference.grant', place=place, id=pref, version=1, confirmed=True,
                   space=self.space, recipient=self.b)
        self.assertEqual(len(menu('b')['preferences']), 2)
        self.write('dish.archive', place=place, id=dish, version=2, confirmed=True)
        self.assertEqual(menu()['dishes'], [])
        self.assertEqual(menu(visit=first)['items'][0]['dish_id'], dish)

    def test_m03_review_attribution_and_visible_averages(self):
        place = self.place()
        self.write('grant', id=place, version=1, role='viewer', confirmed=True)
        visit = self.write('visit', place=place, date='2026-12-01',
                           visibility='shared', role='viewer', confirmed=True, proposePartner=True)
        self.write('visit.respond', 'b', id=visit, version=2, state='confirmed')
        for rating in (0, 5.3, 2.3):
            self.deny(self.write, 'review', visit=visit, overall=rating)
        a = self.write('review', visit=visit, overall=4.5, notes='A')
        b = self.write('review', 'b', visit=visit, overall=4, aspects={'experience': 4.5})
        read = lambda who='a': self.read(who, view='reviews', visit=visit)
        self.assertEqual((read()['count'], read()['average']), (1, 4.5))
        self.assertEqual((read('b')['count'], read('b')['average']), (1, 4))
        self.deny(self.write, 'review', 'b', id=a, visit=visit, version=1, overall=5)
        self.write('review.grant', id=a, visit=visit, version=1, role='viewer', confirmed=True,
                   space=self.space, recipient=self.b)
        self.write('review.grant', 'b', id=b, visit=visit, version=1, role='viewer',
                   confirmed=True, space=self.space, recipient=self.a)
        self.assertEqual((read()['count'], read()['average']), (2, 4.25))
        self.assertEqual((read('b')['count'], read('b')['average']), (2, 4.25))
        self.write('review', id=a, visit=visit, version=2, overall=5, notes='Updated')
        self.assertEqual(read()['average'], 4.5)
        self.assertEqual(next(r for r in read()['reviews'] if r['id']==a)['history'][0]['overall'], 4.5)
        self.assertEqual(next(r for r in read('b')['reviews'] if r['id']==a)['history'], [])
        self.assertEqual(self.query(f"SELECT count(*) FROM food_places.visit_review_revisions WHERE review_id='{a}'"), '1')
        self.write('review.revoke', id=a, visit=visit, version=3,
                   grant=next(r['grant']['id'] for r in read()['reviews'] if r['id']==a), confirmed=True)
        self.assertEqual(read('b')['count'], 1)
        self.assertEqual(self.read(view='reviews', place=place)['visitCount'], 1)
        self.write('visit.delete', id=visit, version=3, confirmed=True)
        self.assertEqual(self.read(view='reviews', place=place)['count'], 0)

    def test_m03_visits_history_and_participants(self):
        place = self.place()
        self.write('grant', id=place, version=1, role='viewer', confirmed=True)
        cmd = key()
        fields = dict(place=place, date='2026-12-01', notes='Morning', proposePartner=True)
        visit = self.write('visit', cmd=cmd, **fields)
        self.assertEqual(self.write('visit', cmd=cmd, **fields), visit)
        second = self.write('visit', place=place, date='2026-12-01', notes='Evening')
        self.assertNotEqual(visit, second)
        wishlist = self.write('list.create', name='Revisit later', wishlist=True)
        self.write('list.add', id=wishlist, version=1, places=[place])
        card = lambda who='a': self.read(who, view='visits', visit=visit)
        self.assertEqual(card()['date'], '2026-12-01')
        self.assertEqual(self.read(view='collections', collection=wishlist)['entries'][0]['place'], place)
        self.assertEqual([p['state'] for p in card()['participants']], ['confirmed', 'proposed'])
        self.deny(card, 'b')
        self.write('visit.grant', id=visit, version=1, role='viewer', confirmed=True,
                   space=self.space, recipient=self.b)
        self.write('visit.respond', 'b', id=visit, version=2, state='confirmed')
        self.assertEqual([p['state'] for p in card('b')['participants']], ['confirmed', 'confirmed'])
        self.deny(self.write, 'visit.respond', 'a', id=visit, version=3, state='declined')
        self.write('visit', id=visit, version=3, place=place, date='2026-12-02', notes='Edited')
        self.assertEqual(card()['notes'], 'Edited')
        self.write('visit.delete', id=visit, version=4, confirmed=True)
        self.deny(card)
        self.assertEqual(self.read(view='visits')['visits'][0]['id'], second)
        self.assertEqual(self.read(id=place)['id'], place)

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
