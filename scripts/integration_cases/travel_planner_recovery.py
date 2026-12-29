import json
import subprocess
import uuid
from integration_cases.travel_common import TravelCase, key
from local_db import compose, sql


class TravelRecoveryCases(TravelCase):
    def test_m04_recovery_export_archive_restore_and_expiry(self):
        trip = self.write('trip.create', title='Recovery', status='planning', dateCertainty='confirmed',
                          startDate='2027-04-01', endDate='2027-04-02', timeZone='Asia/Tokyo')

        def detail():
            return self.read(view='detail', id=trip)

        def trash(who='a', **fields):
            return self.write('trip.trash', who, tripId=trip, confirmed=True, **fields)

        def restore(item, who='a'):
            return self.query(f"SELECT app_internal.restore_trashed_item(repeat('{who}',64),'{key()}','{item}')")

        def export(job, who='a'):
            return self.read(who, view='export_read', job=job)

        day = detail()['days'][0]['id']
        place = self.place_write('place', name='Cafe', categories=['cafe'], tags=[], details={})
        act = self.write('activity.save', tripId=trip, title='Brunch', placeId=place, dayId=day,
                         schedule=[False, '2027-04-01', None, 'Asia/Tokyo', '2027-04-01T11:00:00',
                                   '2027-04-01T02:00:00Z', 540, None, None, None])
        args = dict(tripId=trip, id=act, version=1, confirmed=True)
        self.write('source.create', **args)
        row = self.read(view='itinerary', id=trip)['activities'][0]
        event = row['calendarLink']['eventId']
        self.write('activity.status', tripId=trip, id=act, version=row['version'], status='completed')
        args['version'] = row['version'] + 1
        self.write('source.visit', **args, date='2027-04-01')
        visit = self.read(view='recap', id=trip)['visits'][0]['id']
        deleted = self.write('activity.save', tripId=trip, title='Gone')
        self.write('activity.delete', tripId=trip, id=deleted, version=1, confirmed=True)
        booking = self.write('service.save', tripId=trip, kind='booking', title='Train', service_type='rail',
                             status='confirmed', private_reference='private-code', activities=[act])
        expense = self.write('expense.create', tripId=trip, source=booking, title='Solo', amount='51.14',
                             date='2027-04-01', currency='USD', payer='self', confirmed=True)
        media = self.query(f"""SELECT app_internal.register_media(repeat('a',64),'{key()}',
            'Private image','image/png','media','{key()}',68,repeat('e',64))""")
        self.write('memory.attach', tripId=trip, source=media, confirmed=True)
        diary = self.write('memory.write', tripId=trip, title='Diary', body='Story', date='2027-04-01', confirmed=True)
        self.write('trip.status', id=trip, version=detail()['version'], status='completed', confirmed=True)
        book = self.write('memory.book', tripId=trip, title='My book', confirmed=True,
                          items=[dict(kind='diary', id=diary, version=1)])
        meta = dict(name='secret.txt', serviceId=booking, tripId=trip, sha256='a'*64, size=3, mime='text/plain')
        cmd = key()
        for op in ('reserve', 'finish'):
            doc = json.loads(self.query(f"""SELECT app_internal.trip_document(repeat('a',64),'{cmd}',
                '{json.dumps(dict(meta, op=op))}')"""))
        self.write('trip.grant', id=trip, version=detail()['version'], role='editor', confirmed=True)
        self.write('trip.archive', id=trip, version=detail()['version'], confirmed=True)
        self.assertEqual(self.read(view='library')['count'], 0)
        self.assertEqual(self.read(view='library', archived=True)['count'], 1)
        self.assertEqual(detail()['status'], 'completed')
        self.assertIn(media, str(self.read(view='recap', id=trip)))
        self.write('trip.unarchive', id=trip, version=detail()['version'], confirmed=True)
        self.assertEqual(self.read(view='library', participant='both', memories=True)['count'], 1)
        self.assertEqual(self.read('b', view='library', participant='both', memories=True)['count'], 0)
        self.assertEqual(self.read('b', view='library', by='other', participant='both')['count'], 1)
        self.assertEqual(self.read(view='library', goal=True)['count'], 0)
        job = self.write('trip.export', tripId=trip, confirmed=True)
        other = self.write('trip.export', 'b', tripId=trip, confirmed=True)
        self.deny(export, other)
        self.deny(export, job, 'b')
        mine, shared = export(job), export(other, 'b')
        for ref in [day, act, booking, visit, place, media, event, diary, book, expense]:
            self.assertIn(ref, str(mine))
        for ref in [place, visit, media, event, diary, book, expense, '51.14', 'secret.txt', 'private-code']:
            self.assertNotIn(ref, str(shared))
        for ref in [deleted, doc['id'], doc['object_key'], 'secret.txt', 'private-code']:
            self.assertNotIn(ref, str(mine))

        # PostgreSQL custom archive in memory. Restore only into a new empty test DB.
        restored = 'ourspace_test_' + uuid.uuid4().hex
        archive = compose('exec', '-T', 'db', 'pg_dump', '-U', 'ourspace_owner', '-Fc', self.db, capture_output=True)
        sql('CREATE DATABASE ' + restored)
        self.addCleanup(lambda: sql('DROP DATABASE ' + restored))
        compose('exec', '-T', 'db', 'pg_restore', '-U', 'ourspace_owner', '--exit-on-error',
                '-d', restored, input=archive.stdout)
        original = self.db
        try:
            self.db = restored
            for expected, current in [(mine, export(job)), (shared, export(other, 'b'))]:
                self.assertEqual({k: v for k, v in current.items() if k != 'generatedAt'},
                                 {k: v for k, v in expected.items() if k != 'generatedAt'})
            lookup = json.dumps(dict(op='preview', id=doc['id']))
            self.assertEqual(json.loads(self.query(f"""SELECT app_internal.trip_document(
                repeat('a',64),NULL,'{lookup}')""")), doc)
            self.deny(self.query, f"SELECT app_internal.trip_document(repeat('b',64),NULL,'{lookup}')")
            self.deny(export, job, 'b')
            self.place_write('place.trash', id=place, version=1, confirmed=True)
            self.assertTrue(export(job)['activities'][0]['place']['unavailable'])
            self.assertNotIn(visit, str(export(job)))
        finally:
            self.db = original
        self.assertIn(place, str(export(job)))
        self.deny(trash, 'b', version=detail()['version'])
        self.deny(trash, version=1)
        request = dict(cmd=key(), version=detail()['version'])
        item = trash(**request)
        self.assertEqual(trash(**request), item)
        self.assertEqual(self.query(f"""SELECT expires_at-trashed_at=interval '30 days'
            FROM account_platform.trashed_items WHERE id='{item}'"""), 't')
        self.deny(export, job)
        self.deny(export, other, 'b')
        self.deny(detail)
        self.deny(self.read, 'b', view='itinerary', id=trip)
        with self.assertRaises(subprocess.CalledProcessError):
            restore(item, 'b')
        self.deny(self.query, f"SELECT app_internal.purge_trashed_item(repeat('a',64),'{key()}','{item}')")
        # Simulate an incomplete restore without manual rollback: trigger must reject and leave no receipt.
        saved_manifest = self.query(f"SELECT row_to_json(c)::text FROM travel_planner.trash_contents c WHERE item_id='{item}'")
        missing_manifest_cmd = key()
        self.query(f"DELETE FROM travel_planner.trash_contents WHERE item_id='{item}'")
        self.deny(self.query, f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{missing_manifest_cmd}','{item}')")
        self.assertEqual(self.query(f"SELECT count(*) FROM app_internal.command_receipts WHERE command_id='{missing_manifest_cmd}'"), '0')
        self.assertEqual(self.query(f"SELECT state FROM account_platform.trashed_items WHERE id='{item}'"), 'trashed')
        self.query(f"INSERT INTO travel_planner.trash_contents SELECT * FROM json_populate_record(NULL::travel_planner.trash_contents, '{saved_manifest}'::json)")
        self.assertEqual(restore(item), item)
        self.deny(self.query, f"SELECT app_internal.purge_trashed_item(repeat('a',64),'{key()}','{item}')")
        self.assertFalse(detail()['missingAfterRestore'])
        self.assertFalse(detail()['isShared'])
        self.deny(self.read, 'b', view='detail', id=trip)
        self.deny(export, job)
        self.assertEqual([a['id'] for a in self.read(view='itinerary', id=trip)['activities']], [act])
        self.assertIn(visit, str(self.read(view='recap', id=trip)))
        self.assertIn(expense, str(self.read(view='preparation', id=trip)))
        item = trash(version=detail()['version'])
        self.place_write('place.trash', id=place, version=1, confirmed=True)
        restore(item)
        self.assertTrue(detail()['missingAfterRestore'])
        self.assertNotIn(visit, str(self.read(view='recap', id=trip)))
        item = trash(version=detail()['version'])
        self.query(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '1 day' WHERE id='{item}'")
        with self.assertRaises(subprocess.CalledProcessError):
            restore(item)
        self.assertEqual(self.query("SELECT app_internal.purge_expired_trashed_items(repeat('a',64))"), '1')
        self.assertEqual(self.query(f"SELECT count(*) FROM travel_planner.trips WHERE id='{trip}'"), '0')
        self.assertEqual(self.query(f"SELECT count(*) FROM travel_planner.document_cleanup WHERE object_key='{doc['object_key']}'"), '1')
        self.assertEqual(self.query(f"SELECT state FROM couple_calendar.event_source_links WHERE event_id='{event}'"), 'unlinked')
        for table, ref in [('food_places.places', place), ('food_places.visits', visit),
                           ('media_library.media', media), ('couple_calendar.events', event),
                           ('photobooks.photobooks', book), ('budget_savings.expenses', expense),
                           ('account_platform.resources', diary)]:
            self.assertEqual(self.query(f"SELECT count(*) FROM {table} WHERE id='{ref}'"), '1')
