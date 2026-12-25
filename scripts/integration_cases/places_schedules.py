from .places_common import (
    key,
)


class PlacesSchedulesCases:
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
