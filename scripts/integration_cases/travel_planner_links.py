from integration_cases.travel_common import TravelCase, key


class TravelLinksCases(TravelCase):
    def test_m04_sources_opt_in_visits_and_budget(self):
        trip = self.write('trip.create', title='City', status='planning', dateCertainty='unknown')
        place = self.place_write('place', name='Gallery', categories=['cafe'], tags=[], details={})
        act = self.write('activity.save', tripId=trip, title='Visit', placeId=place)
        detail = lambda: self.read(view='detail', id=trip)
        self.write('trip.grant', id=trip, version=detail()['version'], role='editor', confirmed=True)
        self.deny(self.write, 'source.visit', tripId=trip, id=act, version=1, confirmed=True, date='2026-01-01')
        self.write('activity.status', tripId=trip, id=act, version=1, status='completed')
        count = lambda: self.query(f"SELECT count(*) FROM food_places.visits WHERE place_id='{place}'")
        self.assertEqual(count(), '0')
        args = dict(id=act, tripId=trip, version=2, date='2026-01-01')
        self.deny(self.write, 'source.visit', **args)
        self.deny(self.write, 'source.visit', 'b', **args, confirmed=True)
        args.update(confirmed=True, cmd=key())
        self.assertEqual(self.write('source.visit', **args), act)
        self.assertEqual(self.write('source.visit', **args), act)
        self.assertEqual(count(), '1')
        visit = self.read(view='sourceOptions', id=act)['visits'][0]['id']
        self.assertNotIn(visit, str(self.read('b', view='itinerary', id=trip)))
        self.assertNotIn(visit, str(self.read('b', view='sourceOptions', id=act)))
        self.write('source.unvisit', id=act, tripId=trip, version=2, confirmed=True)
        self.write('source.visit', id=act, tripId=trip, version=2, confirmed=True, visit=visit)
        self.assertEqual(count(), '1')
        expense = self.write('expense.create', tripId=trip, source=visit, title='Private', amount='25.20',
                             currency='USD', date='2026-01-01', payer='self', confirmed=True)
        for target in [trip, act]:
            self.write('expense.link', tripId=trip, source=target, confirmed=True, expense=expense)
        data = self.read(view='preparation', id=trip)['budget']
        self.assertEqual(data['totals'][0]['spent'], '25.20')
        self.assertEqual(set(data['actual'][0]['sources']), {trip, act, visit})
        self.assertNotIn(visit, str(self.read('b', view='preparation', id=trip)))
        self.deny(self.write, 'expense.link', 'b', tripId=trip, source=visit, confirmed=True, expense=expense)

    def test_m04_sources_calendar_two_way_retry_and_cancel(self):
        trip = self.write('trip.create', title='City', status='planning', dateCertainty='confirmed',
                          startDate='2027-04-01', endDate='2027-04-02', timeZone='Asia/Tokyo')
        detail = lambda: self.read(view='detail', id=trip)
        day = detail()['days'][0]['id']
        def schedule(hour):
            return [False, '2027-04-01', None, 'Asia/Tokyo', f'2027-04-01T{hour}:00:00',
                    f'2027-04-01T{hour-9:02}:00:00Z', 540, None, None, None]
        act = self.write('activity.save', tripId=trip, title='Train', dayId=day, schedule=schedule(11), notes='secret')
        self.write('trip.grant', id=trip, version=detail()['version'], role='editor', confirmed=True)
        def get():
            return self.read(view='itinerary', id=trip)['activities'][0]
        def fields():
            row = get()
            result = dict(tripId=trip, id=act, version=row['version'], confirmed=True)
            link = row['calendarLink']
            if link:
                result.update(linkId=link['linkId'], linkVersion=link['linkVersion'],
                              eventId=link['eventId'], eventVersion=link['event']['version'])
            return result
        req = dict(**fields(), cmd=key())
        self.write('source.create', **req)
        self.write('source.create', **req)
        self.deny(self.write, 'source.create', **fields())
        event = fields()['eventId']
        self.assertNotIn(event, str(self.read('b', view='itinerary', id=trip)))
        self.deny(self.write, 'source.unlink', 'b', **fields())
        dates = dict(id=trip, startDate='2027-04-03', endDate='2027-04-04')
        self.assertEqual(self.read('b', view='reschedule_preview', **dates)['calendarLinksCount'], 0)
        self.assertEqual(self.read(view='reschedule_preview', **dates)['calendarLinksCount'], 1)
        self.write('activity.save', tripId=trip, id=act, title='Train', base=get(), version=get()['version'], schedule=schedule(12))
        self.assertEqual(get()['calendarLink']['event']['startLocal'], '2027-04-01T12:00')
        def edit_event(hour):
            self.query(f"""SELECT app_internal.edit_calendar_event(repeat('a',64),'{key()}','{event}',
              {fields()['eventVersion']},'Train','trip',NULL,false,'2027-04-01'::date,NULL,'Asia/Tokyo',
              '2027-04-01 {hour}:00','2027-04-01 {hour-9:02}:00Z',540::smallint,NULL,NULL,NULL,'{{}}'::jsonb)""")
        edit_event(13)
        self.assertEqual(get()['calendarLink']['state'], 'pending_sync')
        self.write('source.pull', **fields())
        self.assertEqual(get()['startLocal'], '2027-04-01T13:00')
        self.assertEqual(get()['notes'], 'secret')
        edit_event(14)
        self.write('source.push', **fields())
        self.assertEqual(get()['calendarLink']['state'], 'conflict')
        self.write('source.apply', **fields())
        self.assertFalse(get()['needsSync'])
        self.write('trip.reschedule', **dates, version=detail()['version'], confirmed=True, mode='shift_by_offset',
                   syncCalendar=True)
        self.assertEqual(get()['startLocal'], '2027-04-03T13:00')
        self.assertFalse(get()['needsSync'])
        old = fields()
        self.write('source.unlink', **old)
        self.assertIsNone(get()['calendarLink'])
        self.write('source.link', **fields(), eventId=event, eventVersion=old['eventVersion'])
        self.deny(self.write, 'source.cancel', **fields())
        self.write('source.cancel', **fields(), choice='both')
        self.assertIsNone(get()['calendarLink'])
        self.assertEqual(get()['status'], 'cancelled')
        self.assertEqual(self.query(f"SELECT status FROM couple_calendar.events WHERE id='{event}'"), 'cancelled')
        self.assertEqual(self.query(f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')

    def test_m04_sources_partial_failure_and_daylight_saving(self):
        trip = self.write('trip.create', title='DST', status='planning', dateCertainty='confirmed',
                          startDate='2027-03-13', endDate='2027-03-14', timeZone='America/New_York')
        detail = lambda: self.read(view='detail', id=trip)
        def activities():
            return self.read(view='itinerary', id=trip)['activities']
        day = detail()['days'][0]['id']
        for hour in [10, 12]:
            schedule = [False, '2027-03-13', None, 'America/New_York', f'2027-03-13T{hour}:00:00',
                        f'2027-03-13T{hour + 5}:00:00Z', -300, None, None, None]
            act = self.write('activity.save', tripId=trip, title=f'Stop {hour}', dayId=day, schedule=schedule)
            self.write('source.create', id=act, tripId=trip, version=1, confirmed=True)
        # Cause a real write failure for only the second Event in this disposable DB.
        blocked = activities()[1]['calendarLink']['eventId']
        self.query(f"""ALTER TABLE couple_calendar.events ADD CONSTRAINT injected_offline
                       CHECK(id<>'{blocked}' OR start_date='2027-03-13')""")
        self.write('trip.reschedule', id=trip, version=detail()['version'], startDate='2027-03-14',
                   endDate='2027-03-15', mode='shift_by_offset', confirmed=True, syncCalendar=True)
        first, second = activities()
        self.assertFalse(first['needsSync'])
        self.assertEqual(first['calendarLink']['event']['startLocal'], '2027-03-14T10:00')
        self.assertEqual(second['startOffsetMinutes'], -240)
        self.assertEqual(second['startLocal'], '2027-03-14T12:00')
        self.assertTrue(second['needsSync'] and second['syncFailed'])
        self.assertEqual(second['calendarLink']['event']['startLocal'], '2027-03-13T12:00')
        self.assertNotIn('calendarLinksCount', str(detail()['history']))
        self.assertNotIn('calendarLinksCount', str(self.read(id=trip)['history']))
        self.assertNotIn('calendarLinksCount', str(self.read(id=trip, view='legacy')['history']))
        self.query('ALTER TABLE couple_calendar.events DROP CONSTRAINT injected_offline')
        link = second['calendarLink']
        args = dict(id=second['id'], tripId=trip, version=second['version'], eventId=blocked,
                    eventVersion=link['event']['version'], linkId=link['linkId'], linkVersion=link['linkVersion'],
                    confirmed=True, cmd=key())
        self.write('source.push', **args)
        self.write('source.push', **args)
        after = activities()[1]
        self.assertFalse(after['needsSync'] or after['syncFailed'])
        self.assertEqual(after['calendarLink']['eventId'], blocked)
        self.assertEqual(self.query(f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '2')
        self.write('source.cancel', **dict(args, cmd=key(), choice='event',
                   linkVersion=after['calendarLink']['linkVersion'], eventVersion=after['calendarLink']['event']['version']))
        self.assertEqual(activities()[1]['status'], 'planned')
        self.assertEqual(self.query(f"SELECT status FROM couple_calendar.events WHERE id='{blocked}'"), 'cancelled')
        for wall in ['2027-03-14 02:30', '2027-11-07 01:30']:
            self.deny(self.query, f"SELECT travel_planner.shift_instant('{wall}','America/New_York')")
