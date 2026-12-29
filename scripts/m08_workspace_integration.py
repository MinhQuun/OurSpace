"""Synthetic PostgreSQL checks for M08 Stage 11 workspace, letters, capsules,
trash/export/backup and D35 reconnect policy."""
from subprocess import CalledProcessError
import time
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from seed_local import seed


class SpecialMomentsWorkspaceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.database = 'ourspace_m08ws_' + uuid.uuid4().hex[:14]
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

    def q(self, statement):
        return sql(statement, self.database)

    def advance(self, seconds):
        # Owner-only DDL in this disposable DB. Production has no clock override.
        assert self.database.startswith('ourspace_m08ws_')
        self.q(f"""CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
          LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
            SELECT clock_timestamp()+make_interval(secs=>{int(seconds)})
          $$;""")

    def test_a_moments_perspectives_collections_milestones(self):
        private = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{private}',
          'Private date','Only mine','2026-01-02',NULL,NULL,'published',false);""")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('b',64),true) WHERE id='{private}';"), '0')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moment_perspectives(repeat('b',64),'{private}');"), '0')
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.add_moment_perspective(repeat('b',64),'{uuid.uuid4()}','{private}','intrude');")
        shared = str(uuid.uuid4())
        cmd = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{cmd}','{shared}',
          'Shared date','Together','2026-02-03',NULL,NULL,'published',true);""")
        self.assertEqual(self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{cmd}','{shared}',
          'Shared date','Together','2026-02-03',NULL,NULL,'published',true);"""), shared)
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('b',64),true) WHERE id='{shared}';"), '1')
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{shared}' AND revoked_at IS NULL;"), '1')
        self.q(f"SELECT app_internal.add_moment_perspective(repeat('b',64),'{uuid.uuid4()}','{shared}','Her view');")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moment_perspectives(repeat('a',64),'{shared}');"), '1')
        self.q(f"""SELECT app_internal.update_moment(repeat('a',64),'{uuid.uuid4()}','{shared}',
          'Shared date','Together','2026-02-03',NULL,NULL,'archived',1);""")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('a',64),false) WHERE id='{shared}';"), '0')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('a',64),true) WHERE id='{shared}' AND state='archived';"), '1')

        collection = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_collection(repeat('a',64),'{uuid.uuid4()}','{collection}',
          'Trips','Our trips',true);""")
        self.q(f"SELECT app_internal.add_collection_moment(repeat('a',64),'{uuid.uuid4()}','{collection}','{shared}');")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_collection_moments(repeat('b',64),'{collection}');"), '1')
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.remove_collection_moment(repeat('b',64),'{uuid.uuid4()}','{collection}','{shared}');")
        self.q(f"SELECT app_internal.remove_collection_moment(repeat('a',64),'{uuid.uuid4()}','{collection}','{shared}');")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_collection_moments(repeat('a',64),'{collection}');"), '0')

        anniversary = self.q(f"""SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}',
          'Linked M05 Anniversary','relationship','2028-05-01','Asia/Ho_Chi_Minh',true,'feb_28','elapsed');""")
        self.q(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES ('{uuid.uuid4()}','{anniversary}','{self.owner}','{self.recipient}','{self.space}','viewer');""")
        milestone = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_milestone(repeat('a',64),'{uuid.uuid4()}','{milestone}',
          'First trip','We went away','2026-03-04',NULL,true);""")
        linked = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_milestone(repeat('a',64),'{uuid.uuid4()}','{linked}',
          'Anniversary milestone','Linked',NULL,'{anniversary}',true);""")
        self.assertEqual(self.q(f"SELECT anniversary_date::text FROM app_internal.list_milestones(repeat('b',64)) WHERE id='{linked}';"), '2028-05-01')
        self.q(f"""UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
          WHERE resource_id='{anniversary}' AND revoked_at IS NULL;""")
        self.assertEqual(self.q(f"SELECT coalesce(anniversary_date::text,'hidden') FROM app_internal.list_milestones(repeat('b',64)) WHERE id='{linked}';"), 'hidden')
        self.assertEqual(self.q(f"SELECT occurred_on::text FROM app_internal.list_milestones(repeat('a',64)) WHERE id='{linked}';"), '')

        self.assertEqual(self.q(f"""SELECT anniversary_id IS NULL FROM
            app_internal.list_milestones(repeat('b',64)) WHERE id='{linked}';"""), 't')
        hidden = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_milestone(repeat('a',64),'{uuid.uuid4()}','{hidden}',
          'Private anniversary','Personal',NULL,'{anniversary}',false);""")
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.list_milestones(repeat('b',64))
            WHERE id='{hidden}';"""), '0')

        # QA 01–03: last created, first chronologically, two authors, two memberships.
        late, second = uuid.uuid4(), uuid.uuid4()
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{late}',
          'Late entry','','2024-02-03',NULL,NULL,'published',false);
          SELECT app_internal.create_collection(repeat('a',64),'{uuid.uuid4()}','{second}','Other','',false);
          SELECT app_internal.add_collection_moment(repeat('a',64),'{uuid.uuid4()}','{collection}','{late}');
          SELECT app_internal.add_collection_moment(repeat('a',64),'{uuid.uuid4()}','{second}','{late}');
          SELECT app_internal.add_collection_moment(repeat('a',64),'{uuid.uuid4()}','{collection}','{shared}');
          SELECT app_internal.add_moment_perspective(repeat('a',64),'{uuid.uuid4()}','{shared}','My view');""")
        self.assertEqual(self.q(f"""SELECT id FROM app_internal.list_moments(repeat('a',64),true)
          WHERE id IN ('{late}','{shared}') LIMIT 1;"""), shared)
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.list_moment_perspectives(repeat('b',64),'{shared}')
          WHERE (author_id='{self.owner}' AND body='My view')
             OR (author_id='{self.recipient}' AND body='Her view');"""), '2')
        self.assertEqual(self.q(f"""SELECT moment_count FROM app_internal.list_collections(repeat('a',64))
          WHERE id='{collection}';"""), '2')
        self.assertEqual(self.q(f"""SELECT moment_count FROM app_internal.list_collections(repeat('b',64))
          WHERE id='{collection}';"""), '1')
        self.assertEqual(self.q(f"""SELECT id FROM app_internal.list_collection_moments(repeat('b',64),
          '{collection}');"""), shared)
        self.assertEqual(self.q(f"SELECT count(*) FROM special_moments.collection_memberships WHERE moment_id='{late}';"), '2')
        with self.assertRaises(CalledProcessError):
            self.q(f"""SELECT app_internal.update_moment(repeat('a',64),'{uuid.uuid4()}','{shared}',
              'Stale','Old','2026-02-03',NULL,NULL,'published',1);""")
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{shared}';")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.add_moment_perspective(repeat('b',64),'{uuid.uuid4()}','{shared}','Stale');")
        self.assertEqual(self.q(f"""SELECT moment_count FROM app_internal.list_collections(repeat('b',64))
          WHERE id='{collection}';"""), '0')

    def test_a_timeline_editor_scope_and_calendar_date(self):
        moment = uuid.uuid4()
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',
          'Timeline target','First','2024-04-15',NULL,NULL,'published',false);""")

        def feed(actor):
            return self.q(f"""SELECT item->>'role' FROM app_internal.m08_timeline(repeat('{actor}',64),
              NULL,NULL,'target','2024-04','all',false,'{moment}') item;""")

        self.assertEqual(feed('b'), '')
        share = f"SELECT app_internal.m08_share_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',1,'editor');"
        self.q(share)
        self.q(share)
        self.assertEqual(feed('a'), 'owner')
        self.assertEqual(feed('b'), 'editor')
        self.q(f"""SELECT app_internal.update_moment(repeat('b',64),'{uuid.uuid4()}','{moment}',
          'Timeline target','Edited','2024-04-15',NULL,NULL,'published',2);""")
        change = f"SELECT app_internal.m08_write_perspective(repeat('b',64),'{uuid.uuid4()}','{moment}','First',0);"
        self.q(change)
        self.q(change)
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m08_write_perspective(repeat('b',64),'{uuid.uuid4()}','{moment}','Overwrite',0);")
        self.q(f"SELECT app_internal.m08_share_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',3,'private');")
        with self.assertRaises(CalledProcessError):
            self.q(f"""SELECT app_internal.update_moment(repeat('b',64),'{uuid.uuid4()}','{moment}',
              'Timeline target','Denied','2024-04-15',NULL,NULL,'published',4);""")
        self.assertEqual(feed('b'), '')
        self.assertEqual(self.q(f"SELECT body FROM special_moments.moments WHERE id='{moment}';"), 'Edited')
        # BR-M08-73: M08 stores no recurrence/rrule columns; M05 owns recurrence.
        self.assertEqual(self.q("""SELECT count(*) FROM information_schema.columns
          WHERE table_schema='special_moments' AND (column_name ILIKE '%recurrence%' OR column_name ILIKE '%rrule%');"""), '0')
        # UC-M08-22 / EX-M08-04: concurrent Moment edits enforce optimistic version check.
        self.q(f"SELECT app_internal.m08_share_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',4,'editor');")
        self.q(f"""SELECT app_internal.update_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',
          'Timeline target','Owner v6','2024-04-15',NULL,NULL,'published',5);""")
        with self.assertRaises(CalledProcessError):
            self.q(f"""SELECT app_internal.update_moment(repeat('b',64),'{uuid.uuid4()}','{moment}',
              'Timeline target','Stale partner v5','2024-04-15',NULL,NULL,'published',5);""")
        self.assertEqual(self.q(f"SELECT body FROM special_moments.moments WHERE id='{moment}';"), 'Owner v6')
        self.q(f"""SELECT app_internal.update_moment(repeat('b',64),'{uuid.uuid4()}','{moment}',
          'Timeline target','Merged partner v7','2024-04-15',NULL,NULL,'published',6);""")
        self.assertEqual(self.q(f"SELECT body FROM special_moments.moments WHERE id='{moment}';"), 'Merged partner v7')
        self.q(f"SELECT app_internal.m08_share_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',7,'private');")
        collection = uuid.uuid4()
        self.q(f"""SELECT app_internal.create_collection(repeat('a',64),'{uuid.uuid4()}','{collection}','Test','',true);
            SELECT app_internal.add_collection_moment(repeat('a',64),'{uuid.uuid4()}','{collection}','{moment}');
            SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{collection}');""")
        self.assertEqual(feed('a'), 'owner')

        anniversary = self.q(f"""SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}',
          'Shared day','relationship','2024-02-15','UTC',true,'feb_28','elapsed');""")
        milestone, capsule = uuid.uuid4(), uuid.uuid4()
        self.q(f"""SELECT app_internal.create_milestone(repeat('a',64),'{uuid.uuid4()}','{milestone}',
          'A story','','2023-03-14',NULL,true);
          SELECT app_internal.m08_edit_milestone(repeat('a',64),'{uuid.uuid4()}','{milestone}',
          'A story','Linked','published',1,NULL,'{anniversary}');
          SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
            'A date',clock_timestamp()+interval '1 week','UTC','secret','{anniversary}');
          SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,'text','Day',NULL,NULL);
          SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
            ARRAY['{self.recipient}']::uuid[]);""")
        rev = self.q(f"SELECT version FROM special_moments.time_capsules WHERE id='{capsule}';")
        self.q(f"""SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',{rev});
          SELECT app_internal.seal_time_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',true);""")
        frozen = f"""SELECT s.original_unlock_at,c.unlock_at,s.sha256 FROM special_moments.time_capsules c
            JOIN special_moments.time_capsule_snapshots s ON s.capsule_id=c.id WHERE c.id='{capsule}';"""
        before = self.q(frozen)
        self.assertTrue(before)
        self.q(f"""SELECT app_internal.update_anniversary_original_date(repeat('a',64),'{uuid.uuid4()}',
          '{anniversary}',1,'2024-02-20');""")
        self.assertEqual(self.q(frozen), before)
        self.assertEqual(self.q(f"""SELECT anniversary_date FROM app_internal.list_milestones(repeat('a',64))
          WHERE id='{milestone}' AND occurred_on IS NULL;"""), '2024-02-20')
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.m08_timeline(repeat('b',64),
          NULL,NULL,'','','all',false,'{milestone}');"""), '0')
        self.q(f"""SELECT app_internal.m08_edit_milestone(repeat('a',64),'{uuid.uuid4()}','{milestone}',
          'A story','Separate','published',2,'2024-02-17',NULL);""")
        self.assertEqual(self.q(f"""SELECT occurred_on FROM app_internal.list_milestones(repeat('b',64))
          WHERE id='{milestone}' AND anniversary_id IS NULL;"""), '2024-02-17')

    def test_a_linked_sources_and_private_preparation(self):
        import json

        def write(module, op, **fields):
            data = json.dumps(dict(op=op, **fields)).replace("'", "''")
            return self.q(f"SELECT app_internal.write_{module}(repeat('a',64),'{uuid.uuid4()}','{data}');")

        def links(who, story):
            return self.q(f"SELECT app_internal.m08_story_links(repeat('{who}',64),'{story}')::text;")

        def attach(story, kind, source, who='a'):
            query = f"""SELECT app_internal.m08_change_link(repeat('{who}',64),'{uuid.uuid4()}',
                '{story}','{kind}','{source}',true);"""
            self.assertEqual(self.q(query), str(story))
            self.assertEqual(self.q(query), str(story))

        # AC-M08-02 / EX-M08-01: blank title rejected without creating a record.
        for bad_title in ('', '   '):
            with self.assertRaises(CalledProcessError):
                self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{uuid.uuid4()}',
                  '{bad_title}','Body','2024-02-01',NULL,NULL,'published',false);""")
        # BR-M08-04 / BR-M08-13: creating a past Moment never auto-creates M01/M03/M04/M05/M07 rows.
        before_counts = self.q("""SELECT jsonb_build_object(
          'visits',(SELECT count(*) FROM food_places.visits),
          'expenses',(SELECT count(*) FROM budget_savings.expenses),
          'trips',(SELECT count(*) FROM travel_planner.trips),
          'diary',(SELECT count(*) FROM photobooks.diary_entries),
          'anniversaries',(SELECT count(*) FROM couple_calendar.anniversaries))::text;""")
        past_moment = uuid.uuid4()
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{past_moment}',
          'Two years ago','No side effects','2024-01-01',NULL,NULL,'published',false);""")
        after_counts = self.q("""SELECT jsonb_build_object(
          'visits',(SELECT count(*) FROM food_places.visits),
          'expenses',(SELECT count(*) FROM budget_savings.expenses),
          'trips',(SELECT count(*) FROM travel_planner.trips),
          'diary',(SELECT count(*) FROM photobooks.diary_entries),
          'anniversaries',(SELECT count(*) FROM couple_calendar.anniversaries))::text;""")
        self.assertEqual(after_counts, before_counts)
        diary = self.q(f"SELECT app_internal.create_diary_entry(repeat('a',64),'{uuid.uuid4()}','2026-01-01','Alone','Private diary');")
        book = self.q(f"SELECT app_internal.register_photobook(repeat('a',64),'{uuid.uuid4()}','Book A','','portrait');")
        place = write('food_places', 'place', name='Small cafe', categories=['cafe'], tags=[], details={})
        visit = write('food_places', 'visit', place=place, date='2026-12-01')
        trip = write('travel_planner', 'trip.save', title='Trip A', planningMode='quick', timeZone='Asia/Ho_Chi_Minh')
        activity = write('travel_planner', 'activity.save', tripId=trip, title='Coffee break')
        # AC-M08-68 / BR-M08-15 / BR-M08-76: completing M04 Trip does not auto-create Moment/Milestone/Letter.
        m08_before_trip = self.q("""SELECT jsonb_build_object(
          'moments',(SELECT count(*) FROM special_moments.moments),
          'milestones',(SELECT count(*) FROM special_moments.milestones),
          'letters',(SELECT count(*) FROM special_moments.love_letters))::text;""")
        trip_ver = int(self.q(f"SELECT version FROM account_platform.resources WHERE id='{trip}';"))
        write('travel_planner', 'trip.status', id=trip, version=trip_ver, status='completed', confirmed=True)
        m08_after_trip = self.q("""SELECT jsonb_build_object(
          'moments',(SELECT count(*) FROM special_moments.moments),
          'milestones',(SELECT count(*) FROM special_moments.milestones),
          'letters',(SELECT count(*) FROM special_moments.love_letters))::text;""")
        self.assertEqual(m08_after_trip, m08_before_trip)
        goal = write('bucket_list', 'goal.create', title='Plan A', method='checklist')
        write('bucket_list', 'task.create', id=goal, version=1, title='Secret rehearsal', notes='Do not disclose')
        task = self.q(f"SELECT id FROM bucket_list.tasks WHERE goal_id='{goal}';")
        expense = write('budget_savings', 'expense.create', title='Secret box', amount='765432', currency='VND',
                        spentOn='2026-12-25', payments=[dict(accountId=self.owner, amount='765432')],
                        participants=[dict(accountId=self.owner)])
        moment, surprise = uuid.uuid4(), uuid.uuid4()
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',
          'Trip note','Together','2026-02-03',NULL,NULL,'published',true);
          SELECT app_internal.register_secret_surprise(repeat('a',64),'{uuid.uuid4()}','{surprise}',
            '{self.recipient}',NULL,'Quiet','Closed',clock_timestamp()+interval '1 day','UTC','secret',NULL);""")
        completed = write('bucket_list','goal.create', title='Garden', method='checklist', criteria='Grow',
                          confirmationMode='owner', activate=True)

        def step(op, **fields):
            version = self.q(f"SELECT version FROM account_platform.resources WHERE id='{completed}';")
            return write('bucket_list', op, id=completed, version=int(version), **fields)

        count = "SELECT count(*) FROM special_moments.moments;"
        initial = self.q(count)
        step('task.create', title='Grow basil')
        plant = self.q(f"SELECT id FROM bucket_list.tasks WHERE goal_id='{completed}';")
        step('task.status', task=plant, status='done')
        step('goal.confirm')
        step('achievement.create', achievedOn='2026-12-20', title='First leaves')
        self.assertEqual(self.q(count), initial)
        achievement = self.q(f"SELECT id FROM bucket_list.achievements WHERE goal_id='{completed}';")
        sources = dict(diary=diary, photobook=book, place=place, visit=visit, trip=trip, activity=activity, goal=goal)
        sources['achievement'] = achievement
        for kind, source in sources.items():
            attach(moment, kind, source)
        # BR-M08-80: re-attaching with a new commandId does not duplicate story_links.
        attach(moment, 'diary', diary)
        self.assertEqual(self.q(f"""SELECT count(*) FROM special_moments.story_links
          WHERE story_id='{moment}' AND kind='diary' AND source_id='{diary}';"""), '1')
        visible = json.loads(links('a', moment))
        self.assertEqual({i['kind']:i['id'] for i in visible}, sources)
        self.assertEqual(len(visible), len(sources))
        self.assertEqual(links('b', moment), '[]')
        # BR-M08-62 / BR-M08-74: sharing Moment does not grant access to linked M01/M03/M04 sources.
        self.assertEqual(self.q(f"""SELECT count(*) FROM account_platform.resource_grants
          WHERE resource_id IN ('{diary}','{book}','{place}','{visit}','{trip}','{activity}') AND revoked_at IS NULL;"""), '0')
        with self.assertRaises(CalledProcessError):
            attach(moment, 'diary', diary, 'b')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_diary_entries(repeat('a',64)) WHERE id='{diary}';"), '1')
        # BR-M08-79 / EX-M08-10 / EX-M08-49: trashing linked Diary keeps Moment intact and redacts the link.
        self.q(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{diary}';")
        after_diary_trash = json.loads(links('a', moment))
        diary_row = next(row for row in after_diary_trash if row['kind'] == 'diary')
        self.assertIsNone(diary_row['id'])
        self.assertIsNone(diary_row['label'])
        self.assertEqual(links('b', moment), '[]')
        self.assertEqual(self.q(f"SELECT count(*) FROM special_moments.moments WHERE id='{moment}';"), '1')
        self.q(f"UPDATE account_platform.resources SET deleted_at=NULL WHERE id='{diary}';")
        for kind, source in dict(task=task, goal=goal, expense=expense).items():
            attach(surprise, kind, source)
            with self.assertRaises(CalledProcessError):
                self.q(f"SELECT * FROM app_internal.m08_picker(repeat('b',64),'{surprise}','{kind}','');")
        self.assertEqual(len(json.loads(links('a', surprise))), 3)
        self.assertNotIn('765432', links('a', surprise))
        self.assertEqual(links('b', surprise), '')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_secret_surprises(repeat('b',64)) WHERE id='{surprise}';"), '0')
        self.q(f"UPDATE special_moments.secret_surprises SET reveal_at=clock_timestamp()-interval '1 minute' WHERE id='{surprise}';")
        self.assertEqual(self.q(f"SELECT state FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');"), 'revealed')
        self.assertEqual(links('b', surprise), '')
        self.assertEqual(self.q(f"""SELECT count(*) FROM account_platform.resource_grants
          WHERE resource_id IN ('{goal}','{expense}','{diary}') AND revoked_at IS NULL;"""), '0')
        ref = next(row['ref'] for row in visible if row['kind']=='trip')
        self.q(f"""SELECT app_internal.m08_change_link(repeat('a',64),'{uuid.uuid4()}','{moment}','trip','{ref}',false);
          SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{moment}');""")
        self.assertEqual(links('a', moment), '')
        self.assertEqual(self.q(f"""SELECT count(*) FROM account_platform.resources
          WHERE id IN ('{trip}','{visit}','{place}','{diary}','{expense}','{goal}') AND deleted_at IS NULL;"""), '6')

    def test_b_love_letters_revisions_open_and_cancel(self):
        letter = str(uuid.uuid4())
        create_cmd = str(uuid.uuid4())
        self.q(f"SELECT app_internal.create_letter(repeat('a',64),'{create_cmd}','{letter}','Draft title','First body');")
        self.q(f"SELECT app_internal.update_letter(repeat('a',64),'{uuid.uuid4()}','{letter}','Final title','Delivered body',1);")
        self.assertEqual(self.q(f"SELECT version FROM special_moments.love_letters WHERE id='{letter}';"), '2')
        with self.assertRaises(CalledProcessError):
            self.q(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
              VALUES ('{uuid.uuid4()}','{letter}','{self.owner}','{self.recipient}','{self.space}','viewer');""")
        self.q(f"""SELECT app_internal.schedule_letter(repeat('a',64),'{uuid.uuid4()}','{letter}',
          '{self.recipient}',clock_timestamp()+interval '1 hour','UTC');""")
        self.assertEqual(self.q("SELECT (app_internal.process_due_letters(repeat('a',64))->>'delivered_count')::int;"), '0')
        self.q(f"UPDATE special_moments.love_letters SET scheduled_at=clock_timestamp()-interval '1 second' WHERE id='{letter}';")
        self.assertEqual(self.q("SELECT (app_internal.process_due_letters(repeat('a',64))->>'delivered_count')::int;"), '1')
        self.assertEqual(self.q("SELECT (app_internal.process_due_letters(repeat('a',64))->>'delivered_count')::int;"), '0')
        self.assertEqual(self.q(f"SELECT state FROM special_moments.love_letters WHERE id='{letter}';"), 'delivered')
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{letter}' AND granted_by='{self.owner}' AND grantee_id='{self.recipient}' AND revoked_at IS NULL;"), '1')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_letters(repeat('b',64)) WHERE id='{letter}' AND body='Delivered body' AND opened_at IS NULL;"), '1')
        self.assertEqual(self.q(f"SELECT opened_at IS NULL FROM app_internal.list_letters(repeat('a',64)) WHERE id='{letter}';"), 't')
        opened = self.q(f"SELECT app_internal.open_letter(repeat('b',64),'{uuid.uuid4()}','{letter}')::text;")
        self.assertIn('Delivered body', opened)
        self.assertEqual(self.q(f"SELECT opened_at IS NOT NULL FROM app_internal.list_letters(repeat('b',64)) WHERE id='{letter}';"), 't')
        self.assertEqual(self.q(f"SELECT opened_at IS NULL FROM app_internal.list_letters(repeat('a',64)) WHERE id='{letter}';"), 't')
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.open_letter(repeat('c',64),'{uuid.uuid4()}','{letter}');")
        with self.assertRaises(CalledProcessError):
            self.q(f"UPDATE special_moments.love_letters SET title='rewrite' WHERE id='{letter}';")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.cancel_letter(repeat('a',64),'{uuid.uuid4()}','{letter}');")

        cancel_letter = str(uuid.uuid4())
        self.q(f"SELECT app_internal.create_letter(repeat('a',64),'{uuid.uuid4()}','{cancel_letter}','Later','Body');")
        self.q(f"""SELECT app_internal.schedule_letter(repeat('a',64),'{uuid.uuid4()}','{cancel_letter}',
          '{self.recipient}',clock_timestamp()+interval '1 hour','UTC');""")
        self.q(f"SELECT app_internal.cancel_letter(repeat('a',64),'{uuid.uuid4()}','{cancel_letter}');")
        self.q(f"UPDATE special_moments.love_letters SET scheduled_at=clock_timestamp()-interval '1 second' WHERE id='{cancel_letter}';")
        self.assertEqual(self.q(f"SELECT state FROM special_moments.love_letters WHERE id='{cancel_letter}';"), 'cancelled')
        self.assertEqual(self.q("SELECT (app_internal.process_due_letters(repeat('a',64))->>'delivered_count')::int;"), '0')
        with self.assertRaises(CalledProcessError):
            self.q(f"UPDATE special_moments.letter_revisions SET body='tampered' WHERE letter_id='{letter}';")

    def test_c_builder_revision_race_and_incomplete_seal(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        import json

        capsule = str(uuid.uuid4())
        def change(actor, revision, op, **data):
            return f"""SELECT app_internal.m08_change_capsule(repeat('{actor}',64),'{uuid.uuid4()}',
              '{capsule}',{revision},'{op}','{json.dumps(data)}');"""

        def confirm(actor, version):
            return f"SELECT app_internal.confirm_capsule(repeat('{actor}',64),'{uuid.uuid4()}','{capsule}',{version});"

        def seal(version):
            return f"SELECT app_internal.m08_seal_verified(repeat('a',64),'{uuid.uuid4()}','{capsule}',true,{version},'[]');"

        def denied(statement):
            with self.assertRaises(CalledProcessError):
                self.q(statement)

        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          'Draft',NULL,NULL,'secret',NULL);""")
        self.assertEqual(self.q(f"""SELECT count(*) FROM special_moments.time_capsules
          WHERE id='{capsule}' AND sealed_at IS NULL AND unlock_at IS NULL AND timezone IS NULL;"""), '1')
        denied(change('b', 1, 'item', position=0, kind='text', text='not invited'))
        denied(change('a', 1, 'item', position=0, kind='video', mediaResourceId=str(uuid.uuid4())))
        self.q(confirm('a', 1))
        denied(seal(1))
        self.q(f"""SELECT app_internal.update_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          'Countdown',clock_timestamp()+interval '3 hours','UTC','countdown',1);""" + confirm('a', 2))
        denied(seal(2))
        self.q(change('a', 2, 'recipients', recipientIds=[self.owner,self.recipient]) + confirm('a', 3))
        denied(seal(3))
        insert = change('a', 3, 'item', position=0, kind='text', text='before')
        self.q(insert + insert)
        self.q(change('a', 4, 'collaborator', collaboratorId=self.recipient) + confirm('a', 5))
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_my_capsules(repeat('b',64)) WHERE id='{capsule}';"), '1')
        self.q(change('b', 5, 'item', position=0, kind='text', text='after'))
        self.assertEqual(self.q(f"SELECT app_internal.read_my_capsule(repeat('a',64),'{capsule}')->'confirmed_by';"), '[]')
        denied(change('a', 5, 'removeItem', position=0))
        denied(confirm('b', 5))
        self.q(confirm('b', 6))
        denied(seal(6))
        self.assertEqual(self.q(f"SELECT count(*) FROM special_moments.time_capsule_snapshots WHERE capsule_id='{capsule}';"), '0')
        self.q(confirm('a', 6))
        start = Barrier(2)
        def compete(statement):
            start.wait(timeout=10)
            try:
                self.q(statement)
                return True
            except CalledProcessError:
                return False

        command = seal(6)
        edit = change('b', 6, 'item', position=0, kind='text', text='last change')
        with ThreadPoolExecutor(max_workers=2) as pool:
            sealed, changed = pool.map(compete, [command, edit])
        self.assertNotEqual(sealed, changed)
        if changed:
            denied(seal(7))
            command = seal(7)
            self.q(confirm('a', 7) + confirm('b', 7) + command)
        self.q(command)
        self.assertEqual(self.q(f"""SELECT manifest->0->>'text' FROM special_moments.time_capsule_snapshots
          WHERE capsule_id='{capsule}';"""), 'last change' if changed else 'after')
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.outbox
          WHERE source_id='{capsule}' AND event_type='capsule.sealed';"""), '1')
        # D17 / AC-M08-52 / EX-M08-34 / BR-M08-63: creator and collaborator cannot read sealed items before unlock.
        self.assertEqual(self.q(f"SELECT app_internal.read_my_capsule(repeat('a',64),'{capsule}')->'items';"), '[]')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.available_time_capsules(repeat('a',64),'{capsule}');"), '0')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.available_time_capsules(repeat('b',64),'{capsule}');"), '0')
        self.assertEqual(self.q(f"SELECT coalesce(app_internal.act_on_time_capsule(repeat('a',64),'{capsule}','open')::text,'denied');"), 'denied')
        self.assertEqual(self.q(f"SELECT app_internal.read_my_capsule(repeat('b',64),'{capsule}') IS NULL;"), 't')
        denied(change('a', 7, 'recipients', recipientIds=[]))
        denied(change('b', 7, 'removeItem', position=0))

    def test_c_layout_and_review_follow_the_exact_revision(self):
        self.addCleanup(self.advance, 0)
        capsule = str(uuid.uuid4())
        def layout(version, args):
            return f"SELECT app_internal.m08_capsule_layout(repeat('a',64),'{uuid.uuid4()}','{capsule}',{version},{args});"

        def review(version, who='a', sign=False):
            signature = f"'{uuid.uuid4()}'" if sign else "NULL"
            return f"SELECT app_internal.m08_review_capsule(repeat('{who}',64),'{capsule}',{version},{signature});"

        def deny(statement):
            with self.assertRaises(CalledProcessError):
                self.q(statement)

        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          'Review',clock_timestamp()+interval '1 hour','UTC','secret',NULL);""")
        deny(review(1))
        self.q(f"""SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          ARRAY['{self.recipient}']::uuid[]);
          SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,'text','First',NULL,NULL);
          SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',9,'text','Second',NULL,NULL);""")
        deny(review(4, 'b'))
        deny(layout(4, 'NULL,0,8'))
        deny(layout(4, "'unknown',NULL,NULL"))
        swap = layout(4, 'NULL,0,9')
        self.q(swap + swap)
        deny(review(4, sign=True))
        self.assertIn('"state": "ready"', self.q(review(5)))
        self.q(review(5, sign=True))
        self.q(layout(5, "'night',NULL,NULL"))
        self.assertIn('"confirmed_by": []', self.q(review(6)))
        self.advance(7200)
        deny(review(6, sign=True))
        self.advance(0)
        self.q(review(6, sign=True) + f"""SELECT app_internal.m08_seal_verified(repeat('a',64),
          '{uuid.uuid4()}','{capsule}',true,6,'[]');""")
        self.assertEqual(self.q(f"""SELECT (snapshot->>'cover')||':'||(manifest->0->>'text')||':'||(manifest->1->>'text')
          FROM special_moments.time_capsule_snapshots WHERE capsule_id='{capsule}'
          AND sha256=encode(sha256(convert_to(snapshot::text,'UTF8')),'hex');"""), 'night:Second:First')
        deny(layout(7, 'NULL,0,9'))
        deny(review(7))
        deny(f"UPDATE special_moments.time_capsules SET cover='paper' WHERE id='{capsule}';")

    def test_c_capsule_builder_seal_per_recipient_open(self):
        self.addCleanup(self.advance, 0)
        capsule = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          'Time capsule',clock_timestamp()+interval '1 hour','UTC','secret',NULL);""")
        self.q(f"""SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,
          'text','Future note',NULL,NULL);""")
        self.q(f"""SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          ARRAY['{self.owner}','{self.recipient}']::uuid[]);""")
        self.q(f"""SELECT app_internal.add_capsule_collaborator(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          '{self.recipient}');""")
        version = self.q(f"SELECT version FROM special_moments.time_capsules WHERE id='{capsule}';")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.seal_time_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',true);")
        self.q(f"""SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',{version});""")
        self.q(f"""SELECT app_internal.confirm_capsule(repeat('b',64),'{uuid.uuid4()}','{capsule}',{version});""")
        self.q(f"SELECT app_internal.seal_time_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',true);")
        self.assertEqual(self.q(f"SELECT state FROM special_moments.time_capsules WHERE id='{capsule}';"), 'sealed')
        self.assertEqual(self.q(f"SELECT count(*) FROM special_moments.time_capsule_snapshots WHERE capsule_id='{capsule}' AND length(sha256)=64 AND manifest->0->>'text'='Future note';"), '1')
        self.assertEqual(self.q(f"SELECT count(*) FROM special_moments.time_capsules WHERE id='{capsule}' AND content IS NULL;"), '1')
        with self.assertRaises(CalledProcessError):
            self.q(f"UPDATE special_moments.time_capsules SET title='rewrite' WHERE id='{capsule}';")
        with self.assertRaises(CalledProcessError):
            self.q(f"UPDATE special_moments.time_capsule_snapshots SET manifest='[]' WHERE capsule_id='{capsule}';")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',1,'text','late',NULL,NULL);")
        # A separate long-window capsule proves pre-unlock denial without racing the clock.
        early = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{early}',
          'Early',clock_timestamp()+interval '4 hours','UTC','secret',NULL);""")
        self.q(f"""SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{early}',0,
          'text','Early note',NULL,NULL);""")
        self.q(f"""SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{early}',
          ARRAY['{self.recipient}']::uuid[]);""")
        early_version = self.q(f"SELECT version FROM special_moments.time_capsules WHERE id='{early}';")
        self.q(f"SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{early}',{early_version});")
        self.q(f"SELECT app_internal.seal_time_capsule(repeat('a',64),'{uuid.uuid4()}','{early}',true);")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.available_time_capsules(repeat('b',64),'{early}');"), '0')
        self.assertEqual(self.q(f"SELECT coalesce(app_internal.act_on_time_capsule(repeat('b',64),'{early}','open')::text,'none');"), 'none')
        self.advance(7200)
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('b',64),'{capsule}');"), 'false')
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('a',64),'{capsule}');"), 'false')
        opened = self.q(f"SELECT app_internal.act_on_time_capsule(repeat('a',64),'{capsule}','open')::text;")
        self.assertIn('Future note', opened)
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('a',64),'{capsule}');"), 'true')
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('b',64),'{capsule}');"), 'false')
        self.q(f"SELECT app_internal.act_on_time_capsule(repeat('b',64),'{capsule}','open');")
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('b',64),'{capsule}');"), 'true')

        self.advance(0)
        legacy = self.q(f"""SELECT app_internal.register_time_capsule(repeat('a',64),'{uuid.uuid4()}',
          '{self.recipient}',NULL,'Legacy','Legacy body',clock_timestamp()+interval '1 hour','UTC');""")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.available_time_capsules(repeat('b',64),'{legacy}');"), '0')
        self.advance(7200)
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('b',64),'{legacy}');"), 'false')
        self.q(f"SELECT app_internal.act_on_time_capsule(repeat('b',64),'{legacy}','open');")
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('b',64),'{legacy}');"), 'true')
        self.q(f"SELECT app_internal.act_on_time_capsule(repeat('a',64),'{legacy}','revoke');")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.available_time_capsules(repeat('b',64),'{legacy}');"), '0')

        self.advance(0)
        late = self.q(f"""SELECT app_internal.register_time_capsule(repeat('a',64),'{uuid.uuid4()}',
          '{self.recipient}',NULL,'Late','Late body',clock_timestamp()+interval '1 hour','UTC');""")
        self.advance(7200)
        self.assertEqual(self.q(f"SELECT coalesce(app_internal.act_on_time_capsule(repeat('a',64),'{late}','cancel')::text,'none');"), 'none')

    def test_d_trash_export_backup(self):
        moment = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',
          'Trash me','Body','2026-04-05',NULL,NULL,'published',true);""")
        trash = self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{moment}');")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('a',64),true) WHERE id='{moment}';"), '0')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.m08_list_trash(repeat('a',64)) WHERE source_id='{moment}';"), '1')
        self.q(f"SELECT app_internal.m08_restore_trash(repeat('a',64),'{uuid.uuid4()}','{trash}');")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('a',64),true) WHERE id='{moment}';"), '1')
        second = self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{moment}');")
        for stale_or_early in (trash, second):
            with self.assertRaises(CalledProcessError):
                self.q(f"SELECT app_internal.m08_purge_trash(repeat('a',64),'{uuid.uuid4()}','{stale_or_early}');")
        self.assertEqual(self.q(f"SELECT state FROM account_platform.trashed_items WHERE id='{second}';"), 'trashed')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('a',64),true) WHERE id='{moment}';"), '0')

        secret_title = 'Secret title ' + uuid.uuid4().hex[:8]
        surprise = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.register_secret_surprise(repeat('a',64),'{uuid.uuid4()}','{surprise}',
          '{self.recipient}',NULL,'{secret_title}','Hidden body',clock_timestamp()+interval '1 day','UTC','secret',NULL);""")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{surprise}');")
        with self.assertRaises(CalledProcessError):
            self.q(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
              VALUES ('{uuid.uuid4()}','{surprise}','{self.owner}','{self.recipient}','{self.space}','viewer');""")
        owner_private = str(uuid.uuid4())
        backup_collection = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{owner_private}',
          'Owner only export','Private text','2026-05-06',NULL,NULL,'published',false);
          SELECT app_internal.create_collection(repeat('a',64),'{uuid.uuid4()}','{backup_collection}',
            'Backup collection','Saved membership',true);
          SELECT app_internal.add_collection_moment(repeat('a',64),'{uuid.uuid4()}','{backup_collection}',
            '{owner_private}');""")
        shared = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{shared}',
          'Shared export','Shared text','2026-05-07',NULL,NULL,'published',true);""")
        delivered = str(uuid.uuid4())
        self.q(f"SELECT app_internal.create_letter(repeat('a',64),'{uuid.uuid4()}','{delivered}','Letter','Delivered text');")
        self.q(f"""SELECT app_internal.schedule_letter(repeat('a',64),'{uuid.uuid4()}','{delivered}',
          '{self.recipient}',clock_timestamp()+interval '1 hour','UTC');""")
        self.q(f"UPDATE special_moments.love_letters SET scheduled_at=clock_timestamp()-interval '1 second' WHERE id='{delivered}';")
        self.q("SELECT app_internal.process_due_letters(repeat('a',64));")
        recipient_private = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_moment(repeat('b',64),'{uuid.uuid4()}','{recipient_private}',
          'Recipient private','Not yours','2026-05-08',NULL,NULL,'published',false);""")
        job = self.q(f"SELECT app_internal.m08_export_create(repeat('b',64),'{uuid.uuid4()}','shared');")
        payload = self.q(f"SELECT (app_internal.m08_read_export(repeat('b',64),'{job}'))::text;")
        self.assertIn('Shared export', payload)
        self.assertNotIn('Owner only export', payload)
        self.assertNotIn('Recipient private', payload)
        self.assertNotIn(secret_title, payload)
        self.assertNotIn('Hidden body', payload)
        self.assertIn('Delivered text', payload)
        self.assertIn('excluded', payload)
        personal = self.q(f"SELECT app_internal.m08_export_create(repeat('a',64),'{uuid.uuid4()}','personal');")
        owner_payload = self.q(f"SELECT (app_internal.m08_read_export(repeat('a',64),'{personal}'))::text;")
        self.assertIn('Owner only export', owner_payload)
        self.assertNotIn('Recipient private', owner_payload)
        self.assertNotIn(secret_title, owner_payload)
        self.assertEqual(self.q(f"SELECT (app_internal.m08_read_export(repeat('a',64),'{job}')) IS NULL;"), 't')

        grant_before = self.q(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{shared}' AND revoked_at IS NULL;")
        self.assertEqual(grant_before, '1')
        snapshot = self.q(f"SELECT app_internal.m08_backup_create(repeat('a',64),'{uuid.uuid4()}','personal');")
        self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{shared}');")
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{shared}' AND revoked_at IS NULL;")
        self.assertEqual(self.q(f"SELECT app_internal.m08_read_export(repeat('b',64),'{job}') IS NULL;"), 't')
        restore_cmd = str(uuid.uuid4())
        result = self.q(f"SELECT app_internal.m08_restore_backup(repeat('a',64),'{restore_cmd}','{snapshot}')::text;")
        self.assertIn('"already_applied": false', result)
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.resources WHERE id='{shared}' AND deleted_at IS NULL;"), '1')
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{shared}' AND revoked_at IS NULL;"), '0')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_moments(repeat('b',64),true) WHERE id='{shared}';"), '0')
        self.assertEqual(self.q(f"""SELECT count(*) FROM special_moments.collection_memberships
          WHERE collection_id='{backup_collection}' AND moment_id='{owner_private}';"""), '1')
        self.assertEqual(self.q(f"SELECT app_internal.m08_read_export(repeat('b',64),'{job}') IS NULL;"), 't')
        replay = self.q(f"SELECT app_internal.m08_restore_backup(repeat('a',64),'{restore_cmd}','{snapshot}')::text;")
        self.assertIn('"already_applied": true', replay)
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m08_restore_backup(repeat('b',64),'{uuid.uuid4()}','{snapshot}');")

        capsule = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          'Retained',clock_timestamp()+interval '1 day','UTC','secret',NULL);""")
        self.q(f"""SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,'text','Item',NULL,NULL);""")
        self.q(f"""SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          ARRAY['{self.recipient}']::uuid[]);""")
        version = self.q(f"SELECT version FROM special_moments.time_capsules WHERE id='{capsule}';")
        self.q(f"SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',{version});")
        self.q(f"SELECT app_internal.seal_time_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',true);")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{capsule}');")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{delivered}');")

    def test_b_mailbox_followup_clock_and_private_archive(self):
        from m08_delivery_worker import tick
        self.addCleanup(self.advance, 0)
        original, correction, other = uuid.uuid4(), uuid.uuid4(), uuid.uuid4()
        date = self.q(f"""SELECT app_internal.register_anniversary(repeat('a',64),'{uuid.uuid4()}',
          'Only A','relationship','2024-03-01','UTC',true,'feb_28','elapsed');""")
        count = self.q("SELECT count(*) FROM couple_calendar.anniversaries;")
        def compose_draft(actor, item, prior='NULL', link='NULL'):
            return f"""SELECT app_internal.m08_compose(repeat('{actor}',64),'{uuid.uuid4()}','{item}',
              'Draft','Body of {item}',{prior},{link});"""
        self.q(compose_draft('a', original, link=f"'{date}'"))
        with self.assertRaises(CalledProcessError):
            self.q(compose_draft('b', other, link=f"'{date}'"))
        with self.assertRaises(CalledProcessError):
            self.q(compose_draft('a', correction, prior=f"'{original}'"))
        self.q(f"""SELECT app_internal.m08_letter_action(repeat('a',64),'{uuid.uuid4()}',
            '{original}','send','{self.recipient}',1);""")
        with self.assertRaises(CalledProcessError):
            self.q(compose_draft('b', other, prior=f"'{original}'"))
        def mailbox(actor, item, expr):
            return self.q(f"SELECT {expr} FROM app_internal.m08_mailbox(repeat('{actor}',64)) WHERE id='{item}';")
        self.assertEqual(mailbox('b', original, 'body IS NULL AND opened_at IS NULL AND anniversary_id IS NULL'), 't')
        self.assertEqual(mailbox('a', original, 'anniversary_id'), date)
        self.assertEqual(self.q("SELECT count(*) FROM couple_calendar.anniversaries;"), count)
        self.q(f"""SELECT app_internal.open_letter(repeat('b',64),'{uuid.uuid4()}','{original}');
          SELECT app_internal.m08_letter_action(repeat('b',64),'{uuid.uuid4()}','{original}','archive',NULL,3);""")
        self.assertEqual(mailbox('b', original, 'opened_at IS NOT NULL AND archived_at IS NOT NULL'), 't')
        self.assertEqual(mailbox('a', original, 'opened_at IS NULL AND archived_at IS NULL'), 't')
        follow = compose_draft('a', correction, prior=f"'{original}'")
        self.assertEqual(self.q(follow), self.q(follow))
        self.q(compose_draft('b', other))
        instant = self.q("SELECT clock_timestamp()+interval '1 hour';")
        def schedule(actor, item, recipient, version):
            return f"""SELECT app_internal.m08_schedule_letter(repeat('{actor}',64),'{uuid.uuid4()}','{item}',
              '{recipient}','{instant}','Asia/Ho_Chi_Minh',{version});"""
        with self.assertRaises(CalledProcessError):
            self.q(schedule('a', correction, self.recipient, 2))
        request = schedule('a', correction, self.recipient, 1)
        self.q(request)
        self.q(schedule('b', other, self.owner, 1))
        self.assertEqual(mailbox('b', correction, 'count(*)'), '0')
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.open_letter(repeat('b',64),'{uuid.uuid4()}','{correction}');")
        self.advance(7200)
        self.assertEqual(tick(self.database)[0], 2)
        self.assertEqual(self.q(request), str(correction))
        self.assertEqual(tick(self.database)[0], 0)
        self.assertEqual(mailbox('b', correction, 'previous_id'), str(original))
        self.assertEqual(mailbox('a', other, 'timezone'), 'Asia/Ho_Chi_Minh')
        self.assertEqual(mailbox('a', original, 'body'), f'Body of {original}')
        self.assertEqual(mailbox('b', correction, 'opened_at IS NULL'), 't')

    def test_b_rollback_delivery_then_retry(self):
        # Inject a failure after the state transition, before the first grant.
        assert self.database.startswith('ourspace_m08ws_')
        item = uuid.uuid4()
        self.q(f"""SELECT app_internal.m08_compose(repeat('a',64),'{uuid.uuid4()}','{item}',
            'Retry','Never partially delivered',NULL,NULL);
          ALTER TABLE special_moments.letter_recipient_state ADD CONSTRAINT test_failure
            CHECK(letter_id<>'{item}');""")
        try:
            send = f"""SELECT app_internal.m08_letter_action(repeat('a',64),'{uuid.uuid4()}',
                '{item}','send','{self.recipient}',1);"""
            self.assertIn('"state": "failed"', self.q(send))
            self.assertIn('"state": "failed"', self.q(send))
            self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.m08_mailbox(repeat('b',64))
              WHERE id='{item}';"""), '0')
            self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.outbox
              WHERE source_id='{item}' AND event_type='letter.delivered';"""), '0')
        finally:
            self.q("ALTER TABLE special_moments.letter_recipient_state DROP CONSTRAINT test_failure;")
        retry = f"""SELECT app_internal.m08_letter_action(repeat('a',64),'{uuid.uuid4()}',
          '{item}','retry',NULL,2);"""
        self.assertIn('"state": "delivered"', self.q(retry))
        self.assertIn('"replay": true', self.q(retry))
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.outbox
          WHERE source_id='{item}' AND event_type='letter.delivered';"""), '1')

    def test_b_unschedule_is_versioned_and_obsoletes_old_job(self):
        from m08_delivery_worker import tick
        self.addCleanup(self.advance, 0)
        item = uuid.uuid4()
        self.q(f"""SELECT app_internal.m08_compose(repeat('a',64),'{uuid.uuid4()}','{item}',
              'Original','Version one',NULL,NULL);
            SELECT app_internal.m08_schedule_letter(repeat('a',64),'{uuid.uuid4()}','{item}',
              '{self.recipient}',clock_timestamp()+interval '1 hour','UTC',1);""")
        def request(actor, version):
            return f"""SELECT app_internal.m08_letter_action(repeat('{actor}',64),'{uuid.uuid4()}',
              '{item}','unschedule',NULL,{version});"""
        for actor, version in [('b', 2), ('a', 1)]:
            with self.assertRaises(CalledProcessError):
                self.q(request(actor, version))
        change = request('a', 2)
        self.assertIn('"state": "draft"', self.q(change))
        self.assertIn('"replay": true', self.q(change))
        self.q(f"""SELECT app_internal.update_letter(repeat('a',64),'{uuid.uuid4()}','{item}','New','Version two',3);
            SELECT app_internal.m08_schedule_letter(repeat('a',64),'{uuid.uuid4()}','{item}',
              '{self.recipient}',clock_timestamp()+interval '3 hours','UTC',4);""")
        self.advance(7200)
        self.assertEqual(tick(self.database)[0], 0)
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.m08_mailbox(repeat('b',64)) WHERE id='{item}';"), '0')
        self.advance(14400)
        self.assertEqual(tick(self.database)[0], 1)
        self.assertEqual(self.q(f"""SELECT app_internal.open_letter(repeat('b',64),'{uuid.uuid4()}',
          '{item}')->>'body';"""), 'Version two')
        with self.assertRaises(CalledProcessError):
            self.q(request('a', 6))

    def test_e_letter_worker_offline_replay_and_races(self):
        from concurrent.futures import ThreadPoolExecutor
        from m08_delivery_worker import tick

        def draft(body='Offline delivery'):
            obj = uuid.uuid4()
            self.q(f"SELECT app_internal.create_letter(repeat('a',64),'{uuid.uuid4()}','{obj}','Test','{body}');")
            return obj

        def schedule(obj):
            self.q(f"""SELECT app_internal.schedule_letter(repeat('a',64),'{uuid.uuid4()}','{obj}',
              '{self.recipient}',clock_timestamp()+interval '1 hour','UTC');""")

        with self.assertRaises(CalledProcessError):
            schedule(draft('  '))
        immediate = draft()
        send = f"""SELECT app_internal.m08_letter_action(repeat('a',64),'{uuid.uuid4()}','{immediate}',
          'send','{self.recipient}',1);"""
        with ThreadPoolExecutor(max_workers=2) as pool:
            for result in pool.map(self.q, [send, send]):
                self.assertIn('"state": "delivered"', result)
        self.assertEqual(self.q(f"""SELECT count(*) FROM special_moments.letter_recipient_state
          WHERE letter_id='{immediate}' AND opened_at IS NULL;"""), '1')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{immediate}' AND action='letter.deliver';"), '1')
        self.q(f"SELECT app_internal.m08_letter_action(repeat('b',64),'{uuid.uuid4()}','{immediate}','archive',NULL,3);")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_letters(repeat('b',64)) WHERE id='{immediate}';"), '0')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_letters(repeat('a',64)) WHERE id='{immediate}';"), '1')

        scheduled = draft()
        self.q(f"""INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
          VALUES ('{uuid.uuid4()}','{self.owner}',repeat('f',64),clock_timestamp()+interval '2 hours');""")
        self.q(f"""SELECT app_internal.schedule_letter(repeat('f',64),'{uuid.uuid4()}','{scheduled}',
          '{self.recipient}',clock_timestamp()+interval '1 hour','UTC');""")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.list_letters(repeat('b',64)) WHERE id='{scheduled}';"), '0')
        self.addCleanup(self.advance, 0)
        self.advance(7200)
        # The session that created the schedule no longer exists for the worker.
        self.q("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=repeat('f',64);")
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(tick, [self.database, self.database]))
        self.assertEqual(sum(count for count, _ in results), 1)
        self.assertEqual(tick(self.database)[0], 0)
        self.assertEqual(self.q(f"""SELECT count(*) FROM account_platform.notifications
          WHERE source_id='{scheduled}' AND recipient_id='{self.recipient}';"""), '1')
        self.assertEqual(self.q(f"""SELECT link_href FROM account_platform.notifications
          WHERE source_id='{scheduled}' AND recipient_id='{self.recipient}';"""), '/special-moments/letters/' + str(scheduled))
        self.q(f"UPDATE app_internal.outbox SET completed_at=NULL WHERE source_id='{scheduled}' AND event_type='letter.delivered';")
        self.assertEqual(tick(self.database), (0, 0))
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{scheduled}';"), '1')
        open_command = f"SELECT app_internal.open_letter(repeat('b',64),'{uuid.uuid4()}','{scheduled}');"
        self.assertIn('Offline delivery', self.q(open_command))
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{scheduled}';")
        with self.assertRaises(CalledProcessError):
            self.q(open_command)
        self.advance(0)
        race = draft()
        schedule(race)
        self.advance(7200)
        with ThreadPoolExecutor(max_workers=2) as pool:
            delivery = pool.submit(tick, self.database)
            cancel = pool.submit(self.q, f"SELECT app_internal.cancel_letter(repeat('a',64),'{uuid.uuid4()}','{race}');")
            try:
                cancel.result()
                expected = 'cancelled'
            except CalledProcessError:
                expected = 'delivered'
            delivery.result()
        self.assertEqual(self.q(f"SELECT state FROM special_moments.love_letters WHERE id='{race}';"), expected)
        self.assertEqual(self.q(f"SELECT count(*) FROM special_moments.letter_recipient_state WHERE letter_id='{race}';"),
                         '1' if expected == 'delivered' else '0')

    def test_f_capsule_due_boundary_notices_and_races(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        from m08_delivery_worker import tick

        self.addCleanup(self.advance, 0)
        due = self.q("SELECT (clock_timestamp()+interval '8 hours')::text;")
        def at(offset):
            assert self.database.startswith('ourspace_m08ws_')
            self.q(f"""CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
              LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
                SELECT '{due}'::timestamptz + interval '{offset} microseconds'
              $$;""")

        def legacy():
            return self.q(f"""SELECT app_internal.register_time_capsule(repeat('a',64),'{uuid.uuid4()}',
              '{self.recipient}',NULL,'Hidden title','Only at due','{due}','UTC');""")

        def act(target, op):
            token = 'b' if op == 'open' else 'a'
            return f"SELECT coalesce(app_internal.act_on_time_capsule(repeat('{token}',64),'{target}','{op}')::text,'denied');"

        def compete(left, right):
            barrier = Barrier(2)
            def run(statement):
                barrier.wait(timeout=10)
                return self.q(statement)
            with ThreadPoolExecutor(max_workers=2) as pool:
                return list(pool.map(run, [left, right]))

        def available(target):
            return self.q(f"SELECT count(*) FROM app_internal.available_time_capsules(repeat('b',64),'{target}');")

        def messages(target):
            return self.q(f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{target}';")

        # Both recipients, no legacy content. Failure to enqueue rolls back Seal itself.
        capsule = uuid.uuid4()
        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          'Hidden title','{due}','UTC','countdown',NULL);
          SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
          ARRAY['{self.owner}','{self.recipient}']::uuid[]);
          SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,'text','Only at due',NULL,NULL);
          SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',3);""")
        seal = f"SELECT app_internal.m08_seal_verified(repeat('a',64),'{uuid.uuid4()}','{capsule}',true,3,'[]');"
        with self.assertRaises(CalledProcessError):
            self.q(f"""BEGIN;
              ALTER TABLE app_internal.outbox ADD CONSTRAINT reject_schedule
                CHECK(source_id<>'{capsule}' OR event_type<>'capsule.due') NOT VALID;
              {seal} COMMIT;""")
        self.assertEqual(self.q(f"""SELECT state FROM special_moments.time_capsules
          WHERE id='{capsule}' AND NOT EXISTS (SELECT FROM special_moments.time_capsule_snapshots
          WHERE capsule_id='{capsule}');"""), 'draft')
        self.q(seal + seal)
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.outbox WHERE source_id='{capsule}'
          AND source_revision=4 AND event_type='capsule.due' AND available_at='{due}';"""), '1')
        cancelled, racing, revoked = legacy(), legacy(), legacy()
        at(-1)
        self.assertEqual(available(capsule), '0')
        self.assertEqual(self.q(act(capsule, 'open')), 'denied')
        self.assertIn('"cancelled": true', self.q(act(cancelled, 'cancel')))
        tick(self.database)
        self.assertEqual(messages(capsule), '0')
        at(0)
        self.assertEqual(available(capsule), '1')
        self.assertEqual(available(cancelled), '0')
        self.assertEqual(self.q(act(cancelled, 'open')), 'denied')
        cancelled_result, opened = compete(act(racing, 'cancel'), act(racing, 'open'))
        self.assertEqual(cancelled_result, 'denied')
        self.assertIn('Only at due', opened)
        revoked_result, opened = compete(act(revoked, 'revoke'), act(revoked, 'open'))
        self.assertIn('"revoked": true', revoked_result)
        self.assertEqual(self.q(f"SELECT (opened_at IS NULL)::int FROM special_moments.time_capsules WHERE id='{revoked}';"),
                         '1' if opened == 'denied' else '0')
        self.assertEqual(self.q(act(revoked, 'open')), 'denied')
        self.q(f"""ALTER TABLE account_platform.notifications ADD CONSTRAINT reject_notice
          CHECK(source_id<>'{capsule}') NOT VALID;""")
        try:
            tick(self.database)
            self.assertEqual(messages(capsule), '0')
            self.assertEqual(available(capsule), '1')
            self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.outbox WHERE source_id='{capsule}'
              AND event_type='capsule.due' AND attempts=1 AND completed_at IS NULL;"""), '1')
        finally:
            self.q("ALTER TABLE account_platform.notifications DROP CONSTRAINT reject_notice;")
        at(60000000)
        unread = "SELECT app_internal.unread_notification_count(repeat('b',64));"
        before = int(self.q(unread))
        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(tick, [self.database, self.database]))
        self.assertEqual(messages(capsule), '2')
        for item in (cancelled, racing, revoked):
            self.assertEqual(messages(item), '0')
        self.assertEqual(int(self.q(unread)), before + 1)
        for token in ('a', 'b'):
            notice = self.q(f"""SELECT row_to_json(n)::text FROM app_internal.read_notifications(repeat('{token}',64)) n
              WHERE n.source_id='{capsule}';""")
            self.assertIn('/special-moments/capsules/'+str(capsule), notice)
            self.assertNotIn('Hidden title', notice)
            self.assertNotIn('Only at due', notice)
            self.assertEqual(self.q(f"SELECT opened FROM app_internal.available_time_capsules(repeat('{token}',64),'{capsule}');"), 'f')
            self.assertEqual(self.q(f"SELECT app_internal.can_read_resource(repeat('{token}',64),'{capsule}');"), 'f')
        self.q(f"""UPDATE app_internal.outbox SET completed_at=NULL
          WHERE source_id='{capsule}' AND event_type='capsule.due';""")
        self.assertEqual(self.q("SELECT app_internal.m08_capsule_notices();"), '0')
        self.assertEqual(messages(capsule), '2')
        self.assertIn('"revoked": true', self.q(act(capsule, 'revoke')))
        self.assertEqual(int(self.q(unread)), before)
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.read_notifications(repeat('b',64))
          WHERE source_id='{capsule}';"""), '0')

    def test_i_center_restore_retention_and_cancelled_capsule(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        self.addCleanup(self.advance, 0)
        moment = uuid.uuid4()
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{moment}',
          'Shared before trash','Body','2026-04-05',NULL,NULL,'published',true);""")

        def trash(target):
            return self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{target}');")
        def transition(item, action, token='a'):
            return self.q(f"SELECT app_internal.{action}(repeat('{token}',64),'{uuid.uuid4()}','{item}');")
        item = trash(moment)
        self.assertEqual(self.q(f"""SELECT expires_at>=trashed_at+interval '720 hours'
          FROM account_platform.trashed_items WHERE id='{item}';"""), 't')
        for name in ('purge_trashed_item','m08_purge_trash'):
            with self.assertRaises(CalledProcessError):
                transition(item, name)
        with self.assertRaises(CalledProcessError):
            transition(item, 'restore_trashed_item', 'b')
        self.assertEqual(transition(item, 'restore_trashed_item'), item)
        self.assertEqual(self.q(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{moment}';"), 't')
        self.assertEqual(self.q(f"SELECT app_internal.can_read_resource(repeat('b',64),'{moment}');"), 'f')
        with self.assertRaises(CalledProcessError):
            transition(item, 'purge_trashed_item')
        expired = trash(moment)
        self.q(f"""UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days',
          expires_at=now()-interval '2 days' WHERE id='{expired}';""")
        for name in ('restore_trashed_item','m08_restore_trash'):
            with self.assertRaises(CalledProcessError):
                transition(expired, name)
        self.assertEqual(transition(expired, 'purge_trashed_item'), expired)
        self.assertEqual(self.q(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{moment}';"), 't')

        capsule = uuid.uuid4()
        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
            'Kept sealed',clock_timestamp()+interval '1 hour','UTC','secret',NULL);
          SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,
            'text','Never disclosed',NULL,NULL);
          SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
            ARRAY['{self.recipient}']::uuid[]);
          SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',3);
          SELECT app_internal.m08_seal_verified(repeat('a',64),'{uuid.uuid4()}','{capsule}',true,3,'[]');""")
        with self.assertRaises(CalledProcessError):
            trash(capsule)
        self.assertIn('"cancelled": true', self.q(f"""SELECT app_internal.m08_checked_capsule(
            repeat('a',64),'{capsule}','cancel',NULL);"""))
        def evidence():
            return self.q(f"""SELECT to_jsonb(s),to_jsonb(c),to_jsonb(r) FROM special_moments.time_capsules c
              JOIN special_moments.time_capsule_snapshots s ON c.id=s.capsule_id
              JOIN special_moments.time_capsule_recipients r ON r.capsule_id=c.id
              WHERE c.id='{capsule}' AND c.cancelled_at IS NOT NULL AND r.opened_at IS NULL;""")
        before = evidence()
        self.assertTrue(before)
        deleted = trash(capsule)
        self.advance(7200)
        barrier = Barrier(2)
        def run(name):
            barrier.wait(timeout=10)
            try:
                return transition(deleted, name)
            except CalledProcessError:
                return 'denied'
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(run, ['restore_trashed_item','m08_restore_trash']))
        self.assertCountEqual(results, [deleted,'denied'])
        self.assertEqual(self.q(f"SELECT deleted_at IS NULL FROM account_platform.resources WHERE id='{capsule}';"), 't')
        self.q("SELECT app_internal.m08_capsule_notices();")
        self.assertEqual(evidence(), before)
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{capsule}';"), '0')
        self.assertEqual(self.q(f"""SELECT app_internal.m08_open_plan(repeat('b',64),'{capsule}') IS NULL;"""), 't')

    def test_j_backup_scope_and_retained_identity(self):
        import json
        self.addCleanup(self.advance, 0)
        private, shared, removed = [uuid.uuid4() for _ in range(3)]
        for target in (private, shared, removed):
            self.q(f"""SELECT app_internal.create_moment(repeat('a',64),'{uuid.uuid4()}','{target}',
              'Should not be copied','Sensitive body','2026-05-07',NULL,NULL,'published',{target == shared});""")
        def trash(target):
            return self.q(f"SELECT app_internal.m08_trash_resource(repeat('a',64),'{uuid.uuid4()}','{target}');")
        def restore(point, cmd):
            return json.loads(self.q(f"SELECT app_internal.m08_restore_backup(repeat('a',64),'{cmd}','{point}');"))
        def checkpoint(scope):
            cmd = uuid.uuid4()
            stmt = f"SELECT app_internal.m08_backup_create(repeat('a',64),'{cmd}','{scope}');"
            point = self.q(stmt)
            self.assertEqual(point, self.q(stmt))
            raw = self.q(f"SELECT payload FROM special_moments.backup_snapshots WHERE id='{point}';")
            for field in ('Should not be copied','Sensitive body','Never disclosed','Kept sealed',str(removed)):
                self.assertNotIn(field,raw)
            return point, json.loads(raw)['items']
        trash(removed)
        capsule = uuid.uuid4()
        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
            'Kept sealed',clock_timestamp()+interval '1 hour','UTC','secret',NULL);
          SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,
            'text','Never disclosed',NULL,NULL);
          SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
            ARRAY['{self.recipient}']::uuid[]);
          SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',3);
          SELECT app_internal.m08_seal_verified(repeat('a',64),'{uuid.uuid4()}','{capsule}',true,3,'[]');""")
        full, entries = checkpoint('personal')
        subset, own_shared = checkpoint('shared')
        self.assertIn(str(shared), own_shared)
        self.assertNotIn(str(private), own_shared)
        self.assertNotIn(str(capsule), own_shared)
        self.assertIn(str(private), entries)
        meta = entries[str(capsule)]
        # Seal advances draft revision 3 to immutable revision 4.
        self.assertEqual(meta['sealed_version'], 4)
        self.assertEqual(self.q(f"""SELECT sealed_version={meta['sealed_version']}
          AND original_unlock_at='{meta['original_unlock_at']}'::timestamptz
          AND manifest=snapshot->'items' FROM special_moments.time_capsule_snapshots
          WHERE capsule_id='{capsule}';"""), 't')
        self.assertEqual(meta['recipients'], [dict(id=self.recipient, opened_at=None, archived_at=None)])
        self.assertEqual(meta['sha256'], self.q(f"SELECT sha256 FROM special_moments.time_capsule_snapshots WHERE capsule_id='{capsule}';"))
        self.assertIn('"cancelled": true',self.q(f"SELECT app_internal.m08_checked_capsule(repeat('a',64),'{capsule}','cancel',NULL);"))
        private_item = trash(private)
        trash(shared)
        trash(capsule)
        self.advance(7200)
        self.assertEqual(restore(subset, uuid.uuid4())['total'], 1)
        self.assertEqual(self.q(f"SELECT app_internal.can_read_resource(repeat('b',64),'{shared}');"),'f')
        self.assertEqual(self.q(f"SELECT state FROM account_platform.trashed_items WHERE id='{private_item}';"),'trashed')
        cmd = uuid.uuid4()
        self.assertEqual(restore(full,cmd)['total'], 2)
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.resources WHERE id='{removed}' AND deleted_at IS NOT NULL;"),'1')
        self.assertEqual(self.q(f"SELECT app_internal.m08_open_plan(repeat('b',64),'{capsule}') IS NULL;"),'t')
        self.assertEqual(self.q(f"SELECT cancelled_at IS NOT NULL FROM special_moments.time_capsules WHERE id='{capsule}';"),'t')
        another = trash(private)
        self.assertTrue(restore(full,cmd)['already_applied'])
        self.assertEqual(self.q(f"SELECT state FROM account_platform.trashed_items WHERE id='{another}';"), 'trashed')
        self.assertEqual(restore(full,uuid.uuid4())['total'],1)
        self.assertEqual(restore(full,uuid.uuid4())['total'],0)
        legacy = self.q(f"""INSERT INTO special_moments.backup_snapshots(account_id,scope,payload)
          VALUES ('{self.owner}','shared',jsonb_build_object('schema','m08.backup.v1','moments',
          jsonb_build_array(jsonb_build_object('id','{private}')))) RETURNING id;""").splitlines()[0]
        last = trash(private)
        with self.assertRaises(CalledProcessError):
            restore(legacy, uuid.uuid4())
        # Simulate elapsed retention without sleeping, preserving trash order.
        self.q(f"""UPDATE special_moments.backup_snapshots SET created_at=now()-interval '40 days' WHERE id='{full}';
          UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days',
          expires_at=now()-interval '2 days' WHERE id='{last}';""")
        expired = restore(full,uuid.uuid4())
        self.assertEqual((expired['total'],expired['unavailable']),(0,1))
        self.assertEqual(self.q(f"SELECT state FROM account_platform.trashed_items WHERE id='{last}';"), 'trashed')

    def test_k_private_deletion_intake_is_not_cancellation(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        import json
        media = self.q(f"""SELECT app_internal.register_media(repeat('a',64),'{uuid.uuid4()}','Private request fixture',
          'image/png','media','{uuid.uuid4()}',24,repeat('4',64));""")
        self.q(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES(gen_random_uuid(),'{media}','{self.owner}','{self.recipient}','{self.space}','viewer');""")
        def submit(token,cmd,source,confirmed=True):
            return self.q(f"SELECT app_internal.m08_request_deletion(repeat('{token}',64),'{cmd}',{source},{confirmed});")
        def status(token):
            return json.loads(self.q(f"""SELECT coalesce(jsonb_agg(x),'[]') FROM
              app_internal.m08_deletion_status(repeat('{token}',64)) x;"""))
        ref = f"'{media}'"
        self.assertEqual(self.q(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');"),'t')
        for token,count in [('a',1),('b',0),('c',0)]:
            self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.m08_deletion_media(
              repeat('{token}',64),'Private request fixture') WHERE id='{media}';"""),str(count))
        for token in ('b','c'):
            with self.assertRaises(CalledProcessError):
                submit(token,uuid.uuid4(),ref)
        with self.assertRaises(CalledProcessError):
            submit('a',uuid.uuid4(),ref,False)
        barrier = Barrier(2)
        def concurrent(cmd):
            barrier.wait(timeout=10)
            return submit('a',cmd,ref)
        first,other = uuid.uuid4(),uuid.uuid4()
        with ThreadPoolExecutor(max_workers=2) as pool:
            tickets=list(pool.map(concurrent,[first,other]))
        self.assertEqual(tickets[0],tickets[1])
        self.assertEqual(submit('a',first,ref),tickets[0])
        with self.assertRaises(CalledProcessError):
            submit('a',first,'NULL')
        self.assertEqual(len(status('a')),1)
        self.assertEqual(status('b'),[])
        self.assertNotIn(media,str(status('a')))
        self.assertEqual(status('a')[0]['state'],'requested')
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.audit_events
          WHERE command_id='{first}' AND resource_id='{tickets[0]}' AND action='deletion.request';"""),'1')
        self.assertEqual(self.q(f"SELECT app_internal.can_read_resource(repeat('b',64),'{media}');"),'t')
        personal=submit('b',uuid.uuid4(),'NULL')
        self.assertEqual(status('b')[0]['id'],personal)
        self.assertEqual(status('c'),[])
        with self.assertRaises(CalledProcessError):
            self.q(f"UPDATE special_moments.deletion_requests SET state='completed' WHERE id='{personal}';")
        # Only the disposable database owner exercises review transitions.
        self.q(f"""BEGIN;
          UPDATE special_moments.deletion_requests SET state='under_review' WHERE id='{personal}';
          UPDATE special_moments.deletion_requests SET state='partially_approved' WHERE id='{personal}';
          UPDATE special_moments.deletion_requests SET state='processing' WHERE id='{personal}';
          UPDATE special_moments.deletion_requests SET state='failed' WHERE id='{personal}';
          ROLLBACK;""")
        self.assertEqual(status('b')[0]['state'],'requested')

    def test_h_inbox_metadata_and_personal_archive(self):
        import json
        self.addCleanup(self.advance, 0)
        due = self.q("SELECT (clock_timestamp()+interval '45 days')::text;")
        cap = uuid.uuid4()
        def gates(target):
            return self.q(f"""SELECT app_internal.m08_interaction_source_visible(repeat('a',64),'{target}'),
                app_internal.m08_interaction_source_visible(repeat('b',64),'{target}'),
                app_internal.m08_interaction_source_visible(repeat('c',64),'{target}');""")
        def inbox(token):
            return json.loads(self.q(f"""SELECT coalesce(jsonb_agg(card),'[]') FROM
                app_internal.m08_capsule_inbox(repeat('{token}',64)) card;"""))
        def card(token, target):
            return next((x for x in inbox(token) if x.get('id') == str(target)), None)
        def archive(token, target):
            return self.q(f"SELECT app_internal.m08_archive_capsule(repeat('{token}',64),'{uuid.uuid4()}','{target}');")
        def open_one(token, target):
            return self.q(f"SELECT app_internal.m08_checked_capsule(repeat('{token}',64),'{target}','open','[]')->>'opened';")

        # Compare the entire projection, including existing countdown seconds.
        assert self.database.startswith('ourspace_m08ws_')
        self.q(f"""CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
          LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
            SELECT '{due}'::timestamptz - interval '45 days'
          $$;""")
        before = inbox('b')
        secret = self.q(f"""SELECT app_internal.register_time_capsule(repeat('a',64),'{uuid.uuid4()}',
          '{self.recipient}',NULL,'No leak','No leak','{due}','UTC');""")
        self.assertEqual(inbox('b'), before)
        self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{cap}',
          'No leak','{due}','UTC','countdown',NULL);
          SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{cap}',
            ARRAY['{self.owner}','{self.recipient}']::uuid[]);
          SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{cap}',0,'text','No leak',NULL,NULL);
          SELECT app_internal.confirm_capsule(repeat('a',64),'{uuid.uuid4()}','{cap}',3);
          SELECT app_internal.m08_seal_verified(repeat('a',64),'{uuid.uuid4()}','{cap}',true,3,'[]');""")
        locked = inbox('b')
        self.assertEqual(len(locked), len(before)+1)
        self.assertEqual(set(locked[-1]), {'unlock_at', 'seconds', 'status'})
        self.assertEqual(locked[-1]['status'], 'countdown')
        self.assertGreater(locked[-1]['seconds'], 0)
        self.assertEqual(inbox('c'), [])
        self.assertEqual(archive('b', cap), 'f')
        self.assertEqual(gates(cap),'f|f|f')
        self.advance(46*86400)
        self.assertEqual(gates(cap),'f|f|f')
        for token in ('a','b'):
            self.assertEqual(card(token, cap)['status'], 'available')
            self.assertNotIn('title', card(token, cap))
        self.assertEqual(archive('b', cap), 'f')
        self.assertEqual(open_one('b', cap), 'true')
        self.assertEqual(gates(cap),'f|t|f')
        self.assertEqual(card('b', cap)['status'], 'opened')
        frozen = self.q(f"""BEGIN;
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{self.space}','{self.owner}');
          SELECT app_internal.m08_interaction_source_visible(repeat('b',64),'{cap}');
          ROLLBACK;""")
        self.assertEqual(frozen,'f')
        self.assertEqual(archive('b', cap), 't')
        self.assertEqual(archive('b', cap), 't')
        self.assertEqual(card('b', cap)['status'], 'archived')
        self.assertEqual(card('a', cap)['status'], 'available')
        self.assertEqual(archive('c', cap), 'f')
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.audit_events
          WHERE resource_id='{cap}' AND action='capsule.archive';"""), '1')
        self.assertEqual(open_one('b', secret), 'true')
        self.assertEqual(archive('b', secret), 't')
        def create_export(token):
            return self.q(f"SELECT app_internal.m08_export_create(repeat('{token}',64),'{uuid.uuid4()}','shared');")

        job = create_export('b')
        self.assertEqual(self.q(f"""SELECT count(*) FROM jsonb_array_elements(
          app_internal.m08_read_export(repeat('b',64),'{job}')->'capsules') x
          WHERE x->>'id' IN ('{secret}','{cap}');"""), '2')
        self.assertEqual(self.q(f"""SELECT count(*) FROM jsonb_array_elements(
          app_internal.m08_read_export(repeat('a',64),'{create_export('a')}')->'capsules') x
          WHERE x->>'id' IN ('{secret}','{cap}');"""), '0')
        self.assertEqual(self.q(f"""SELECT position('No leak' IN payload::text)=0 FROM
          special_moments.export_requests WHERE job_id='{job}';"""), 't')
        events = json.loads(self.q("""SELECT jsonb_agg(row_to_json(e))
          FROM app_internal.m08_personal_history(repeat('b',64)) e;"""))
        self.assertTrue(any(e['action'] == 'capsule.open' for e in events))
        self.assertTrue(all(set(e) == {'action','recorded_at'} for e in events))
        self.assertEqual(self.q("SELECT count(*) FROM app_internal.m08_personal_history(repeat('c',64));"), '0')
        self.assertEqual(card('b', secret)['status'], 'archived')
        self.assertEqual(self.q(f"SELECT version FROM special_moments.time_capsules WHERE id='{secret}';"), '1')
        for target in (cap, secret):
            self.q(f"SELECT app_internal.act_on_time_capsule(repeat('a',64),'{target}','revoke');")
            self.assertEqual(gates(target),'f|f|f')
            self.assertIsNone(card('b', target))
            self.assertEqual(archive('b', target), 'f')
            self.assertEqual(self.q(f"""SELECT app_internal.m08_read_export(
              repeat('b',64),'{job}') IS NULL;"""), 't')

    def test_l_source_visibility_before_counts_without_opening(self):
        self.addCleanup(self.advance,0)
        moment,milestone,letter,surprise=[uuid.uuid4() for _ in range(4)]
        self.q(f"""SELECT app_internal.create_moment(repeat('a',64),gen_random_uuid(),'{moment}',
            'Shared','Body','2026-04-06',NULL,NULL,'published',true);
          SELECT app_internal.create_milestone(repeat('a',64),gen_random_uuid(),'{milestone}',
            'Shared date','Body','2026-04-06',NULL,true);
          SELECT app_internal.create_letter(repeat('a',64),gen_random_uuid(),'{letter}','Title','Body');
          SELECT app_internal.schedule_letter(repeat('a',64),gen_random_uuid(),'{letter}',
            '{self.recipient}',clock_timestamp()+interval '1 hour','UTC');
          SELECT app_internal.m08_plan_surprise(repeat('a',64),gen_random_uuid(),'{surprise}',0,
            'scheduled','Hidden','Hidden','Owner only','{self.recipient}',NULL,
            clock_timestamp()+interval '1 hour','UTC','secret',NULL);""")
        def visible(token):
            return self.q(f"""SELECT count(*) FROM unnest(ARRAY['{moment}','{milestone}','{letter}',
                '{surprise}',NULL,gen_random_uuid()]::uuid[]) target
              WHERE app_internal.m08_interaction_source_visible(repeat('{token}',64),target);""")
        self.assertEqual(visible('b'),'2')
        self.assertEqual(visible('c'),'0')
        self.advance(7200)
        self.assertEqual(visible('b'),'2')
        self.q("SELECT app_internal.m08_run_letters(); SELECT app_internal.m08_run_surprises();")
        self.assertEqual(visible('b'),'4')
        self.assertEqual(self.q(f"""SELECT opened_at IS NULL FROM special_moments.letter_recipient_state
          WHERE letter_id='{letter}' AND recipient_id='{self.recipient}';"""),'t')
        self.assertEqual(self.q(f"SELECT NOT opened FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');"),'t')
        self.q(f"""UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
          WHERE resource_id IN ('{moment}','{milestone}','{letter}','{surprise}') AND revoked_at IS NULL;""")
        self.assertEqual(visible('b'),'0')

    def test_g_capsule_disconnect_boundary_and_closed_space(self):
        self.addCleanup(self.advance, 0)
        assert self.database.startswith('ourspace_m08ws_')
        # At each boundary, use actual M10 transitions in an isolated transaction.
        # The synthetic clock and relationship are rolled back together.
        for offset in (-1, 0, 1):
            with self.subTest(microseconds=offset):
                due = self.q("SELECT (clock_timestamp()+interval '2 days')::text;")
                capsule = self.q(f"""SELECT app_internal.register_time_capsule(repeat('a',64),
                  '{uuid.uuid4()}','{self.recipient}',NULL,'Boundary','Do not reveal','{due}','UTC');""")
                def clock(delta):
                    return f"""CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
                        LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
                        SELECT '{due}'::timestamptz + interval '{delta} microseconds'
                      $$;"""
                visible = f"""SELECT count(*) FROM app_internal.available_time_capsules(repeat('b',64),'{capsule}');"""
                check = f"""DO $$ BEGIN PERFORM app_internal.m08_capsule_notices(); END $$;
                  {visible}
                  SELECT count(*) FROM app_internal.read_notifications(repeat('b',64)) WHERE source_id='{capsule}';
                  SELECT app_internal.act_on_time_capsule(repeat('b',64),'{capsule}','open') IS NULL;"""
                output = self.q(f"""BEGIN;
                  {clock(offset)}
                  {visible}
                  UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
                  INSERT INTO account_platform.space_disconnects(space_id,initiated_by)
                    VALUES ('{self.space}','{self.owner}');
                  {check}
                  UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
                  {clock(1)}
                  {check}
                  {clock(30*86400*1000000)}
                  {check}
                  UPDATE account_platform.couple_spaces SET state='archived' WHERE id='{self.space}';
                  {check}
                  UPDATE account_platform.couple_spaces SET state='closed' WHERE id='{self.space}';
                  {clock(31*86400*1000000)}
                  {check}
                  SELECT count(*) FROM account_platform.notifications WHERE source_id='{capsule}';
                  SELECT count(*) FROM special_moments.time_capsules WHERE id='{capsule}'
                    AND unlock_at='{due}' AND opened_at IS NULL;
                  ROLLBACK;""").splitlines()
                self.assertEqual(output, [str(int(offset >= 0))] + ['0','0','t']*5 + ['0','1'])
                self.q(f"SELECT app_internal.act_on_time_capsule(repeat('a',64),'{capsule}','cancel');")

    def test_z_d35_pause_and_reconnect_requires_both_consents(self):
        surprise = uuid.uuid4()
        self.q(f"""SELECT app_internal.m08_plan_surprise(repeat('a',64),'{uuid.uuid4()}','{surprise}',0,
            'scheduled','Paused title','Hidden','Owner only','{self.recipient}',NULL,
            clock_timestamp()+interval '1 hour','UTC','teaser','Hint');""")
        letter = str(uuid.uuid4())
        self.q(f"SELECT app_internal.create_letter(repeat('a',64),'{uuid.uuid4()}','{letter}','Paused','Body');")
        self.q(f"""SELECT app_internal.schedule_letter(repeat('a',64),'{uuid.uuid4()}','{letter}',
          '{self.recipient}',clock_timestamp()+interval '1 hour','UTC');""")
        self.q(f"UPDATE special_moments.love_letters SET scheduled_at=clock_timestamp()-interval '1 second' WHERE id='{letter}';")
        def make_joint(delay):
            capsule = str(uuid.uuid4())
            self.q(f"""SELECT app_internal.create_capsule_draft(repeat('a',64),'{uuid.uuid4()}','{capsule}',
              'Paused capsule',clock_timestamp()+interval '{delay}','UTC','secret',NULL);""")
            self.q(f"""SELECT app_internal.set_capsule_item(repeat('a',64),'{uuid.uuid4()}','{capsule}',0,'text','Paused item',NULL,NULL);""")
            self.q(f"""SELECT app_internal.set_capsule_recipients(repeat('a',64),'{uuid.uuid4()}','{capsule}',
              ARRAY['{self.recipient}']::uuid[]);""")
            self.q(f"""SELECT app_internal.add_capsule_collaborator(repeat('a',64),'{uuid.uuid4()}',
              '{capsule}','{self.recipient}');""")
            version = self.q(f"SELECT version FROM special_moments.time_capsules WHERE id='{capsule}';")
            for token in ('a','b'):
                self.q(f"SELECT app_internal.confirm_capsule(repeat('{token}',64),'{uuid.uuid4()}','{capsule}',{version});")
            self.q(f"SELECT app_internal.seal_time_capsule(repeat('a',64),'{uuid.uuid4()}','{capsule}',true);")
            return capsule

        joint = make_joint('90 days')
        def request(token):
            return self.q(f"""SELECT coalesce(request_id::text,'none') FROM
              app_internal.m08_cancellation_cards(repeat('{token}',64)) WHERE id='{joint}';""")
        def decide(token, space, req=None, ok=True, cmd=None, rev=5):
            return self.q(f"""SELECT coalesce(app_internal.m08_decide_cancellation(repeat('{token}',64),
              '{cmd or uuid.uuid4()}','{joint}','{space}',{rev},nullif('{req or ""}','')::uuid,{ok})::text,'denied');""")
        self.assertEqual(request('b'), '')
        self.assertEqual(request('a'), 'none')
        self.assertEqual(decide('a', self.space, rev=4), 'denied')
        self.assertIn('"pendingConsent": true', decide('a', self.space))
        original_vote = request('b')
        self.assertTrue(original_vote)
        self.assertEqual(self.q(f"""SELECT app_internal.m08_checked_capsule(
          repeat('b',64),'{joint}','cancel',NULL) IS NULL;"""), 't')
        capsule = make_joint('1 hour')
        self.assertIn('"pendingConsent": true', self.q(
            f"SELECT app_internal.act_on_time_capsule(repeat('a',64),'{capsule}','cancel');"))
        self.assertEqual(self.q(f"SELECT (cancelled_at IS NULL)::int FROM special_moments.time_capsules WHERE id='{capsule}';"), '1')
        original = self.q(f"SELECT sha256||original_unlock_at::text FROM special_moments.time_capsule_snapshots WHERE capsule_id='{capsule}';")
        self.q(f"UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';")
        self.q(f"""INSERT INTO account_platform.space_disconnects(space_id,initiated_by)
          VALUES ('{self.space}','{self.owner}');""")
        self.q(f"UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';")
        self.assertEqual(self.q(f"SELECT app_internal.m08_reveal_policy('{self.space}');"), 'PausedDueToDisconnect')
        paused_count = self.q("SELECT (app_internal.process_due_letters(repeat('a',64))->>'delivered_count')::int;")
        self.assertEqual(paused_count, '0')
        self.assertGreaterEqual(int(self.q("SELECT (app_internal.process_due_letters(repeat('a',64))->>'paused')::int;")), 1)
        self.assertEqual(self.q(f"SELECT state FROM special_moments.love_letters WHERE id='{letter}';"), 'scheduled')
        with self.assertRaises(CalledProcessError):
            self.q(f"UPDATE account_platform.couple_spaces SET state='active' WHERE id='{self.space}';")
        # Only the disposable DB clock moves. Neither the manifest nor unlock_at changes.
        self.advance(7200)
        available = f"SELECT count(*) FROM app_internal.available_time_capsules(repeat('b',64),'{capsule}');"
        self.assertEqual(self.q(available), '0')
        surprise_read = f"SELECT count(*) FROM app_internal.read_secret_surprise(repeat('b',64),'{surprise}');"
        self.assertEqual(self.q(surprise_read), '0')
        notice_count = f"SELECT count(*) FROM account_platform.notifications WHERE source_id='{capsule}';"
        self.q("SELECT app_internal.m08_capsule_notices();")
        self.assertEqual(self.q(notice_count), '0')
        self.advance(31*86400)
        self.assertEqual(self.q("SELECT app_internal.m08_run_surprises();"), '0')
        self.assertEqual(self.q(surprise_read), '0')
        self.assertEqual(self.q(available), '0')
        self.assertEqual(self.q("SELECT app_internal.m08_run_letters()->>'delivered_count';"), '0')
        new_space, invitation = str(uuid.uuid4()), str(uuid.uuid4())
        self.q(f"""BEGIN;
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
            VALUES ('{invitation}','{self.owner}',repeat('d',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',
            accepted_by='{self.recipient}',accepted_at=clock_timestamp() WHERE id='{invitation}';
          UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),
            ended_at=clock_timestamp() WHERE id='{invitation}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{new_space}','{invitation}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
            VALUES ('{new_space}','{self.owner}',1),('{new_space}','{self.recipient}',2);
          COMMIT;""")
        self.assertEqual(self.q(f"SELECT state FROM account_platform.couple_spaces WHERE id='{self.space}';"), 'frozen')
        self.assertEqual(self.q(available), '0')
        process = "SELECT (app_internal.process_due_letters(repeat('a',64))->>'delivered_count')::int;"
        self.assertEqual(self.q(process), '0')
        def resume(token, resource, revision, command=None):
            return self.q(f"""SELECT app_internal.m08_resume_item(repeat('{token}',64),
              '{command or uuid.uuid4()}','{resource}',{revision},'{new_space}',true);""")
        revision = int(self.q(f"SELECT version FROM special_moments.time_capsules WHERE id='{capsule}';"))
        self.assertIn('"resumed": false', resume('a', joint, 5))
        self.assertEqual(request('a'), '')
        self.assertIn('"resumed": true', resume('b', joint, 5))
        self.assertEqual(request('b'), '')
        self.assertEqual(decide('b', self.space, original_vote), 'denied')
        self.assertEqual(decide('b', new_space, original_vote), 'denied')
        self.assertEqual(request('a'), 'none')
        self.assertIn('"pendingConsent": true', decide('a', new_space))
        vote = request('b')
        self.assertNotEqual(vote, original_vote)
        self.assertEqual(request('c'), '')
        self.assertIn('"kept": true', decide('b', new_space, vote, False))
        self.assertEqual(request('b'), '')
        self.assertIn('"pendingConsent": true', decide('a', new_space))
        self.assertEqual(decide('b', new_space, vote), 'denied')
        current = request('b')
        cmd = uuid.uuid4()
        self.assertIn('"cancelled": true', decide('b', new_space, current, cmd=cmd))
        self.assertIn('"replayed": true', decide('b', new_space, current, cmd=cmd))
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.audit_events
          WHERE resource_id='{joint}' AND action='capsule.cancel';"""), '1')
        self.assertEqual(self.q(f"""SELECT count(*) FROM special_moments.time_capsules
          WHERE id='{joint}' AND cancelled_at IS NOT NULL;"""), '1')
        with self.assertRaises(CalledProcessError):
            resume('c', capsule, revision)
        with self.assertRaises(CalledProcessError):
            resume('a', capsule, revision-1)
        self.assertIn('"resumed": false', resume('a', capsule, revision))
        self.assertEqual(self.q(available), '0')
        self.assertEqual(self.q(process), '0')
        self.q("SELECT app_internal.m08_capsule_notices();")
        self.assertEqual(self.q(notice_count), '0')
        self.assertIn('"resumed": true', resume('b', capsule, revision))
        self.q("SELECT app_internal.m08_capsule_notices();")
        self.assertEqual(self.q(notice_count), '1')
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.read_notifications(repeat('b',64))
          WHERE source_id='{capsule}' AND space_id='{new_space}';"""), '1')
        self.assertEqual(self.q(available), '1')
        self.assertEqual(self.q(f"SELECT opened::text FROM app_internal.available_time_capsules(repeat('b',64),'{capsule}');"), 'false')
        self.assertEqual(original, self.q(f"SELECT sha256||original_unlock_at::text FROM special_moments.time_capsule_snapshots WHERE capsule_id='{capsule}';"))
        self.assertEqual(self.q(process), '0')
        version = self.q(f"SELECT version FROM special_moments.love_letters WHERE id='{letter}';")
        with self.assertRaises(CalledProcessError):
            resume('b', letter, version)
        command = uuid.uuid4()
        self.assertIn('"resumed": true', resume('a', letter, version, command))
        self.assertIn('"replay": true', resume('a', letter, version, command))
        self.assertEqual(self.q(process), '1')
        self.assertEqual(self.q(process), '0')
        self.assertEqual(self.q(f"SELECT state FROM special_moments.love_letters WHERE id='{letter}';"), 'delivered')
        self.assertEqual(self.q(surprise_read), '0')
        with self.assertRaises(CalledProcessError):
            resume('b', surprise, 1)
        self.assertEqual(self.q("SELECT app_internal.m08_run_surprises();"), '0')
        self.assertIn('"resumed": true', resume('a', surprise, 1))
        self.assertEqual(self.q("SELECT app_internal.m08_run_surprises();"), '1')
        self.assertEqual(self.q("SELECT app_internal.m08_run_surprises();"), '0')
        self.assertEqual(self.q(surprise_read), '1')
        self.assertEqual(self.q(f"SELECT opened_at IS NULL FROM special_moments.secret_surprises WHERE id='{surprise}';"), 't')


if __name__ == '__main__':
    unittest.main(verbosity=2)
