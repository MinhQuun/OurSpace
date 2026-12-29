from integration_cases.travel_common import TravelCase, key


class TravelMemoriesCases(TravelCase):
    def test_m04_memories_book_and_authorized_recap(self):
        trip = self.write('trip.create', title='Lake', status='planning', dateCertainty='confirmed',
                          startDate='2025-06-10', endDate='2025-06-11')
        def version():
            return self.read(view='detail', id=trip)['version']
        def recap(who='a'):
            return self.read(who, view='recap', id=trip)
        def memory(op, who='a', **fields):
            return self.write('memory.' + op, who, tripId=trip, confirmed=True, **fields)
        self.deny(recap, 'b')
        place = self.place_write('place', name='Lake Cafe', categories=['cafe'], tags=[], details={})
        stop = self.write('activity.save', tripId=trip, placeId=place, title='Stop', status='completed')
        self.write('activity.save', tripId=trip, placeId=place, title='Skipped', status='skipped')
        self.write('activity.save', tripId=trip, title='Future')
        self.assertEqual(recap()['visits'], [])
        self.assertIsNone(recap()['days'])
        self.write('source.visit', tripId=trip, id=stop, version=1, confirmed=True, date='2025-06-10')
        visit = recap()['visits'][0]['id']
        self.write('trip.status', id=trip, version=version(), status='completed', confirmed=True)
        self.write('trip.grant', id=trip, role='editor', version=version(), confirmed=True)
        media = self.query(f"""SELECT app_internal.register_media(repeat('a',64),'{key()}',
            'Private image','image/png','media','{key()}',68,repeat('e',64))""")
        self.deny(memory, 'attach', 'b', source=media)
        memory('attach', target=stop, source=media)
        diary = memory('write', title='My diary', body='Private story', date='2025-06-11')
        self.deny(memory, 'diary', 'b', source=diary)
        memory('unlink', source=diary)
        self.assertEqual(recap()['diaries'], [])
        memory('diary', source=diary)
        self.write('expense.create', tripId=trip, source=visit, title='Solo', amount='51.14',
                   date='2025-06-10', currency='USD', payer='self', confirmed=True)
        a, b = recap(), recap('b')
        self.assertEqual(a['days'], 2)
        self.assertEqual(sorted(x['status'] for x in a['activities']), ['completed', 'skipped'])
        self.assertEqual(a['totals'][0]['spent'], '51.14')
        for token in [visit, place, media, diary, '51.14', 'Private image', 'My diary', 'Lake Cafe']:
            self.assertNotIn(token, str(b))
        usage = a['media'][0]['usage_id']
        items = [dict(kind='media', id=usage), dict(kind='diary', id=diary, version=1),
                 dict(kind='visit', id=visit, date='2025-06-10', name='Lake Cafe')]
        shared = dict(title='Shared story', role='editor', recipient=self.b, shareConfirmed=True)
        self.deny(memory, 'book', 'b', title='Stolen', items=items)
        self.deny(memory, 'book', items=items, **shared)
        self.deny(memory, 'book', title='Stale', items=[dict(items[1], version=2)])
        self.deny(memory, 'book', items=[items[1]], **dict(shared, shareConfirmed=False))
        self.assertEqual(self.query(f"SELECT count(*) FROM photobooks.photobooks WHERE owner_id='{self.a}'"), '0')
        request = dict(cmd=key(), title='Travel diary', items=items)
        book = memory('book', **request)
        self.assertEqual(memory('book', **request), book)
        self.assertEqual(recap()['books'][0]['id'], book)
        self.assertNotIn(book, str(recap('b')))
        self.assertEqual(self.query(f"SELECT status FROM photobooks.photobooks WHERE id='{book}'"), 'draft')
        self.assertEqual(self.query(f"SELECT count(*) FROM photobooks.pages WHERE book_id='{book}'"), '4')
        self.assertEqual(self.query(f"SELECT count(*) FROM photobooks.diary_snapshot_provenance WHERE source_entry_id='{diary}'"), '1')
        self.assertIn(media, self.query(f"SELECT content FROM photobooks.pages WHERE book_id='{book}'"))
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media WHERE title='Private image'"), '1')
        shared_book = memory('book', items=[items[1]], **shared)
        self.assertIn(shared_book, str(recap('b')))
        self.assertNotIn(diary, str(recap('b')))
        published = self.query(f"""SELECT app_internal.publish_photobook(repeat('a',64),'{key()}','{book}',
            (SELECT version FROM photobooks.photobooks WHERE id='{book}'),true)""")
        def publication():
            return self.query(f"SELECT pages FROM photobooks.photobook_publications WHERE id='{published}'")
        before = publication()
        self.assertIn(media, before)
        memory('detach', target=stop, source=usage)
        self.write('activity.status', tripId=trip, id=stop, version=1, status='skipped')
        self.assertEqual(publication(), before)
        self.assertEqual(recap()['media'], [])
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media WHERE id='{media}'"), '1')
        self.write('trip.archive', id=trip, version=version(), confirmed=True)
        self.assertIn(book, str(recap()))
        self.deny(memory, 'attach', source=media)
        trash = self.query(f"""SELECT app_internal.trash_photobook(repeat('a',64),'{key()}','{book}',
            (SELECT version FROM photobooks.photobooks WHERE id='{book}'),true)""")
        self.query(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '1 second' WHERE id='{trash}'")
        self.query(f"SELECT app_internal.purge_trashed_item(repeat('a',64),'{key()}','{trash}')")
        self.assertTrue(recap()['missing'])
        self.assertFalse(recap('b')['missing'])
        self.assertNotIn(book, str(recap()))
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media WHERE id='{media}'"), '1')
