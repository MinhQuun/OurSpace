from integration_cases.travel_common import TravelCase, key


class TravelPreparationCases(TravelCase):
    def test_m04_checklist_progress_and_expense_ownership(self):
        trip=self.write('trip.create',title='Overseas',status='planning',dateCertainty='unknown')
        def read(who='a'):
            return self.read(who,view='preparation',id=trip)
        self.write('trip.grant',id=trip,version=1,role='editor',confirmed=True)
        group=self.write('list.create',tripId=trip,title='Bags',kind='packing')
        ids=[self.write('item.save',who,tripId=trip,listId=group,title=who,assignee=self.b)
             for who in ['a','b']]
        for who,item in zip(['a','b'],ids):
            self.write('item.tick',who,tripId=trip,listId=group,id=item,version=1,done=True)
        rows=read()['lists'][0]['items']
        self.assertTrue(all(x['is_done'] and x['assignee_id']==self.b for x in rows))
        self.assertEqual(self.read(view='detail',id=trip)['status'],'planning')
        self.deny(self.write,'item.tick','b',tripId=trip,listId=group,id=ids[0],version=1,done=False)
        self.write('item.remove',tripId=trip,listId=group,id=ids[0],version=2)
        self.write('item.restore',tripId=trip,listId=group,id=ids[0],version=3)
        other=self.write('trip.create',title='Next',status='planning',dateCertainty='unknown')
        self.write('list.copy',tripId=other,listId=group,items=ids,title='New',confirmed=True)
        copied=self.read(view='preparation',id=other)['lists'][0]['items']
        self.assertEqual(len(copied),2)
        self.assertTrue(all(not x['is_done'] and not x['assignee_id'] for x in copied))
        self.deny(self.write,'list.copy','b',tripId=trip,listId=copied[0]['checklist_id'],items=ids,title='Denied',confirmed=True)
        self.write('budget.save',tripId=trip,title='Hotel',amount='12.90',currency='USD')
        args=dict(tripId=trip,title='Restricted',amount='10.25',currency='USD',date='2027-01-01',
                  confirmed=True,payer='self',cmd=key())
        expense=self.write('expense.create',**args)
        self.assertEqual(self.write('expense.create',**args),expense)
        self.deny(self.write,'expense.create',**dict(args,cmd=key(),payer=self.b))
        self.deny(self.write,'expense.create',**dict(args,cmd=key(),amount='3.456'))
        self.deny(self.write,'expense.link','b',tripId=trip,expense=expense,confirmed=True)
        self.write('expense.create',**dict(args,cmd=key(),currency='JPY',amount='1000'))
        sources=[self.write('activity.save',tripId=trip,title='Cafe'),
                 self.write('service.save',tripId=trip,title='Ticket',kind='booking',service_type='flight')]
        for source in sources:
            self.write('expense.link',tripId=trip,source=source,expense=expense,confirmed=True)
        totals=read()['budget']['totals']
        self.assertEqual([(x['currency'],x['spent']) for x in totals],[('JPY','1000.00'),('USD','10.25')])
        self.assertEqual(totals[1]['remaining'],'2.65')
        self.assertEqual(self.query(f"SELECT count(*) FROM budget_savings.expense_sources WHERE expense_id='{expense}'"),'3')
        for table in ['expense_payments','expense_allocations']:
            self.assertEqual(self.query(f"SELECT amount FROM budget_savings.{table} WHERE expense_id='{expense}'"),'10.25')
        self.assertNotIn('Restricted',str(read('b')))
        self.assertNotIn('10.25',str(read('b')))
        self.assertEqual(read('b')['budget']['actual'],[])
        for source in [trip,*sources]:
            self.write('expense.unlink',tripId=trip,source=source,expense=expense,confirmed=True)
        self.assertEqual(len(read()['budget']['actual']),1)
        self.assertEqual(self.query(f"SELECT status FROM budget_savings.expenses WHERE id='{expense}'"),'confirmed')
