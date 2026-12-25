from integration_cases.travel_common import TravelCase, key


class TravelPlannerItineraryCases(TravelCase):
    def test_m04_itinerary_places_dst_overlap_and_collaboration(self):
        # Create M03 Place (private by default)
        place = self.place_write(
            'place',
            name='Kyoto Coffee',
            categories=['cafe'],
            tags=['coffee'],
            details={'address': '123 Kyoto St', 'coordinates': '35.01,135.76'},
        )
        # Create shared Trip with 2 days
        trip = self.write(
            'trip.create',
            title='Japan Autumn',
            tripKind='international',
            status='planning',
            dateCertainty='confirmed',
            startDate='2027-11-01',
            endDate='2027-11-02',
            timeZone='Asia/Tokyo',
        )
        detail = self.read(view='detail', id=trip)
        day1, day2 = detail['days'][0]['id'], detail['days'][1]['id']
        self.write('trip.grant', id=trip, version=detail['version'], role='editor', confirmed=True)

        # Compatibility: M03 add_place_stop creates BOTH trip_stops row AND Unscheduled Activity without creating Visit
        stop_id = self.place_write('trip.add', target=place, trip=trip, notes='From M03', confirmed=True)
        self.assertEqual(
            self.query(f"SELECT place_id FROM travel_planner.trip_stops WHERE id='{stop_id}'"),
            place,
        )
        self.assertEqual(self.query(f"SELECT count(*) FROM food_places.visits WHERE place_id='{place}'"), '0')
        itin = self.read(view='itinerary', id=trip)
        self.assertEqual(len(itin['activities']), 1)
        self.assertIsNone(itin['activities'][0]['dayId'])
        # Partner cannot see private Place metadata in shared Trip
        itin_b = self.read('b', view='itinerary', id=trip)
        self.assertNotIn('Kyoto Coffee', str(itin_b))
        self.assertNotIn('123 Kyoto St', str(itin_b))
        self.assertNotIn(place, str(itin_b))
        self.assertEqual(itin_b['activities'][0]['place'], {'unavailable': True})

        # Private Place confirmation required when attaching via M04 editor in Shared Trip
        self.deny(
            self.write,
            'activity.save',
            tripId=trip,
            dayId=day1,
            title='Visit Kyoto Coffee',
            activityType='food',
            placeId=place,
        )

        # Untimed activity in Day 1 + overnight timed activity + overlapping activity
        a1 = self.write(
            'activity.save',
            tripId=trip,
            dayId=day1,
            title='Morning walk',
            activityType='free_time',
            notes='Keep quiet',
        )
        a2 = self.write(
            'activity.save',
            'b',
            tripId=trip,
            dayId=day1,
            title='Overnight train',
            activityType='transport',
            schedule=[
                False,
                '2027-11-01',
                None,
                'Asia/Tokyo',
                '2027-11-01T23:00:00',
                '2027-11-01T14:00:00.000Z',
                540,
                '2027-11-02T06:00:00',
                '2027-11-01T21:00:00.000Z',
                540,
            ],
        )
        a3 = self.write(
            'activity.save',
            tripId=trip,
            dayId=day1,
            title='Late dinner',
            activityType='food',
            schedule=[
                False,
                '2027-11-01',
                None,
                'Asia/Tokyo',
                '2027-11-01T22:30:00',
                '2027-11-01T13:30:00.000Z',
                540,
                '2027-11-02T00:30:00',
                '2027-11-01T15:30:00.000Z',
                540,
            ],
        )
        itin = self.read(view='itinerary', id=trip)
        self.assertEqual(len(itin['overlaps']), 1)

        # Move preserves ID and notes
        self.write('activity.move', tripId=trip, id=a1, dayId=day2, version=next(x['version'] for x in itin['activities'] if x['id']==a1))
        itin_after_move = self.read(view='itinerary', id=trip)
        moved = [x for x in itin_after_move['activities'] if x['id'] == a1][0]
        self.assertEqual(moved['dayId'], day2)
        self.assertEqual(moved['notes'], 'Keep quiet')

        # Concurrent reorder with stale snapshot appends newly-added item without dropping it
        self.write('activity.reorder', tripId=trip, dayId=day1, ids=[a3], baseOrder=[a3])
        itin_reordered = self.read(view='itinerary', id=trip)
        day1_ids = [x['id'] for x in itin_reordered['activities'] if x['dayId'] == day1]
        self.assertEqual(set(day1_ids), {a2, a3})

        # Field-level merge on same Activity: A edits notes, B edits title -> both preserved; same field -> 40001
        base = {'title': 'Morning walk', 'notes': 'Keep quiet', 'activityType': 'free_time', 'startLocal': None}
        self.write('activity.save', tripId=trip, id=a1, title='Morning walk', notes='Bring camera', base=base)
        self.write('activity.save', 'b', tripId=trip, id=a1, title='Sunrise walk', notes='Keep quiet', base=base)
        merged = [x for x in self.read(view='itinerary', id=trip)['activities'] if x['id'] == a1][0]
        self.assertEqual(merged['title'], 'Sunrise walk')
        self.assertEqual(merged['notes'], 'Bring camera')
        self.deny(self.write, 'activity.save', 'b', tripId=trip, id=a1, title='Overwrite', notes='Keep quiet', base=base)

        self.assertEqual(merged['dayId'], day2)
        # A edits the end time while B changes notes, then submits a stale time.
        before = next(x for x in itin['activities'] if x['id'] == a2)
        schedule = [False, '2027-11-01', None, 'Asia/Tokyo', '2027-11-01T23:00',
                    '2027-11-01T14:00Z', 540, '2027-11-02T07:00', '2027-11-01T22:00Z', 540]
        self.write('activity.save', id=a2, tripId=trip, title=before['title'], schedule=schedule, base=before)
        self.write('activity.save', 'b', id=a2, tripId=trip, title=before['title'], notes='B', base=before)
        self.deny(self.write, 'activity.save', 'b', id=a2, tripId=trip, title=before['title'], clearTime=True, base=before)
        result = next(x for x in self.read(view='itinerary', id=trip)['activities'] if x['id']==a2)
        self.assertEqual((result['endLocal'],result['notes']), ('2027-11-02T07:00','B'))
        self.deny(self.write, 'activity.reorder', tripId=trip, dayId=day1, ids=[a3,a2], baseOrder=[a2,a3])
        self.deny(self.write, 'activity.save', tripId=trip, title='DST gap',
                  schedule=[False,'2027-03-14',None,'America/New_York','2027-03-14T02:30',
                            '2027-03-14T07:30Z',-300,None,None,None])
        # Revoke Trip Editor immediately blocks Activity writes
        latest = self.read(view='detail', id=trip)
        self.write('trip.revoke', id=trip, version=latest['version'], grant=latest['grant']['id'], confirmed=True)
        self.deny(self.write, 'activity.save', 'b', tripId=trip, dayId=day2, title='Blocked')

        # Deleting Activity never deletes M03 Place
        self.write('activity.delete', tripId=trip, id=next(x['id'] for x in itin['activities'] if x['dayId'] is None), version=next(x['version'] for x in itin['activities'] if x['dayId'] is None), confirmed=True)
        self.assertTrue(self.query(f"SELECT id FROM food_places.places WHERE id='{place}'"))

    def test_m04_activity_completed_never_auto_creates_visit(self):
        place = self.place_write('place', name='Museum', categories=['culture'], tags=[], details={})
        trip = self.write('trip.create', title='City tour', status='planning', dateCertainty='unknown')
        act = self.write(
            'activity.save',
            tripId=trip,
            title='Visit Museum',
            activityType='place_visit',
            placeId=place,
        )
        self.write('activity.status', tripId=trip, id=act, status='completed', version=self.read(view='itinerary', id=trip)['activities'][0]['version'])
        self.assertEqual(self.query(f"SELECT count(*) FROM food_places.visits WHERE place_id='{place}'"), '0')
        self.place_write('place.trash', id=place, version=1, confirmed=True)
        hidden = self.read(view='itinerary', id=trip)['activities'][0]
        self.assertEqual(hidden['id'], act)
        self.assertEqual(hidden['place'], {'unavailable': True})
        self.assertNotIn(place, str(hidden))
        self.assertEqual(self.query(f"SELECT place_id FROM travel_planner.activities WHERE id='{act}'"), place)

    def test_m04_itinerary_frozen_or_cancelled_rejects_stale_changes(self):
        trip = self.write('trip.create', title='Break', status='planning', dateCertainty='unknown')
        version = lambda: self.read(view='detail', id=trip)['version']
        self.write('trip.grant', id=trip, version=version(), role='editor', confirmed=True)
        self.write('trip.status', id=trip, version=version(), status='cancelled', confirmed=True)
        self.deny(self.write, 'activity.save', 'b', title='Stale', tripId=trip)
        self.write('trip.status', id=trip, version=version(), status='planning', confirmed=True)
        command = key()
        args = dict(title='Original', tripId=trip, cmd=command)
        self.assertEqual(self.write('activity.save', 'b', **args), self.write('activity.save', 'b', **args))
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{self.space}','{self.a}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        for who in ('a','b'):
            self.deny(self.write,'activity.save', who, title='Frozen', tripId=trip)
        self.assertEqual(len(self.read(view='itinerary',id=trip)['activities']), 1)
