from integration_cases.travel_common import TravelCase, key


class TravelPlannerTripsCases(TravelCase):
    def test_m04_trip_lifecycle_privacy_duplicate_and_reschedule(self):
        # 1. Dream Trip without dates defaults to Private
        cmd = key()
        dream = self.write(
            'trip.create',
            cmd=cmd,
            title='Thụy Sĩ mơ ước',
            description='Đi ngắm núi',
            tripKind='dream',
            status='dreaming',
            dateCertainty='unknown',
            destinations=[{'name': 'Zermatt', 'country': 'Switzerland'}],
        )
        # Idempotent replay returns same ID
        self.assertEqual(
            self.write(
                'trip.create',
                cmd=cmd,
                title='Thụy Sĩ mơ ước',
                description='Đi ngắm núi',
                tripKind='dream',
                status='dreaming',
                dateCertainty='unknown',
                destinations=[{'name': 'Zermatt', 'country': 'Switzerland'}],
            ),
            dream,
        )
        detail = self.read(view='detail', id=dream)
        self.assertEqual(detail['status'], 'dreaming')
        self.assertIsNone(detail['startDate'])
        self.assertIsNone(detail['endDate'])
        self.assertFalse(detail['isShared'])
        self.assertEqual(len(detail['destinations']), 1)

        # Partner cannot see private Trip in detail or search
        self.deny(self.read, 'b', view='detail', id=dream)
        self.assertEqual(self.read('b', view='library', text='Thụy Sĩ')['count'], 0)

        # Invalid dates rejected
        self.deny(
            self.write,
            'trip.create',
            title='Sai ngày',
            dateCertainty='confirmed',
            startDate='2027-05-10',
            endDate='2027-05-09',
        )

        # 2. Tentative period stays without fake dates
        tent = self.write(
            'trip.create',
            title='Nhật Bản dự kiến',
            tripKind='international',
            status='planning',
            dateCertainty='tentative',
            tentativePeriod='Tháng 4/2027',
            timeZone='Asia/Tokyo',
            mainCurrency='JPY',
        )
        td = self.read(view='detail', id=tent)
        self.assertEqual(td['tentativePeriod'], 'Tháng 4/2027')
        self.assertIsNone(td['startDate'])

        # 3. Confirmed past end date does NOT auto-complete
        past = self.write(
            'trip.create',
            title='Vũng Tàu trong ngày',
            tripKind='day_trip',
            status='planning',
            dateCertainty='confirmed',
            startDate='2020-01-01',
            endDate='2020-01-01',
        )
        pd = self.read(view='detail', id=past)
        self.assertEqual(pd['status'], 'planning')
        self.assertEqual(pd['dayCount'], 1)

        # 4. Share as commenter: can read, cannot edit/status/archive
        self.write(
            'trip.grant',
            id=past,
            version=pd['version'],
            role='commenter',
            confirmed=True,
        )
        pd_b = self.read('b', view='detail', id=past)
        self.assertEqual(pd_b['role'], 'commenter')
        self.deny(
            self.write,
            'trip.save',
            'b',
            id=past,
            version=pd_b['version'],
            title='Hack',
        )
        self.deny(
            self.write,
            'trip.status',
            'b',
            id=past,
            version=pd_b['version'],
            status='completed',
            confirmed=True,
        )

        # 5. Revoke commenter and grant editor; test independent field merge vs conflict
        pd_a = self.read(view='detail', id=past)
        self.write(
            'trip.revoke',
            id=past,
            version=pd_a['version'],
            grant=pd_a['grant']['id'],
            confirmed=True,
        )
        pd_a = self.read(view='detail', id=past)
        self.write(
            'trip.grant',
            id=past,
            version=pd_a['version'],
            role='editor',
            confirmed=True,
        )
        # Re-read before save
        v_base = self.read(view='detail', id=past)
        base = {
            'title': v_base['title'],
            'description': v_base['description'],
            'tripKind': v_base['tripKind'],
            'dateCertainty': v_base['dateCertainty'],
            'tentativePeriod': v_base['tentativePeriod'],
            'timeZone': v_base['timeZone'],
            'mainCurrency': v_base['mainCurrency'] or '',
        }
        # A updates description
        self.write(
            'trip.save',
            id=past,
            title=v_base['title'],
            description='Ghi chú của A',
            base=base,
        )
        # B updates timeZone against old base -> merges cleanly!
        self.write(
            'trip.save',
            'b',
            id=past,
            title=v_base['title'],
            timeZone='Asia/Bangkok',
            base=base,
        )
        merged = self.read(view='detail', id=past)
        self.assertEqual(merged['description'], 'Ghi chú của A')
        self.assertEqual(merged['timeZone'], 'Asia/Bangkok')
        # B tries to overwrite description with stale base -> 40001 conflict!
        self.deny(
            self.write,
            'trip.save',
            'b',
            id=past,
            title=v_base['title'],
            description='Ghi đè của B',
            base=base,
        )

        # 6. Direct date edit is refused; reschedule preview + apply works and logs history
        self.deny(
            self.write,
            'trip.save',
            id=past,
            version=merged['version'],
            title=merged['title'],
            startDate='2027-06-01',
            endDate='2027-06-03',
        )
        preview = self.read(
            view='reschedule_preview',
            id=past,
            startDate='2027-06-01',
            endDate='2027-06-03',
        )
        self.assertEqual(preview['daysAffected'], 1)
        self.write(
            'trip.reschedule',
            id=past,
            version=merged['version'],
            startDate='2027-06-01',
            endDate='2027-06-03',
            mode='shift_by_offset',
            confirmed=True,
        )
        rescheduled = self.read(view='detail', id=past)
        self.assertEqual(rescheduled['startDate'], '2027-06-01')
        self.assertEqual(rescheduled['days'][0]['calendarDate'], '2027-06-01')

        # 7. Cancel keeps history & data; reopen works; duplicate resets dates and privacy
        self.write(
            'trip.status',
            id=past,
            version=rescheduled['version'],
            status='cancelled',
            confirmed=True,
        )
        cancelled = self.read(view='detail', id=past)
        self.assertEqual(cancelled['status'], 'cancelled')
        self.assertGreaterEqual(len(cancelled['history']), 3)
        self.write(
            'trip.status',
            id=past,
            version=cancelled['version'],
            status='planning',
            confirmed=True,
        )

        dup = self.write(
            'trip.duplicate',
            id=past,
            copyDestinations=True,
            copyDays=True,
            copyNotes=True,
        )
        dup_detail = self.read(view='detail', id=dup)
        self.assertFalse(dup_detail['isShared'])
        self.assertEqual(dup_detail['status'], 'planning')
        self.assertEqual(dup_detail['dateCertainty'], 'unknown')
        self.assertIsNone(dup_detail['startDate'])

        # 8. Archive keeps trip out of active library without deleting (duplicate stays active)
        reopened = self.read(view='detail', id=past)
        self.write('trip.archive', id=past, version=reopened['version'], confirmed=True)
        active_matches = self.read(view='library', text='Vũng Tàu', archived=False)['trips']
        archived_matches = self.read(view='library', text='Vũng Tàu', archived=True)['trips']
        self.assertEqual([t['id'] for t in active_matches], [dup])
        self.assertEqual([t['id'] for t in archived_matches], [past])

    def test_m04_dream_to_full_plan_destination_reorder_duplicate_and_guards(self):
        # 1. Dream Trip with description, 3 destinations, logical day, private M03 Place
        trip = self.write(
            'trip.create',
            title='Hành trình mơ ước',
            description='Ghi chú ban đầu',
            tripKind='multi_destination',
            status='dreaming',
            dateCertainty='unknown',
            timeZone='Asia/Tokyo',
            destinations=[
                {'name': 'Kyoto', 'country': 'Japan', 'notes': 'Cố đô'},
                {'name': 'Osaka', 'country': 'Japan'},
                {'name': 'Tokyo', 'country': 'Japan'},
            ],
        )
        detail = lambda: self.read(view='detail', id=trip)
        dests = detail()['destinations']
        self.assertEqual([d['name'] for d in dests], ['Kyoto', 'Osaka', 'Tokyo'])

        # Reject duplicate IDs in reorder; allow valid reorder (Kyoto, Tokyo, Osaka)
        self.deny(
            self.write,
            'destination.reorder',
            id=trip,
            version=detail()['version'],
            ids=[dests[0]['id'], dests[0]['id']],
        )
        self.write(
            'destination.reorder',
            id=trip,
            version=detail()['version'],
            ids=[dests[0]['id'], dests[2]['id']],
        )
        self.assertEqual(
            [d['name'] for d in detail()['destinations']],
            ['Kyoto', 'Tokyo', 'Osaka'],
        )

        # Add logical day & activity with private Place + checklist + booking + expense + visit + event + media + diary
        self.write('day.save', id=trip, version=detail()['version'], title='Khám phá')
        day_id = detail()['days'][0]['id']
        place = self.place_write('place', name='Kyoto Secret Tea', categories=['cafe'], tags=[], details={})
        act = self.write(
            'activity.save',
            tripId=trip,
            dayId=day_id,
            title='Đi uống trà',
            activityType='place_visit',
            placeId=place,
            notes='Ghi chú hoạt động',
            durationMinutes=90,
            schedule=[
                False,
                '2027-10-01',
                None,
                'Asia/Tokyo',
                '2027-10-01T10:00:00',
                '2027-10-01T01:00:00Z',
                540,
                None,
                None,
                None,
            ],
        )
        unsched = self.write('activity.save', tripId=trip, title='Mua quà', notes='Ý tưởng tự do')

        # 2. Convert Dreaming -> Planning and confirm dates; preserve notes, order, day and place ref
        self.write(
            'trip.reschedule',
            id=trip,
            version=detail()['version'],
            startDate='2027-10-01',
            endDate='2027-10-02',
            mode='shift_by_offset',
            confirmed=True,
        )
        self.write('trip.status', id=trip, version=detail()['version'], status='planning', confirmed=True)
        after_plan = detail()
        self.assertEqual(after_plan['status'], 'planning')
        self.assertEqual(after_plan['description'], 'Ghi chú ban đầu')
        self.assertEqual([d['name'] for d in after_plan['destinations']], ['Kyoto', 'Tokyo', 'Osaka'])
        self.assertEqual(after_plan['days'][0]['title'], 'Khám phá')
        self.assertEqual(after_plan['days'][0]['calendarDate'], '2027-10-01')

        # Attach Calendar event, complete activity, record Visit, Booking, Document, Checklist, Expense, Media, Diary
        self.write('source.create', tripId=trip, id=act, version=1, confirmed=True)
        self.write('activity.status', tripId=trip, id=act, version=1, status='completed')
        self.write('source.visit', tripId=trip, id=act, version=2, date='2027-10-01', confirmed=True)
        booking = self.write(
            'service.save',
            tripId=trip,
            kind='booking',
            title='JR Pass',
            service_type='train',
            status='confirmed',
            private_reference='SECRET-REF-99',
            activities=[act],
        )
        self.write(
            'expense.create',
            tripId=trip,
            source=booking,
            title='Vé tàu thực tế',
            amount='120.00',
            currency='USD',
            date='2027-10-01',
            payer='self',
            confirmed=True,
        )
        checklist = self.write('list.create', tripId=trip, kind='packing', title='Vali mùa thu')
        keep_item = self.write(
            'item.save',
            tripId=trip,
            listId=checklist,
            title='Áo khoác',
            category='Trang phục',
            quantity=2,
            assignee=self.a,
            notes='Màu kem',
        )
        self.write('item.tick', tripId=trip, listId=checklist, id=keep_item, version=1, done=True)
        removed_item = self.write('item.save', tripId=trip, listId=checklist, title='Đã xóa')
        self.write('item.remove', tripId=trip, listId=checklist, id=removed_item, version=1)
        media = self.query(f"""SELECT app_internal.register_media(repeat('a',64),'{key()}',
            'Trip photo','image/png','media','{key()}',68,repeat('f',64))""")
        self.write('memory.attach', tripId=trip, source=media, confirmed=True)
        self.write('memory.write', tripId=trip, title='Nhật ký gốc', body='Nội dung', date='2027-10-01', confirmed=True)

        # 3. Owner duplicates trip with all options enabled (idempotent replay check)
        dup_cmd = key()
        dup_a = self.write(
            'trip.duplicate',
            cmd=dup_cmd,
            id=trip,
            title='Bản sao Nhật Bản',
            copyDestinations=True,
            copyItinerary=True,
            copyChecklists=True,
            copyNotes=True,
        )
        self.assertEqual(
            self.write(
                'trip.duplicate',
                cmd=dup_cmd,
                id=trip,
                title='Bản sao Nhật Bản',
                copyDestinations=True,
                copyItinerary=True,
                copyChecklists=True,
                copyNotes=True,
            ),
            dup_a,
        )
        da = self.read(view='detail', id=dup_a)
        self.assertEqual(da['title'], 'Bản sao Nhật Bản')
        self.assertEqual(da['status'], 'planning')
        self.assertEqual(da['dateCertainty'], 'unknown')
        self.assertIsNone(da['startDate'])
        self.assertFalse(da['isShared'])
        self.assertEqual(da['description'], 'Ghi chú ban đầu')
        self.assertEqual([d['name'] for d in da['destinations']], ['Kyoto', 'Tokyo', 'Osaka'])
        itin_a = self.read(view='itinerary', id=dup_a)
        self.assertEqual(len(itin_a['activities']), 2)
        copied_act = next(x for x in itin_a['activities'] if x['title'] == 'Đi uống trà')
        copied_unsched = next(x for x in itin_a['activities'] if x['title'] == 'Mua quà')
        self.assertEqual(copied_act['status'], 'planned')
        self.assertIsNone(copied_act['startLocal'])
        self.assertIsNone(copied_act['calendarLink'])
        self.assertEqual(copied_act['visits'], [])
        self.assertEqual(copied_act['notes'], 'Ghi chú hoạt động')
        self.assertEqual(copied_act['place']['id'], place)
        self.assertIsNone(copied_unsched['dayId'])
        # No services, documents, expenses or memories copied
        self.assertEqual(self.read(view='logistics', id=dup_a)['services'], [])
        self.assertEqual(self.read(view='logistics', id=dup_a)['documents'], [])
        prep_a = self.read(view='preparation', id=dup_a)
        self.assertEqual(prep_a['budget']['actual'], [])
        self.assertEqual(len(prep_a['lists']), 1)
        self.assertEqual(len(prep_a['lists'][0]['items']), 1)
        item_copy = prep_a['lists'][0]['items'][0]
        self.assertEqual(item_copy['title'], 'Áo khoác')
        self.assertEqual(item_copy['quantity'], 2)
        self.assertEqual(item_copy['notes'], 'Màu kem')
        self.assertFalse(item_copy['is_done'])
        self.assertIsNone(item_copy['assignee_id'])
        self.assertIsNone(item_copy['due_date'])
        self.assertIsNone(item_copy['related_id'])
        recap_a = self.read(view='recap', id=dup_a)
        self.assertEqual(recap_a['media'], [])
        self.assertEqual(recap_a['diaries'], [])
        self.assertEqual(recap_a['visits'], [])

        # 4. Duplicate with copyChecklists=False, copyNotes=False
        dup_minimal = self.write(
            'trip.duplicate',
            id=trip,
            copyDestinations=True,
            copyItinerary=False,
            copyChecklists=False,
            copyNotes=False,
        )
        self.assertEqual(self.read(view='detail', id=dup_minimal)['description'], '')
        self.assertEqual(self.read(view='itinerary', id=dup_minimal)['activities'], [])
        self.assertEqual(self.read(view='preparation', id=dup_minimal)['lists'], [])

        # 5. Grant B as editor -> B duplicates -> private to B, A's private Place NOT leaked
        self.write('trip.grant', id=trip, version=detail()['version'], role='editor', confirmed=True)
        dup_b = self.write('trip.duplicate', 'b', id=trip, copyDestinations=True, copyItinerary=True, copyChecklists=True)
        self.deny(self.read, 'a', view='detail', id=dup_b)
        itin_b = self.read('b', view='itinerary', id=dup_b)
        self.assertNotIn(place, str(itin_b))
        self.assertNotIn('Kyoto Secret Tea', str(itin_b))
        self.assertEqual(self.read('b', view='logistics', id=dup_b)['services'], [])
        self.assertEqual(self.read('b', view='preparation', id=dup_b)['budget']['actual'], [])
        self.assertEqual(unsched in [x['id'] for x in itin_b['activities']], False)

        # 6. Cancelled and Archived Trip guards block direct edits (EX-M04-39)
        self.write('trip.status', id=trip, version=detail()['version'], status='cancelled', confirmed=True)
        for who in ('a', 'b'):
            self.deny(self.write, 'trip.save', who, id=trip, version=detail()['version'], title='After cancel')
            self.deny(
                self.write,
                'trip.reschedule',
                who,
                id=trip,
                version=detail()['version'],
                startDate='2027-11-01',
                endDate='2027-11-02',
                mode='shift_by_offset',
                confirmed=True,
            )
            self.deny(self.write, 'destination.save', who, id=trip, version=detail()['version'], name='Nara')
            self.deny(self.write, 'destination.reorder', who, id=trip, version=detail()['version'], ids=[dests[0]['id']])
            self.deny(self.write, 'day.save', who, id=trip, version=detail()['version'], title='Extra day')

        # Reopen works, then archive blocks even trip.status until unarchived
        self.write('trip.status', id=trip, version=detail()['version'], status='planning', confirmed=True)
        self.write('trip.archive', id=trip, version=detail()['version'], confirmed=True)
        self.deny(self.write, 'trip.status', id=trip, version=detail()['version'], status='completed', confirmed=True)
        self.deny(self.write, 'trip.save', id=trip, version=detail()['version'], title='Archived edit')
        self.deny(self.write, 'destination.save', id=trip, version=detail()['version'], name='Archived dest')
