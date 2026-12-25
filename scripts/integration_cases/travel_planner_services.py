import json

from integration_cases.travel_common import TravelCase, key


class TravelServicesCases(TravelCase):
    def test_m04_logistics_booking_history_and_permissions(self):
        trip = self.write('trip.create',title='Trip',dateCertainty='confirmed',
                          startDate='2027-05-10',endDate='2027-05-12',status='planning')
        def detail():
            return self.read(view='detail',id=trip)
        def services(who='a'):
            return {s['id']:s for s in self.read(who,view='logistics',id=trip)['services']}
        acts = [self.write('activity.save',tripId=trip,title=name) for name in ['A','B']]
        booking = dict(kind='booking',tripId=trip,title='Outbound',service_type='train',
                       status='confirmed',private_reference='private-code',activities=acts,participants='both')
        cmd=key()
        ticket=self.write('service.save',cmd=cmd,**booking)
        self.assertEqual(ticket,self.write('service.save',cmd=cmd,**booking))
        self.assertEqual(set(services()[ticket]['activities']),set(acts))
        self.write('trip.grant',id=trip,version=detail()['version'],role='viewer',confirmed=True)
        self.assertNotIn('private-code',str(services('b')))
        self.deny(self.write,'service.save','b',**booking)
        leg=dict(tripId=trip,kind='transport',title='Across date line',service_type='plane',
                 departure='Tokyo',arrival='Los Angeles',starts_local='2027-05-10T18:00',
                 start_zone='Asia/Tokyo',start_offset=540,ends_local='2027-05-10T13:00',
                 end_zone='America/Los_Angeles',end_offset=-420,booking_id=ticket,activities=acts)
        first=self.write('service.save',**leg)
        self.write('service.save',**dict(leg,title='Another leg',booking_id=None))
        self.deny(self.write,'service.save',**dict(leg,ends_local='2027-05-10T01:00'))
        self.deny(self.write,'service.save',**dict(leg,start_offset=-60))
        stay=dict(tripId=trip,kind='stay',title='Room',service_type='hotel',starts_local='2027-05-10')
        self.deny(self.write,'service.save',**stay,ends_local='2027-05-09')
        self.deny(self.write,'service.save',**stay,ends_local='2027-05-10')
        self.write('service.save',**stay,ends_local='2027-05-11')
        self.write('service.save',**dict(stay,title='Second',starts_local='2027-05-11'),ends_local='2027-05-12')
        dates=dict(id=trip,startDate='2027-06-10',endDate='2027-06-12')
        preview=self.read(view='reschedule_preview',**dates)
        self.assertEqual((preview['transportCount'],preview['staysCount']),(2,2))
        self.assertEqual(preview['confirmedBookings'][0]['id'],ticket)
        self.write('trip.reschedule',**dates,version=detail()['version'],mode='shift_by_offset',confirmed=True)
        self.assertTrue(services()[ticket]['needs_provider_recheck'])
        self.assertEqual(services()[first]['starts_local'],leg['starts_local'])
        change=dict(booking,id=ticket,version=services()[ticket]['version'],status='cancelled',confirmed=True)
        self.write('service.save',**change)
        self.deny(self.write,'service.save',**change)
        self.assertIn('cancelled',str(detail()['history']))
        self.assertEqual(services()[first]['booking_id'],ticket)
        self.assertNotIn('private-code',str(self.read('b',view='detail',id=trip)))

    def test_m04_trip_document_reservation_and_grant_version(self):
        self.query(f"GRANT EXECUTE ON FUNCTION app_internal.trip_document(text,uuid,jsonb) TO {self.role}")
        trip = self.write('trip.create', title='Trip', status='planning', dateCertainty='unknown')
        self.write('trip.grant', id=trip, version=self.read(view='detail',id=trip)['version'],
                   role='viewer',confirmed=True)
        cmd = key()
        meta = dict(name='note.txt', tripId=trip, sha256='a'*64, size=3, mime='text/plain')

        def doc(op, who='a', **payload):
            data = json.dumps(dict(op=op, **payload))
            return json.loads(self.query(
                f"SET ROLE {self.role}; SELECT app_internal.trip_document(repeat('{who}',64),'{cmd}','{data}')"
            ))

        pending = doc('reserve', **meta)
        self.assertFalse(pending['ready'])
        self.assertEqual(doc('reserve', **meta), pending)
        self.deny(doc, 'reserve', **dict(meta, size=4))
        self.deny(doc, 'reserve', 'b', **meta)
        self.deny(doc, 'preview', id=pending['id'])
        self.assertEqual(self.read(view='logistics', id=trip)['documents'], [])
        saved = doc('finish', **meta)
        self.assertEqual(saved,doc('finish', **meta))
        self.assertTrue(saved['ready'])
        acl = dict(tripId=trip, id=saved['id'], access='preview', confirmed=True, version=1)
        self.deny(self.write,'document.access','b',**acl)
        self.write('document.access',**acl)
        self.deny(self.write,'document.access',**dict(acl,access='download'))
        self.assertEqual(doc('preview','b',id=saved['id'])['id'],saved['id'])
        self.deny(doc,'download','b',id=saved['id'])
        self.assertNotIn(saved['object_key'],str(self.read('b',view='logistics',id=trip)))
