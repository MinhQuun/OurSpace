from .places_common import (
    Barrier,
    ThreadPoolExecutor,
    key,
    subprocess,
)


class PlacesPlansCases:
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
