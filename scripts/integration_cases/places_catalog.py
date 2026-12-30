from datetime import datetime, timedelta, timezone

from .places_common import (
    Barrier,
    ThreadPoolExecutor,
    json,
    key,
    sql,
    subprocess,
    uuid,
)


class PlacesCatalogCases:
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
        self.query(f"UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '1 second' WHERE id='{item}'")
        with self.assertRaises(subprocess.CalledProcessError):
            self.query(f"SELECT app_internal.restore_trashed_item(repeat('a',64),gen_random_uuid(),'{item}')")
        self.query(f"SELECT app_internal.purge_trashed_item(repeat('a',64),gen_random_uuid(),'{item}')")
        self.assertEqual(self.query(f"SELECT name FROM food_places.places WHERE id='{place}'"),'Đã xóa')
        self.assertEqual(self.read(view='visits',visit=visit)['id'],visit)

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

    def test_m03_overview_orders_before_limiting_in_viewer_calendar(self):
        place = self.place(name='Mixed time zones')
        # January keeps New York on the -05:00 offset in the schedule fixture.
        day = f'{datetime.now(timezone.utc).year + 1}-01-04'

        def schedule(name, timing):
            plan = self.plan(place=place, name=name)
            self.write('plan.schedule', id=plan, version=1, schedule=timing)
            return plan

        def upcoming():
            return [p['id'] for p in self.read(view='overview')['upcoming']]

        first = schedule('A', self.schedule(day + 'T19:00'))
        later = [schedule(chr(66 + i), self.schedule(f'{day}T{8+i:02}:00', 'America/New_York'))
                 for i in range(5)]
        self.assertEqual(upcoming(), [first, *later[:4]])
        self.assertEqual(self.read('b', view='overview')['upcoming'], [])

        # Midnight falls before 00:00 UTC in Vietnam but after it in New York.
        whole_day = schedule('All day', self.time_schedule(day))
        tied = sorted(schedule(name, self.schedule(day + 'T07:00')) for name in ('G', 'H'))
        for zone, expected in [('Asia/Ho_Chi_Minh', [whole_day, *tied]),
                               ('America/New_York', [*tied, whole_day])]:
            self.query(f"""INSERT INTO account_platform.personal_preferences(user_id,timezone)
                VALUES ('{self.a}','{zone}') ON CONFLICT(user_id) DO UPDATE SET timezone=excluded.timezone""")
            self.assertEqual(upcoming(), [*expected, first, later[0]])

    def test_m03_overview_visible_previews(self):
        place=self.place(name='Shared garden')
        private=self.place(name='Private garden')
        self.write('grant',id=place,version=1,role='viewer',confirmed=True)
        listing=self.write('list.create',name='Private wishlist',wishlist=True)
        self.write('list.add',id=listing,version=1,places=[place,private])
        visit=self.write('visit',place=place,date='2026-12-01')
        plan=self.plan(place=place)
        start=(datetime.now(timezone.utc)+timedelta(days=7)).strftime('%Y-%m-%dT%H:%M')
        self.write('plan.schedule',id=plan,version=1,schedule=self.schedule(start))
        home=lambda who='a': self.read(who,view='overview')
        own=home()
        self.assertEqual([p['id'] for p in own['upcoming']],[plan])
        self.assertEqual([v['id'] for v in own['recent']],[visit])
        self.assertEqual({p['id'] for p in own['wishlist']},{place,private})
        self.assertEqual([p['id'] for p in own['shared']],[place])
        other=home('b')
        self.assertEqual(other['upcoming'],[])
        self.assertEqual(other['recent'],[])
        self.assertEqual(other['wishlist'],[])
        self.assertEqual([p['id'] for p in other['shared']],[place])
        self.write('visit.grant',id=visit,version=1,role='viewer',confirmed=True,
                   space=self.space,recipient=self.b)
        self.assertEqual([v['id'] for v in home('b')['recent']],[visit])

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
