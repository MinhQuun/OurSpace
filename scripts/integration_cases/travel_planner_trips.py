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
