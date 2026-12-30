"""M07 security-definer boundary under an unprivileged role on fresh synthetic data."""
from concurrent.futures import ThreadPoolExecutor
import json
import subprocess

from integration_cases.travel_common import TravelCase, key


class MoneyCase(TravelCase):
    def setUp(self):
        super().setUp()
        self.query(f"""GRANT EXECUTE ON FUNCTION
          app_internal.read_budget_savings(text,jsonb),
          app_internal.write_budget_savings(text,uuid,jsonb),
          app_internal.read_bucket_list(text,jsonb),
          app_internal.write_bucket_list(text,uuid,jsonb) TO {self.role}""")

    def money(self, op, who='a', cmd=None, module='budget_savings', **fields):
        data = json.dumps(dict(op=op, **fields)).replace("'", "''")
        return self.query(
            f"SET ROLE {self.role}; SELECT app_internal.write_{module}(repeat('{who}',64),'{cmd or key()}','{data}')"
        )

    def view(self, who='a', module='budget_savings', **fields):
        data = json.dumps(fields).replace("'", "''")
        return json.loads(self.query(
            f"SET ROLE {self.role}; SELECT app_internal.read_{module}(repeat('{who}',64),'{data}')"
        ))

    def fund(self, target, who='a'):
        return self.view(who, id=target)[0]

    def act(self, target, op, who='a', **fields):
        return self.money('fund.' + op, who, id=target,
                          version=self.fund(target, who)['version'], **fields)


class BudgetSavingsTests(MoneyCase):
    def test_m07_net_m03_visit_and_m04_multi_source_after_refund(self):
        def visit_read(who='a', **fields):
            return self.view(who, module='food_places', **fields)

        place = self.place_write('place', name='GS Cafe', categories=['cafe'], tags=[], details={})
        visit = self.place_write('visit', place=place, date='2026-12-01')
        trip = self.write('trip.save', title='Đi chơi', planningMode='quick', timeZone='Asia/Ho_Chi_Minh')
        expense = self.place_write('expense.create', target=visit, title='Lunch', amount='600000',
                                   currency='VND', date='2026-12-01', payer='self', confirmed=True)
        targets = [trip, self.write('activity.save',tripId=trip,title='Cafe'),
                   self.write('service.save',tripId=trip,title='Ticket',kind='booking',service_type='flight')]
        for target in targets:
            self.write('expense.link', tripId=trip, source=target, expense=expense, confirmed=True)
        self.money('budget.create',title='Trip',scope='trip',currency='VND',tripId=trip,
                   limitAmount='700000',periodStart='2026-12-01',periodEnd='2026-12-31')
        self.place_write('visit.grant',id=visit,version=1,role='editor',confirmed=True,
                         space=self.space,recipient=self.b)
        self.write('trip.grant', id=trip, version=self.read(view='detail',id=trip)['version'],
                   role='viewer',confirmed=True)
        def check(amount):
            summary = self.read(view='preparation',id=trip)['budget']
            self.assertEqual([(x['id'],x['amount']) for x in summary['actual']],[(expense,amount+'.00')])
            self.assertEqual(summary['totals'][0]['spent'], amount+'.00')
            self.assertEqual(self.read('b',view='preparation',id=trip)['budget']['actual'],[])
            visit_data = visit_read(view='expenses',target=visit)
            self.assertEqual(visit_data['totals'],[dict(currency='VND',amount=amount+'.00')])
            self.assertEqual(visit_data['expenses'][0]['amount'],amount+'.00')
            self.assertEqual(visit_read('b',view='expenses',target=visit)['totals'],[])
            self.assertEqual(visit_read(view='discover')['insights']['spending'],visit_data['totals'])
            self.assertEqual(self.view(view='budgets')[0]['actualNet'],amount)
            entry = self.view(view='expenses',id=expense)[0]
            self.assertEqual(entry['tripIds'],[trip])
            self.assertEqual(len(entry['sources']),4)
            self.assertEqual(entry['amount'],'600000')
            self.assertEqual(entry['netAmount'],amount)
        check('600000')
        self.money('refund.create', expenseId=expense, amount='100000', date='2027-01-05',
                   refundedTo=self.a, reason='Return', allocations=[dict(accountId=self.a,amount='100000')])
        check('500000')
        self.money('adjustment.create', expenseId=expense, deltaAmount='20000', paidBy=self.a,
                   reason='Correction', allocationsDelta=[dict(accountId=self.a,amount='20000')])
        check('520000')
        self.write('trip.trash', tripId=trip, version=self.read(view='detail',id=trip)['version'], confirmed=True)
        self.place_write('visit.delete',id=visit,version=2,confirmed=True)
        row = self.view(view='expenses',id=expense)[0]
        self.assertEqual(row['tripIds'], [])
        self.assertEqual(row['netAmount'],'520000')
        self.assertGreaterEqual(row['unavailableSourceCount'],2)
        self.assertEqual(self.view('b',view='expenses'),[])

    def test_m07_trip_visit_indirect_usage_and_precision(self):
        trip = self.write('trip.create',title='Trip',status='planning',dateCertainty='unknown')
        place = self.place_write('place',name='Cafe',categories=['cafe'],tags=[],details={})
        act = self.write('activity.save',tripId=trip,title='Cafe',placeId=place)
        self.write('activity.status',tripId=trip,id=act,version=1,status='completed')
        self.write('source.visit',id=act,tripId=trip,version=2,date='2026-01-01',confirmed=True)
        visit = self.read(view='sourceOptions',id=act)['visits'][0]['id']
        base = dict(title='Cafe',amount='10.50',currency='JPY',date='2026-01-01',payer='self',confirmed=True)
        self.deny(self.write,'expense.create',tripId=trip,**base)
        self.deny(self.place_write,'expense.create',target=visit,**dict(base,currency='VND'))
        exp = self.write('expense.create',tripId=trip,source=visit,**dict(base,amount='1000'))
        self.money('budget.create',title='Trip',scope='trip',currency='JPY',tripId=trip,
                   limitAmount='1200',periodStart='2026-01-01',periodEnd='2026-01-31')
        self.assertEqual(self.view(view='budgets')[0]['expenseIds'],[exp])
        self.assertEqual(self.view(view='expenses')[0]['tripIds'],[trip])
        self.write('source.unvisit', id=act,tripId=trip,version=2,confirmed=True)
        self.assertEqual(self.view(view='budgets')[0]['expenseIds'],[])
        self.assertEqual(self.view(view='expenses')[0]['tripIds'],[])
        self.assertEqual(self.view(view='expenses')[0]['netAmount'],'1000')

    def test_m07_expense_validation_limits_duplicates_and_void(self):
        base = dict(title='Receipt', currency='VND', amount='600000', spentOn='2026-12-26',
                    payments=[dict(accountId=self.a, amount='600000')],
                    participants=[dict(accountId=self.a)])
        for invalid in [dict(title='  '),dict(amount='0'),dict(amount='-1'),dict(currency=''),
                        dict(payments=[]),dict(currency=None),dict(spentOn='infinity')]:
            self.deny(self.money, 'expense.create', **dict(base, **invalid))
        self.assertEqual(self.view(view='expenses'), [])
        draft = self.money('expense.create', **dict(base, draft=True, payments=[]))
        self.assertEqual(self.view(view='expenses',id=draft)[0]['status'],'draft')
        self.deny(self.money,'expense.submit',id=draft,version=1)
        exp = self.money('expense.create', **base)
        duplicate = self.money('expense.create', **base)
        self.assertNotEqual(exp, duplicate)
        self.assertTrue(self.view(view='expenses',id=exp)[0]['duplicateWarning'])
        self.money('expense.void',id=duplicate,version=1,reason='Duplicate')
        self.assertEqual(self.view(view='expenses',id=duplicate)[0]['status'],'void')
        self.deny(self.money,'refund.create',expenseId=exp,refundedTo=self.a,reason='Excess',
                  amount='600001',allocations=[dict(accountId=self.a,amount='600001')])
        self.money('refund.create',expenseId=exp,refundedTo=self.a,reason='Fee retained',
                   amount='580000',allocations=[dict(accountId=self.a,amount='580000')])
        self.assertEqual(self.view(view='multi_currency_summary')['originals'],
                         [dict(currency='VND',total='20000',expenseCount=1)])
        self.money('refund.create',expenseId=exp,refundedTo=self.a,reason='Fee returned',
                   amount='20000',allocations=[dict(accountId=self.a,amount='20000')])
        row = self.view(view='expenses',id=exp)[0]
        self.assertEqual((row['amount'],row['netAmount'],row['status']),('600000','0','confirmed'))

    def test_m07_outstanding_and_frozen_cutoff(self):
        exp = self.money('expense.create', title='Frozen', amount='1000000', currency='VND',
                         spentOn='2026-12-25', payments=[dict(accountId=self.a, amount='1000000')],
                         participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.money('expense.grant', id=exp, version=1, recipient=self.b, space=self.space, role='viewer')
        self.money('expense.approve', 'b', id=exp, version=2)
        data = dict(receiverId=self.a, amount='300000', currency='VND', expenseId=exp)
        for wrong in [dict(amount='500001'), dict(currency='JPY'), dict(method='cross_currency')]:
            self.deny(self.money, 'settlement.create', 'b', **dict(data, **wrong))
        pending = [self.money('settlement.create', 'b', **data) for _ in range(2)]
        with ThreadPoolExecutor(2) as pool:
            results = [pool.submit(self.money, 'settlement.confirm', id=st, version=1) for st in pending]
        self.assertEqual(sum(r.exception() is None for r in results), 1)
        self.assertEqual(self.view(view='balances')[0]['lines'][0]['remaining'], '200000')
        self.assertEqual(self.view('b', view='balances')[0]['lines'][0]['remaining'], '-200000')
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
            VALUES ('{self.space}','{self.a}',clock_timestamp()-interval '5 days');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        # Imported late records are not grandfathered by a status alone.
        self.assertEqual(self.view('b', view='expenses'), [])
        self.deny(self.view, 'b', view='expenses', id=exp)
        self.deny(self.money, 'settlement.create', 'b', **dict(data, amount='100000'))
        self.assertEqual(self.view('b', view='settlements'), [])
        self.assertEqual(self.view('b', view='balances'), [])

    def test_m07_edit_approval_party_and_metadata_race(self):
        outsider = key()
        self.query(f"INSERT INTO account_platform.accounts(id,state) VALUES('{outsider}','active')")
        data = dict(title="Race", currency='VND', amount='600000', spentOn='2026-12-26',
                    payments=[dict(accountId=self.a, amount='600000')],
                    participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.deny(self.money, 'expense.create', **dict(data, participants=[dict(accountId=outsider)]))
        self.deny(self.money, 'expense.create',
                  **dict(data, payments=[dict(accountId=outsider, amount='600000')]))
        exp = self.money('expense.create', **data)
        self.money('expense.grant', id=exp, version=1, space=self.space, recipient=self.b, role='editor')
        self.deny(self.money, 'expense.edit', id=exp, version=2, amount='900000')
        trip = self.write('trip.save', title='Trip', planningMode='quick', timeZone='Asia/Ho_Chi_Minh')
        self.money('expense.source.link', id=exp, version=2, sourceId=trip)
        other = self.view('b', view='expenses', id=exp)[0]
        self.assertTrue(other['myPendingApproval'])
        self.assertEqual(other['sources'], [])
        self.assertEqual(other['unavailableSourceCount'], 0)
        self.assertNotIn(trip, json.dumps(other))
        self.deny(self.money, 'expense.source.unlink', 'b', id=exp, version=3, sourceId=trip)
        edit = dict(data, amount='900000', payments=[dict(accountId=self.a, amount='900000')])
        with ThreadPoolExecutor(2) as pool:
            results = [pool.submit(self.money, 'expense.edit', id=exp, version=3, **edit),
                       pool.submit(self.money, 'expense.approve', 'b', id=exp, version=3)]
        self.assertEqual(sum(r.exception() is None for r in results), 1)
        final = self.view('b', view='expenses', id=exp)[0]
        self.assertEqual(final['version'], 4)
        self.assertIn((final['status'], final['amount']), [('confirmed','600000'),('pending','900000')])
        for res in results:
            if res.exception():
                self.assertIn('stale version', res.exception().stderr)
        # B paid the full amount for A. A cannot sign the payment on B's behalf.
        payer = self.money('expense.create', **dict(data, participants=[dict(accountId=self.a)],
                            payments=[dict(accountId=self.b, amount='600000')]))
        self.assertEqual(self.view(view='expenses', id=payer)[0]['status'], 'pending')
        self.money('expense.grant', id=payer, version=1, recipient=self.b, space=self.space, role='viewer')
        self.money('expense.approve', 'b', id=payer, version=2)
        self.assertEqual(self.view(view='expenses', id=payer)[0]['status'], 'confirmed')

    def test_m07_adjustment_refund_grant_and_remaining_race(self):
        exp = self.money('expense.create', title='Adjustment', currency='VND', amount='600000',
                         spentOn='2026-12-26', payments=[dict(accountId=self.a, amount='600000')],
                         participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.money('expense.grant', id=exp, version=1, recipient=self.b, space=self.space, role='viewer')
        self.money('expense.approve', 'b', id=exp, version=2)
        def net(who):
            return self.view(who, view='balances')[0]['net']
        adjust = dict(expenseId=exp, deltaAmount='100000', reason='Ticket', paidBy=self.a, version=3,
                      allocationsDelta=[dict(accountId=p, amount='50000') for p in (self.a, self.b)])
        self.deny(self.money, 'adjustment.create', 'b', **adjust)
        self.deny(self.money, 'adjustment.create', **dict(adjust, paidBy=key()))
        adj = self.money('adjustment.create', **adjust)
        self.assertEqual(net('a'), '300000')
        self.deny(self.money, 'adjustment.approve', id=adj)
        self.money('adjustment.approve', 'b', id=adj, reason='Đồng ý')
        self.assertEqual([net('a'), net('b')], ['350000', '-350000'])
        history = self.view(view='expenses', id=exp)[0]['history'][0]
        self.assertEqual(history['reason'], 'Đồng ý')
        self.assertEqual(history['after']['netAmount'], '700000.00')
        self.assertEqual(len(history['after']['decisions']), 2)
        data = dict(expenseId=exp, amount='500000', reason='Partial', refundedTo=self.a,
                    allocations=[dict(accountId=p, amount='250000') for p in (self.a, self.b)])
        self.deny(self.money, 'refund.create', **dict(data, refundedTo=key()))
        self.deny(self.money, 'refund.create', **dict(data, allocations=[
            dict(accountId=self.a, amount='600000'), dict(accountId=self.b, amount='-100000')]))
        first, second = [self.money('refund.create', **data) for _ in range(2)]
        with ThreadPoolExecutor(2) as pool:
            results = [pool.submit(self.money, 'refund.approve', 'b', id=i) for i in (first,second)]
        self.assertEqual(sum(r.exception() is None for r in results), 1)
        self.assertEqual([net('a'),net('b')], ['100000','-100000'])
        self.assertEqual(self.view(view='expenses')[0]['netAmount'], '200000')
        pending = self.money('refund.create', **dict(data, amount='100000',
                             allocations=[dict(accountId=self.a, amount='100000')]))
        grant = self.view(view='expenses')[0]['grantId']
        self.money('expense.revoke', id=exp, version=3, grant=grant)
        self.deny(self.money, 'refund.approve', 'b', id=pending)
        self.assertEqual(self.view(view='expenses')[0]['netAmount'], '200000')

    def check_export_after_disconnect(self, deleted):
        def expense(title,amount):
            return self.money('expense.create',title=title,amount=amount,currency='VND',
                spentOn='2026-12-26',splitMethod='equal',payments=[dict(accountId=self.a, amount=amount)],
                participants=[dict(accountId=self.a)])
        private=expense('Private','400000')
        shared=expense('Shared','600000')
        self.money('expense.grant',id=shared,version=1,space=self.space,recipient=self.b,role='viewer')
        self.assertEqual(len(self.view('b',view='expenses')),1)
        cmd = key()
        job=self.money('export.create',cmd=cmd,scope='shared',confirmed=True)
        self.assertEqual([x['id'] for x in self.view(view='download',id=job)['items']],[shared])
        if deleted:
            self.query(f"UPDATE account_platform.accounts SET state='deleted' WHERE id='{self.b}'")
        else:
            self.query(f"""BEGIN; INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
                VALUES ('{self.space}','{self.a}',clock_timestamp()-interval '31 days');
                UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
                UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
                UPDATE account_platform.couple_spaces SET state='closed' WHERE id='{self.space}';COMMIT;""")
        if deleted:
            self.deny(self.view,'b',view='expenses')
        else:
            self.assertEqual(self.view('b',view='expenses'),[])
        self.deny(self.view,view='download',id=job)
        self.deny(self.money,'export.create',scope='shared',confirmed=True)
        self.deny(self.money,'export.create',cmd=cmd,scope='shared',confirmed=True)
        self.deny(self.view,view='expenses',id=shared)
        workspace = self.view(view='workspace')
        self.assertEqual([e['id'] for e in workspace['expenses']], [private])
        self.assertIsNone(workspace['context']['partner'])
        self.assertEqual(workspace['permissions'], [])
        self.assertEqual(workspace['exports'], [])
        self.assertNotIn(shared, json.dumps(workspace))
        own=self.money('export.create',scope='personal',confirmed=True)
        self.assertEqual([x['id'] for x in self.view(view='download',id=own)['items']],[private])

    def test_m07_op03_stale_forms_fx_and_replay_after_delete(self):
        config = dict(title='Budget',scope='monthly',limitAmount='1000000',currency='VND',
                      periodStart='2028-02-01',periodEnd='2028-02-29')
        budget = self.money('budget.create',**config)
        rule = dict(title='Bill', currency='VND', amount='100', cadence='monthly', intervalCount=1,
                    dayOfMonth=1, anchorDate='2028-02-01', timezone='Asia/Ho_Chi_Minh')
        recurring = self.money('recurring.create',**rule)
        for item in (budget,recurring):
            self.query(f"""GRANT EXECUTE ON FUNCTION app_internal.issue_resource_grant(
                text,uuid,uuid,uuid,uuid,text,bigint,boolean) TO {self.role};
                SET ROLE {self.role}; SELECT app_internal.issue_resource_grant(
                repeat('a',64),gen_random_uuid(),'{item}','{self.space}','{self.b}','viewer',1,true)""")
        candidate = self.money('recurring.generate',id=recurring,periodDate='2028-02-01')
        shared_space = self.money('space.create',title='Shared',defaultCurrency='VND')
        self.money('space.grant',id=shared_space,version=1,recipient=self.b,space=self.space,role='viewer')
        fx = dict(receiverId=self.b,amount='2000',currency='JPY',receivedCurrency='VND',
                  receivedAmount='339900',fxRate='170',fxEffectiveDate='2026-12-26',fxSource='A/B',
                  fxFee='100',fxRemainder='0',acceptFx=True)
        cmd = key()
        self.money('settlement.create_cross_currency',cmd=cmd,**fx)
        self.assertEqual(len(self.view(view='settlements')),1)
        count = self.query("SELECT count(*) FROM app_internal.command_receipts WHERE module='M07'")
        self.query(f"UPDATE account_platform.accounts SET state='deleted' WHERE id='{self.b}'")
        self.deny(self.money,'settlement.create_cross_currency',**fx)
        self.deny(self.money,'settlement.create_cross_currency',cmd=cmd,**fx)
        self.assertEqual(self.view(view='settlements'),[])
        self.deny(self.money,'space.archive',id=shared_space,version=2)
        self.deny(self.money,'budget.edit',id=budget,version=2,**config)
        self.deny(self.money,'budget.close',id=budget,version=2)
        self.deny(self.money,'budget.archive',id=budget,version=2)
        self.deny(self.money,'recurring.create',**rule,participants=[dict(accountId=self.a),dict(accountId=self.b)])
        self.deny(self.money,'recurring.generate',id=recurring,periodDate='2028-03-01')
        self.deny(self.money,'recurring.pause',id=recurring,version=2)
        self.deny(self.money,'recurring.confirm',id=candidate)
        self.deny(self.money,'recurring.skip',id=candidate)
        self.assertEqual(self.query("SELECT count(*) FROM app_internal.command_receipts WHERE module='M07'"),count)
        self.assertEqual(self.query("SELECT count(*) FROM budget_savings.expenses"),'0')
        self.assertEqual(self.query("SELECT count(*) FROM budget_savings.settlements"),'1')
        self.assertEqual(self.query("SELECT status FROM budget_savings.recurring_candidates"),'pending')
        self.assertEqual(self.query("SELECT status FROM budget_savings.budgets"),'active')
        self.assertEqual(self.query("SELECT state FROM budget_savings.spaces"),'active')

    def test_m07_draft_submit_uses_saved_inputs_and_live_pair(self):
        def draft(method, values):
            return self.money('expense.create',title='Booking',amount='1000000',currency='VND',
                              spentOn='2026-12-26',splitMethod=method,draft=True,
                              payments=[dict(accountId=self.a,amount='1000000')],
                              participants=[dict(accountId=who,value=value)
                                            for who,value in zip((self.a,self.b),values)])
        for method, values in [('percentage',('70','30')),('weighted',('7','3'))]:
            item = draft(method,values)
            submit = dict(id=item,version=1,cmd=key())
            self.money('expense.submit',**submit)
            self.money('expense.submit',**submit)
            entry = self.view(view='expenses',id=item)[0]
            self.assertEqual(entry['status'],'pending')
            self.assertEqual(sorted(x['amount'] for x in entry['allocations']),['300000','700000'])
            self.assertEqual(self.view('b',view='balances'),[])
        item = draft('weighted',('1','1'))
        self.query(f"UPDATE account_platform.accounts SET state='deleted' WHERE id='{self.b}'")
        self.deny(self.money,'expense.submit',id=item,version=1)
        self.assertEqual(self.view(view='expenses',id=item)[0]['status'],'draft')

    def test_m07_op03_closed_pair_personal_only(self):
        self.check_export_after_disconnect(False)

    def test_m07_op03_deleted_member_personal_only(self):
        self.check_export_after_disconnect(True)

    def test_m07_export_scope_revocation_trash_and_restore(self):
        def expense(title, amount):
            return self.money('expense.create', title=title, amount=amount, currency='VND',
                              spentOn='2026-12-26', splitMethod='equal',
                              payments=[dict(accountId=self.a, amount=amount)],
                              participants=[dict(accountId=self.a)])

        private = expense('GS-11 private', '400000')
        shared = expense('GS-11 shared', '600000')
        self.money('expense.grant', id=shared, version=1, space=self.space, recipient=self.b, role='viewer')
        self.deny(self.money, 'expense.trash', 'b', id=shared, version=2, reason='no')
        w = self.view(view='workspace')
        self.assertEqual(len(w['permissions']), 1)
        permission = w['permissions'][0]
        self.deny(self.money, 'export.permission', 'b', **dict(permission, allowed=True), version=2)
        self.deny(self.money, 'export.create', scope='shared')
        job = self.money('export.create', scope='personal', confirmed=True)
        self.deny(self.view, 'b', view='download', id=job)
        self.assertEqual([x['id'] for x in self.view(view='download', id=job)['items']], [private])

        def request():
            return self.money('export.create', 'b', scope='shared', confirmed=True)

        before = request()
        self.money('export.permission', **dict(permission, allowed=True), version=2)
        self.assertEqual(self.view('b', view='download', id=before)['items'], [])
        after = request()
        items = self.view('b', view='download', id=after)['items']
        self.assertEqual([(x['id'], x['amount']) for x in items], [(shared, '600000')])
        for hidden in [private, '400000', self.a, self.b, 'receipt']:
            self.assertNotIn(hidden, json.dumps(items))
        self.deny(self.money, 'export.permission', **dict(permission, allowed=False), version=2)
        perm = self.view(view='workspace')['permissions'][0]
        self.money('export.permission', **dict(perm, allowed=False), version=2)
        self.deny(self.view, 'b', view='download', id=after)
        perm = self.view(view='workspace')['permissions'][0]
        self.money('export.permission', **dict(perm, allowed=True), version=2)
        self.deny(self.view, 'b', view='download', id=after)
        current = request()
        self.money('expense.revoke', id=shared, version=2, grant=permission['grant'])
        self.deny(self.view, 'b', view='download', id=current)
        trip = self.write('trip.save', title='Trip', planningMode='quick', timeZone='Asia/Ho_Chi_Minh')
        self.money('expense.source.link', id=private, version=1, sourceId=trip)
        self.deny(self.money, 'expense.trash', id=private, version=1, reason='stale')
        self.money('expense.trash', id=private, version=2, reason='test')
        self.deny(self.view, view='expenses', id=private)
        self.deny(self.view, view='download', id=job)
        trash = self.view(view='workspace')['trash'][0]['id']
        self.assertEqual(self.view('b', view='workspace')['trash'], [])
        self.assertEqual(self.query(f"""SELECT expires_at-trashed_at>=interval '720 hours'
            FROM account_platform.trashed_items WHERE id='{trash}'"""), 't')
        self.deny(self.money, 'expense.restore', 'b', id=trash)
        restore = dict(op='expense.restore', id=trash, cmd=key())
        self.assertEqual(self.money(**restore), private)
        self.assertEqual(self.money(**restore), private)
        self.deny(self.money, 'expense.restore', id=trash)
        restored = self.view(view='expenses', id=private)[0]
        self.assertEqual(restored['tripIds'], [trip])
        self.assertEqual(restored['netAmount'], '400000')
        self.assertEqual(restored['history'][0]['action'], 'trash.restored')
        self.assertEqual(len(self.view(view='expenses')), 2)

    def test_m07_money_spaces_acl_does_not_leak_private_funds(self):
        space_id = self.money('space.create', title='Không gian chung', defaultCurrency='VND')
        self.assertEqual(self.view('b', view='spaces'), [])
        fund_id = self.money('fund.create', title='Quỹ riêng trong space', spaceId=space_id,
                             target='5000000', opening='1000000', currency='VND')
        # Sharing the space must NOT auto-share the private fund inside it (BR-M07-03).
        sp = self.view('a', view='spaces')[0]
        self.money('space.grant', id=space_id, version=sp['version'],
                   space=self.space, recipient=self.b, role='viewer')
        self.assertEqual(len(self.view('b', view='spaces')), 1)
        self.assertEqual(self.view('b'), [])
        self.assertEqual(self.view('b', spaceId=space_id), [])
        self.deny(self.view, 'b', id=fund_id)
        # B cannot create a fund inside A's space.
        self.deny(self.money, 'fund.create', 'b', title='Sneak', spaceId=space_id,
                  target='1000', currency='VND')
        # Revoke space hides it from B.
        sp_after = self.view('a', view='spaces')[0]
        self.money('space.revoke', id=space_id, version=sp_after['version'], grant=sp_after['grantId'])
        self.assertEqual(self.view('b', view='spaces'), [])

    def test_m07_savings_m06_s04_s08_and_trip_links(self):
        goal = self.money('goal.create', module='bucket_list', title='Đi chơi',
                          method='checklist', criteria='Xong', activate=True)
        goal2 = self.money('goal.create', module='bucket_list', title='Quỹ phụ',
                           method='checklist', criteria='Xong', activate=True)
        def bucket(op, item=goal, **fields):
            version = self.view(module='bucket_list', id=item)[0]['version']
            self.money(op, module='bucket_list', id=item, version=version, **fields)

        bucket('grant', space=self.space, recipient=self.b, role='viewer')
        data = dict(title='Quỹ', target='5000000', opening='2000000', currency='VND')
        fund = self.money('fund.create', **data)
        self.assertEqual(self.view('b'), [])
        self.deny(self.view, 'b', id=fund)
        link_cmd = key()
        link_req = dict(op='fund.link', id=fund, version=self.fund(fund)['version'], source=goal, cmd=link_cmd)
        self.money(**link_req)
        self.money(**link_req)
        # Same fund linked to a second M06 goal does not duplicate balance (BR-M06-49, EX-M06-32).
        self.act(fund, 'link', source=goal2)
        def progress(who='a', source=goal):
            return self.view(who, view='progress', source=source)
        self.assertIsNone(progress('b'))
        self.assertEqual(progress()['balance'], '2000000')
        self.assertEqual(progress()['target'], '5000000')
        self.assertEqual(progress(source=goal2)['fundId'], fund)
        self.assertEqual(set(progress()), {'fundId', 'target', 'balance', 'updatedAt', 'currency', 'state'})
        # Also link M04 Trip without creating a second balance (AC-M07-59).
        trip = self.write('trip.save', title='Chuyến Nhật', planningMode='quick',
                          timeZone='Asia/Ho_Chi_Minh')
        self.act(fund, 'link', source=trip)
        self.assertEqual(progress(source=trip)['balance'], '2000000')
        self.assertEqual(self.query("SELECT count(*) FROM budget_savings.funds"), '1')

        self.act(fund, 'grant', space=self.space, recipient=self.b, role='editor')
        self.assertEqual(progress('b')['balance'], '2000000')
        for kind, amount, before, after in [
            ('contribution', '500000', '2000000', '2500000'),
            ('withdrawal', '300000', '2500000', '2200000'),
            ('adjustment', '-200000', '2200000', '2000000')
        ]:
            request = dict(id=fund, version=self.fund(fund)['version'], cmd=key(),
                           currency='VND', kind=kind, amount=amount, reason='private memo')
            self.money('fund.propose', **request)
            self.money('fund.propose', **request)
            self.assertEqual(progress('b')['balance'], before)
            pending = self.fund(fund, 'b')
            movement = pending['movements'][0]['id']
            self.deny(self.act, fund, 'confirm', movement=movement)
            confirmation = dict(id=fund, version=pending['version'], movement=movement, cmd=key())
            self.money('fund.confirm', 'b', **confirmation)
            self.money('fund.confirm', 'b', **confirmation)
            self.assertEqual(progress('b')['balance'], after)
            self.assertEqual(progress(source=goal2)['balance'], after)
            self.assertNotIn('private memo', json.dumps(progress('b')))
        # Reverse a confirmed contribution with audit trail.
        contrib_id = next(m['id'] for m in self.fund(fund)['movements'] if m['kind'] == 'contribution')
        self.act(fund, 'correct_movement', movement=contrib_id, reason='Nhập sai số tiền')
        pending_rev = self.fund(fund, 'b')
        rev_id = pending_rev['movements'][0]['id']
        self.assertEqual(pending_rev['movements'][0]['reversesMovementId'], contrib_id)
        self.money('fund.confirm', 'b', id=fund, version=pending_rev['version'], movement=rev_id)
        self.assertEqual(progress('b')['balance'], '1500000')
        self.assertEqual(len(self.fund(fund)['movements']), 4)
        self.assertEqual(self.query('SELECT count(*) FROM budget_savings.expenses'), '0')

        prior = self.fund(fund)
        self.act(fund, 'revoke', grant=prior['grantId'])
        self.assertIsNone(progress('b'))
        self.deny(self.money, 'fund.propose', 'b', id=fund, version=prior['version'],
                  kind='withdrawal', currency='VND', amount='1')
        self.deny(self.view, 'b', id=fund)
        bucket('trash')
        self.deny(progress)
        self.assertEqual(self.fund(fund)['balance'], '1500000')
        bucket('restore')
        self.assertEqual(progress()['balance'], '1500000')
        self.deny(progress, 'b')
        self.assertEqual(self.query("SELECT count(*) FROM budget_savings.fund_links"), '3')

    def test_m07_gs06_withdrawal_linked_to_expense_no_double_spend(self):
        # GS-06: Fund 30,000,000 VND, withdraw 5,000,000 linked to confirmed ticket Expense 5,000,000.
        expense = key()
        self.query(f"""INSERT INTO account_platform.resources(id,module,kind,owner_id)
            VALUES ('{expense}','M07','expense','{self.a}');
          INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,notes)
            VALUES ('{expense}','Vé máy bay',5000000,'VND','2026-12-26','{self.a}','confirmed','');
          INSERT INTO budget_savings.expense_payments VALUES ('{expense}','{self.a}',5000000);
          INSERT INTO budget_savings.expense_allocations VALUES ('{expense}','{self.a}',5000000);""")
        fund = self.money('fund.create', title='Quỹ Nhật', target='30000000',
                          opening='30000000', currency='VND')
        self.assertEqual(self.fund(fund)['state'], 'reached')
        self.act(fund, 'propose', kind='withdrawal', amount='5000000',
                 currency='VND', reason='Mua vé', expense=expense)
        movement = self.fund(fund)['movements'][0]['id']
        self.act(fund, 'confirm', movement=movement)
        f = self.fund(fund)
        self.assertEqual(f['balance'], '25000000')
        # Dropping below target automatically leaves 'reached' -> 'active' (§5.3).
        self.assertEqual(f['state'], 'active')
        self.assertEqual(f['movements'][0]['expense'], expense)
        self.assertEqual(self.query("SELECT sum(amount)::text FROM budget_savings.expenses"), '5000000.00')
        self.assertEqual(self.query("SELECT count(*) FROM budget_savings.expenses"), '1')

    def test_m07_shared_budget_only_counts_shared_expenses_and_rechecks_closed_acl(self):
        def expense(who, value, pending=False):
            person = self.a if who == 'a' else self.b
            parts = [dict(accountId=person)]
            if pending:
                parts.append(dict(accountId=self.a))
            return self.money('expense.create',who,title='Test',amount=value,currency='VND',
                              spentOn='2026-12-05',payments=[dict(accountId=person,amount=value)],
                              participants=parts)
        def share(item):
            self.money('expense.grant','b',id=item,version=1,recipient=self.a,space=self.space,role='viewer')
            return self.view('b',view='expenses',id=item)[0]['grantId']
        private_a = expense('a','400000')
        private_b = expense('b','700000')
        public = expense('b','600000')
        share(public)
        pending = expense('b','200000',True)
        grant = share(pending)
        budget = self.money('budget.create',title='Tháng 12',scope='monthly',currency='VND',
                            limitAmount='750000',periodStart='2026-12-01',periodEnd='2026-12-31')
        def read(who):
            return self.view(who,view='budgets')[0]
        self.assertEqual(self.view('b',view='budgets'),[])
        self.assertEqual(read('a')['actualNet'],'1000000')
        self.query(f"""GRANT EXECUTE ON FUNCTION app_internal.issue_resource_grant(
          text,uuid,uuid,uuid,uuid,text,bigint,boolean) TO {self.role};
          SET ROLE {self.role}; SELECT app_internal.issue_resource_grant(
          repeat('a',64),gen_random_uuid(),'{budget}','{self.space}','{self.b}','viewer',1,true)""")
        for who in ['a','b']:
            item = read(who)
            self.assertTrue(item['shared'])
            self.assertEqual(item['expenseIds'],[public])
            self.assertEqual(item['expenseCount'],1)
            self.assertEqual(item['actualNet'],'600000')
            self.assertEqual(item['pendingAmount'],'200000')
            self.assertEqual(item['alertState'],'warning_80')
            self.assertNotIn(private_a,json.dumps(item))
            self.assertNotIn(private_b,json.dumps(item))
        self.deny(self.money,'budget.close','b',id=budget,version=2)
        self.money('budget.close',id=budget,version=2)
        self.assertEqual(read('a')['closedSnapshot']['pendingAmount'],'200000')
        self.assertIsNone(read('b')['closedSnapshot'])
        self.money('expense.revoke','b',id=pending,version=2,grant=grant)
        self.assertIsNone(read('a')['closedSnapshot'])
        self.assertEqual(read('a')['pendingAmount'],'0')
        self.assertEqual(read('b')['pendingAmount'],'0')

    def test_m07_fund_contributors_archive_and_target_history(self):
        f = self.money('fund.create',title='Quỹ',target='5000000',opening='2000000',currency='VND')
        self.act(f,'grant',space=self.space,recipient=self.b,role='editor')
        for who, other, kind, amount, balance in [
            ('a','b','contribution','1500000','3500000'),
            ('b','a','contribution','2500000','6000000'),
            ('a','b','withdrawal','500000','5500000'),
            ('b','a','target','7000000','5500000')
        ]:
            prior = self.fund(f)
            self.act(f,'propose',who,kind=kind,currency='VND',amount=amount,reason='Tháng 12')
            proposed = self.fund(f,other)
            self.assertEqual(proposed['balance'],prior['balance'])
            self.assertEqual(proposed['target'],prior['target'])
            self.act(f,'confirm',other,movement=proposed['movements'][0]['id'])
            updated = self.fund(f)
            self.assertEqual(updated['balance'],balance)
            self.assertEqual(updated['state'], 'reached' if int(balance)>=int(updated['target']) else 'active')
        self.assertEqual(updated['history'][0]['before'],'5000000')
        self.assertEqual(updated['history'][0]['after'],'7000000')
        self.deny(self.act,f,'state','b',state='archived')
        self.deny(self.act,f,'delete')
        self.act(f,'state',state='archived')
        self.deny(self.act,f,'propose',kind='withdrawal',amount='1',currency='VND')
        for who in ['a','b']:
            row = self.fund(f,who)
            self.assertEqual(row['state'],'archived')
            self.assertEqual(row['balance'],'5500000')
            self.assertEqual(row['owner'],who=='a')
            self.assertEqual(len(row['movements']),4)
            self.assertEqual({(x['mine'],x['contributed'],x['withdrawn']) for x in row['contributorTotals']},
                             {(who=='a','1500000','500000'), (who=='b','2500000','0')})
        self.assertEqual(self.view(view='expenses'),[])

    def test_m07_fund_precision_history_and_withdrawal_race(self):
        for invalid in ('0', '-1', '1.5', '1e3', 123):
            self.deny(self.money, 'fund.create', title='Invalid', target=invalid, currency='VND')
        f = self.money('fund.create', title='A', target='9007199254740993',
                       opening='9007199254740993', currency='VND')
        self.assertEqual(self.fund(f)['state'], 'reached')
        self.deny(self.act, f, 'propose', kind='withdrawal', amount='9007199254740994', currency='VND')
        self.act(f, 'propose', kind='target', amount='1000', reason='Update', currency='VND')
        self.act(f, 'confirm', movement=self.fund(f)['movements'][0]['id'])
        self.assertEqual(self.fund(f)['history'][0]['before'], '9007199254740993')
        self.act(f, 'grant', space=self.space, recipient=self.b, role='editor')
        pending = []
        for who in ['a', 'b']:
            self.act(f, 'propose', who, kind='withdrawal', amount='9007199254740990', currency='VND')
            pending.append(self.fund(f)['movements'][0]['id'])
        revision = self.fund(f)['version']
        with ThreadPoolExecutor(2) as pool:
            jobs = [pool.submit(self.money, 'fund.confirm', who, id=f, version=revision,
                                movement=movement) for who, movement in zip(['b', 'a'], pending)]
        errors = [job.exception() for job in jobs if job.exception()]
        self.assertEqual(len(errors), 1)
        self.assertIsInstance(errors[0], subprocess.CalledProcessError)
        self.assertIn('stale version', errors[0].stderr)
        self.assertEqual(self.fund(f)['balance'], '3')
        index = next(i for i, job in enumerate(jobs) if job.exception())
        self.deny(self.act, f, 'confirm', ['b', 'a'][index], movement=pending[index])
        self.assertEqual(self.fund(f)['balance'], '3')
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{self.space}','{self.a}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        for who in ('a', 'b'):
            self.deny(self.money, 'fund.propose', who, id=f, version=revision+1,
                      kind='withdrawal', currency='VND', amount='1')

    def test_m07_expenses_payers_splits_approvals_and_receipt_acl(self):
        # GS-01: A pays 600,000 VND equal split; B only owes after B approves (never forged by A).
        exp1 = self.money(
            'expense.create', title='Bữa tối', amount='600000', currency='VND',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='600000')],
            participants=[dict(accountId=self.a), dict(accountId=self.b)],
        )
        # B cannot see until explicitly shared (BR-M07-01, GS-11).
        self.assertEqual(self.view('b', view='expenses'), [])
        self.deny(self.view, 'b', view='expenses', id=exp1)
        # A creates a private expense 400,000 VND; B must never see it (GS-11).
        priv = self.money(
            'expense.create', title='Chi riêng tư', amount='400000', currency='VND',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='400000')],
            participants=[dict(accountId=self.a)],
        )
        # Share only exp1 with B as viewer.
        e1 = self.view('a', view='expenses', id=exp1)[0]
        self.assertEqual(e1['status'], 'pending')
        # A CANNOT approve on behalf of B (AC-M07-75).
        self.deny(self.money, 'expense.approve', 'a', id=exp1, version=e1['version'])
        self.money('expense.grant', id=exp1, version=e1['version'],
                   space=self.space, recipient=self.b, role='viewer')
        # B sees only exp1, NEVER priv.
        b_list = self.view('b', view='expenses')
        self.assertEqual([item['id'] for item in b_list], [exp1])
        self.deny(self.view, 'b', view='expenses', id=priv)
        # GS-12: While B hasn't approved, status stays 'pending'.
        self.assertEqual(b_list[0]['status'], 'pending')
        self.assertTrue(b_list[0]['myPendingApproval'])
        # B approves exact version -> confirmed.
        self.money('expense.approve', 'b', id=exp1, version=b_list[0]['version'])
        e1_after = self.view('a', view='expenses', id=exp1)[0]
        self.assertEqual(e1_after['status'], 'confirmed')

        # GS-02: Multi-payer (A pays 700,000, B pays 300,000; each owes 500,000).
        exp2 = self.money(
            'expense.create', title='Khách sạn', amount='1000000', currency='VND',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='700000'), dict(accountId=self.b, amount='300000')],
            participants=[dict(accountId=self.a), dict(accountId=self.b)],
        )
        e2 = self.view('a', view='expenses', id=exp2)[0]
        self.assertEqual(len(e2['payments']), 2)
        self.assertEqual(len(e2['allocations']), 2)

        # Reject mismatched payment or allocation sums.
        self.deny(
            self.money, 'expense.create', title='Bad pay', amount='100000', currency='VND',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='90000')],
            participants=[dict(accountId=self.a)],
        )
        self.deny(
            self.money, 'expense.create', title='Bad fixed', amount='100000', currency='VND',
            spentOn='2026-12-26', splitMethod='fixed',
            payments=[dict(accountId=self.a, amount='100000')],
            participants=[dict(accountId=self.a, value='60000'), dict(accountId=self.b, value='30000')],
        )
        # Percentage & Weighted valid.
        self.money(
            'expense.create', title='Pct', amount='1000000', currency='VND',
            spentOn='2026-12-26', splitMethod='percentage',
            payments=[dict(accountId=self.a, amount='1000000')],
            participants=[dict(accountId=self.a, value='70'), dict(accountId=self.b, value='30')],
        )
        self.money(
            'expense.create', title='Weight', amount='1000000', currency='VND',
            spentOn='2026-12-26', splitMethod='weighted',
            payments=[dict(accountId=self.a, amount='1000000')],
            participants=[dict(accountId=self.a, value='7'), dict(accountId=self.b, value='3')],
        )

        # GS-07 / OP-04: 101,001 VND / 2 MUST require explicit remainderAssignee.
        prev = self.view('a', view='split_preview', amount='101001', currency='VND',
                         splitMethod='equal', participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.assertTrue(prev['needsRemainderChoice'])
        self.assertEqual(prev['remainder'], '1')
        self.deny(
            self.money, 'expense.create', title='No rem', amount='101001', currency='VND',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='101001')],
            participants=[dict(accountId=self.a), dict(accountId=self.b)],
        )
        exp_rem = self.money(
            'expense.create', title='With rem', amount='101001', currency='VND',
            spentOn='2026-12-26', splitMethod='equal', remainderAssignee=self.a,
            payments=[dict(accountId=self.a, amount='101001')],
            participants=[dict(accountId=self.a), dict(accountId=self.b)],
        )
        allocs = {al['accountId']: al['amount'] for al in self.view('a', view='expenses', id=exp_rem)[0]['allocations']}
        self.assertEqual(allocs, {self.a: '50501', self.b: '50500'})

        # M02 Private Receipt in Shared Expense stays hidden from B (AC-M07-72, EX-M07-44).
        media_id = self.query(
            f"SELECT app_internal.register_media(repeat('a',64),'{key()}','hoa-don-rieng.jpg','image/jpeg','media','{key()}',123,repeat('1',64));"
        )
        e1_cur = self.view('a', view='expenses', id=exp1)[0]
        self.money('expense.receipt.link', id=exp1, version=e1_cur['version'], mediaId=media_id)
        self.assertEqual(self.view('a', view='expenses', id=exp1)[0]['receipt'], {'id': media_id, 'accessible': True})
        self.assertEqual(self.view('b', view='expenses', id=exp1)[0]['receipt'], {'accessible': False})

        # Editing confirmed expense bumps version and resets B's approval to pending (AC-M07-13, AC-M07-74).
        e1_now = self.view('a', view='expenses', id=exp1)[0]
        stale_ver = e1_now['version']
        self.money('expense.edit', id=exp1, version=stale_ver, amount='620000',
                   payments=[dict(accountId=self.a, amount='620000')],
                   participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.deny(self.money, 'expense.approve', 'b', id=exp1, version=stale_ver)
        e1_edited = self.view('b', view='expenses', id=exp1)[0]
        self.assertEqual(e1_edited['status'], 'pending')
        self.assertTrue(e1_edited['myPendingApproval'])
        # B rejects -> status rejected (no confirmed debt).
        self.money('expense.reject', 'b', id=exp1, version=e1_edited['version'], reason='Sai số tiền')
        self.assertEqual(self.view('a', view='expenses', id=exp1)[0]['status'], 'rejected')

    def test_m07_gs03_gs04_gs05_settlements_refunds_race_and_op03(self):
        def make_shared_confirmed(title, amount, payer_a, payer_b, share_a, share_b, curr='VND'):
            payments = []
            if payer_a: payments.append(dict(accountId=self.a, amount=payer_a))
            if payer_b: payments.append(dict(accountId=self.b, amount=payer_b))
            exp = self.money(
                'expense.create', title=title, amount=amount, currency=curr,
                spentOn='2026-12-26', splitMethod='fixed', payments=payments,
                participants=[dict(accountId=self.a, value=share_a), dict(accountId=self.b, value=share_b)],
            )
            e = self.view('a', view='expenses', id=exp)[0]
            self.money('expense.grant', id=exp, version=e['version'],
                       space=self.space, recipient=self.b, role='viewer')
            e_b = self.view('b', view='expenses', id=exp)[0]
            self.money('expense.approve', 'b', id=exp, version=e_b['version'])
            return exp

        # GS-03: B owes A 300,000 and A owes B 100,000 in VND -> net B->A 200,000, BOTH lines kept.
        e_b_owes = make_shared_confirmed('Bữa trưa', '600000', '600000', None, '300000', '300000')
        make_shared_confirmed('Cà phê', '200000', None, '200000', '100000', '100000')
        bal_a = {b['currency']: b for b in self.view('a', view='balances')}
        self.assertEqual(bal_a['VND']['net'], '200000')
        self.assertEqual(bal_a['VND']['direction'], 'partner_owes_me')
        self.assertEqual(len(bal_a['VND']['lines']), 2)

        # GS-04: Partial settlement 200,000 pending does NOT reduce net; sender CANNOT confirm own!
        s_cmd = key()
        st = self.money('settlement.create', 'b', cmd=s_cmd, receiverId=self.a,
                        amount='200000', currency='VND', settledOn='2026-12-26', expenseId=e_b_owes)
        # Idempotent retry (GS-10)
        self.assertEqual(
            self.money('settlement.create', 'b', cmd=s_cmd, receiverId=self.a,
                       amount='200000', currency='VND', settledOn='2026-12-26', expenseId=e_b_owes),
            st,
        )
        self.assertEqual(self.view('a', view='balances')[0]['net'], '200000')
        self.assertEqual(self.view('a', view='balances')[0]['settlementsPendingIn'], '200000')
        self.deny(self.money, 'settlement.confirm', 'b', id=st, version=1)
        # Concurrent double-confirm race: only ONE succeeds.
        with ThreadPoolExecutor(2) as pool:
            jobs = [pool.submit(self.money, 'settlement.confirm', 'a', id=st, version=1) for _ in range(2)]
        errs = [j.exception() for j in jobs if j.exception()]
        self.assertEqual(len(errs), 1)
        self.assertEqual(self.view('a', view='balances')[0]['net'], '0')
        # AC-M07-78: Cannot void an expense with a confirmed settlement!
        e_ver = self.view('a', view='expenses', id=e_b_owes)[0]['version']
        with self.assertRaises(subprocess.CalledProcessError) as err_void:
            self.money('expense.void', 'a', id=e_b_owes, version=e_ver, reason='Try void')
        self.assertIn('settled debt cannot be voided', err_void.exception.stderr)

        # Reverse confirmed settlement keeps history & restores net 200,000.
        st_cur = self.view('a', view='settlements')[0]
        self.money('settlement.reverse', 'a', id=st, version=st_cur['version'], reason='Nhập nhầm')
        self.assertEqual(self.view('a', view='balances')[0]['net'], '200000')

        # GS-05: 600,000 shared 50/50, B settles 300,000, vendor refunds 100,000 to A -> net expense 500,000, A owes B 50,000!
        self.query(f"DELETE FROM budget_savings.settlements; DELETE FROM budget_savings.expense_approvals; DELETE FROM budget_savings.expense_payments; DELETE FROM budget_savings.expense_allocations; DELETE FROM budget_savings.expenses;")
        e_gs5 = make_shared_confirmed('Nhà hàng GS05', '600000', '600000', None, '300000', '300000')
        st_gs5 = self.money('settlement.create', 'b', receiverId=self.a,
                            amount='300000', currency='VND', settledOn='2026-12-26', expenseId=e_gs5)
        self.money('settlement.confirm', 'a', id=st_gs5, version=1)
        self.assertEqual(self.view('a', view='balances')[0]['net'], '0')
        rf = self.money(
            'refund.create', 'a', expenseId=e_gs5, amount='100000', refundedTo=self.a,
            reason='Hoàn tiền món',
            allocations=[dict(accountId=self.a, amount='50000'), dict(accountId=self.b, amount='50000')],
        )
        # Before B approves refund, net is still 0.
        self.assertEqual(self.view('a', view='balances')[0]['net'], '0')
        # A cannot approve B's refund allocation.
        self.deny(self.money, 'refund.approve', 'a', id=rf)
        self.money('refund.approve', 'b', id=rf)
        bal_gs5 = self.view('a', view='balances')[0]
        self.assertEqual(bal_gs5['net'], '-50000')
        self.assertEqual(bal_gs5['direction'], 'i_owe_partner')
        self.assertEqual(bal_gs5['lines'][0]['netExpense'], '500000')
        # Original settlement 300,000 is preserved intact!
        self.assertEqual(self.query("SELECT count(*) FROM budget_savings.settlements WHERE status='confirmed'"), '1')

        # OP-03 fail-closed: Frozen within 30 days allows legacy settlement, >30 days blocks!
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
            VALUES ('{self.space}','{self.a}',clock_timestamp()-interval '1 millisecond');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        # Legacy confirmed debt settlement allowed within 30d window (DEC-03.A1).
        st_legacy = self.money('settlement.create', 'a', receiverId=self.b,
                               amount='50000', currency='VND', settledOn='2026-12-26', expenseId=e_gs5)
        self.assertIsNotNone(st_legacy)
        # After 30 days expired -> OP-03 fail-closed! (Use a fresh closed/expired space without bypassing immutable trigger)
        inv2, space2 = key(), key()
        self.query(f"""BEGIN;
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{inv2}','{self.a}',repeat('d',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{self.b}',accepted_at=now() WHERE id='{inv2}';
          UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=now(),ended_at=now() WHERE id='{inv2}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space2}','{inv2}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space2}','{self.a}',1),('{space2}','{self.b}',2);
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
            VALUES ('{space2}','{self.a}',clock_timestamp()-interval '31 days');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space2}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space2}';
          UPDATE budget_savings.settlements SET space_id='{space2}' WHERE id='{st_legacy}';
          COMMIT;""")
        with self.assertRaises(subprocess.CalledProcessError) as err_op03:
            self.money('settlement.confirm', 'b', id=st_legacy, version=1)
        self.assertIn('policy_blocked: OP-03', err_op03.exception.stderr)

        # Verify unsettled expense can be voided cleanly and refundStatus stays 'partial' on GS-05.
        e_gs5_detail = self.view('a', view='expenses', id=e_gs5)[0]
        self.assertEqual(e_gs5_detail['netAmount'], '500000')
        self.assertEqual(e_gs5_detail['refundStatus'], 'partial')
        e_void = self.money(
            'expense.create', title='Sai sót cá nhân', amount='50000', currency='VND',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='50000')],
            participants=[dict(accountId=self.a)],
        )
        e_void_ver = self.view('a', view='expenses', id=e_void)[0]['version']
        self.money('expense.void', 'a', id=e_void, version=e_void_ver, reason='Ghi nhầm')
        self.assertEqual(self.view('a', view='expenses', id=e_void)[0]['status'], 'void')

    def test_m07_gs08_gs09_budgets_recurring_and_fx(self):
        # GS-09: One Expense 600,000 linked to Trip AND Food category budget counts ONCE inside Trip budget.
        trip = self.write('trip.save', title='Đà Lạt GS09', planningMode='quick', timeZone='Asia/Ho_Chi_Minh')
        food_cat = '20000000-0000-4000-8000-000000000001'
        exp = self.money(
            'expense.create', title='Lẩu Đà Lạt', amount='600000', currency='VND',
            spentOn='2026-12-26', categoryId=food_cat, splitMethod='equal',
            payments=[dict(accountId=self.a, amount='600000')],
            participants=[dict(accountId=self.a)],
        )
        e_ver = self.view('a', view='expenses', id=exp)[0]['version']
        self.money('expense.source.link', id=exp, version=e_ver, sourceId=trip)
        # Create Trip budget 500,000 (expense 600,000 exceeds 100% -> alert over_100, does NOT block expense!).
        b_trip = self.money(
            'budget.create', title='Trip Đà Lạt', scope='trip', currency='VND',
            limitAmount='500000', periodStart='2026-12-01', periodEnd='2026-12-31', tripId=trip,
        )
        # Create Food category budget 700,000 (600,000 = 85.71% -> warning_80).
        b_food = self.money(
            'budget.create', title='Ăn uống tháng 12', scope='category', currency='VND',
            limitAmount='700000', periodStart='2026-12-01', periodEnd='2026-12-31', categoryId=food_cat,
        )
        budgets = {b['id']: b for b in self.view('a', view='budgets')}
        self.assertEqual(budgets[b_trip]['actualNet'], '600000')
        self.assertEqual(budgets[b_trip]['expenseCount'], 1)
        self.assertEqual(budgets[b_trip]['alertState'], 'over_100')
        self.assertEqual(budgets[b_food]['actualNet'], '600000')
        self.assertEqual(budgets[b_food]['alertState'], 'warning_80')
        self.assertFalse(budgets[b_food]['rolloverEnabled'])
        # Close budget keeps immutable snapshot.
        self.money('budget.close', id=b_trip, version=budgets[b_trip]['version'])
        closed = next(b for b in self.view('a', view='budgets') if b['id'] == b_trip)
        self.assertEqual(closed['status'], 'closed')
        self.assertIsNotNone(closed['closedSnapshot'])

        # Recurring rule day 31 clamps cleanly to Feb 28/29 and concurrent generate yields ONE candidate.
        rr = self.money(
            'recurring.create', title='Phí dịch vụ', amount='200000', currency='VND',
            cadence='monthly', anchorDate='2026-02-01', dayOfMonth=31,
        )
        with ThreadPoolExecutor(2) as pool:
            jobs = [pool.submit(self.money, 'recurring.generate', id=rr, periodDate='2026-02-01') for _ in range(2)]
        ids = {j.result() for j in jobs}
        self.assertEqual(len(ids), 1)
        cands = self.view('a', view='recurring')[0]['candidates']
        self.assertEqual(len(cands), 1)
        self.assertEqual(cands[0]['dueDate'], '2026-02-28')
        self.assertEqual(cands[0]['status'], 'pending')
        # Confirming candidate creates an actual confirmed expense.
        self.money('recurring.confirm', id=cands[0]['id'])
        self.assertEqual(self.view('a', view='recurring')[0]['candidates'][0]['status'], 'confirmed')
        # Pause blocks future generation.
        self.money('recurring.pause', id=rr, version=1)
        self.deny(self.money, 'recurring.generate', id=rr, periodDate='2026-03-01')

        # GS-08: 1,000,000 VND + 10,000 JPY without FX MUST NOT produce a fake sum!
        self.money(
            'expense.create', title='Vé tàu', amount='400000', currency='VND',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='400000')],
            participants=[dict(accountId=self.a)],
        )
        self.money(
            'expense.create', title='Ramen Tokyo', amount='10000', currency='JPY',
            spentOn='2026-12-26', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='10000')],
            participants=[dict(accountId=self.a)],
        )
        mc_no_fx = self.view('a', view='multi_currency_summary', targetCurrency='VND')
        self.assertTrue(mc_no_fx['fxIncomplete'])
        self.assertEqual(mc_no_fx['missingCurrencies'], ['JPY'])
        self.assertIsNone(mc_no_fx['convertedTotal'])
        # Save manual FX snapshot -> converted total now complete (10000 JPY * 170 = 1,700,000 VND).
        self.money('fx.save', baseCurrency='JPY', quoteCurrency='VND', rate='170', sourceLabel='Manual entry')
        mc_fx = self.view('a', view='multi_currency_summary', targetCurrency='VND')
        self.assertFalse(mc_fx['fxIncomplete'])
        self.assertEqual(mc_fx['convertedTotal'], '2900000')  # 600k + 200k + 400k + 1.7M

        # Cross-currency settlement without FX rate cannot be confirmed (DEC-04.A3, AC-M07-65).
        cs = self.money('settlement.create_cross_currency', 'b', receiverId=self.a,
                        amount='10000', currency='JPY', receivedCurrency='VND')
        self.deny(self.money, 'settlement.confirm', 'a', id=cs, version=1)
        cs_row = next(s for s in self.view('a', view='settlements') if s['id'] == cs)
        self.assertEqual(cs_row['status'], 'pending')

    def test_m07_planning_limits_acl_calendar_and_fx_precision(self):
        expense = dict(title='Boundary', amount='999999', currency='VND', spentOn='2028-02-29',
                       payments=[dict(accountId=self.a, amount='999999')], participants=[dict(accountId=self.a)])
        self.money('expense.create', **expense)
        config = dict(title='Leap', scope='monthly', limitAmount='1000000', currency='VND',
                      periodStart='2028-02-01', periodEnd='2028-02-29', alertThresholds=[90,70])
        budget = self.money('budget.create', **config)
        self.assertEqual(self.view(view='budgets')[0]['alertState'], 'warning_90')
        self.assertEqual(self.view('b', view='budgets'), [])
        self.deny(self.money, 'budget.close', 'b', id=budget, version=1)
        self.deny(self.money, 'budget.create', **dict(config,periodEnd='2028-02-28'))
        self.deny(self.money, 'budget.create', **dict(config,timezone='Not/AZone'))
        self.deny(self.money, 'budget.create', **dict(config,scope='trip'))
        self.deny(self.money, 'budget.create', **dict(config,alertThresholds=[]))
        self.money('budget.edit', id=budget, version=1, **dict(config,limitAmount='999999'))
        self.assertEqual(self.view(view='budgets')[0]['alertState'], 'at_100')
        self.deny(self.money,'budget.close',id=budget,version=1)
        self.money('budget.close',id=budget,version=2)
        self.deny(self.money,'budget.edit',id=budget,version=3,**config)
        rule = dict(title='Leap', currency='VND', amount='10', cadence='monthly', intervalCount=2,
                    anchorDate='2028-02-29', timezone='Pacific/Kiritimati', dayOfMonth=31)
        recurring = self.money('recurring.create', **rule)
        self.deny(self.money,'recurring.generate',id=recurring,periodDate='2027-12-31')
        self.deny(self.money,'recurring.generate',id=recurring,periodDate='2028-03-01')
        candidate = self.money('recurring.generate',id=recurring,periodDate='2028-02-01')
        self.assertEqual(self.view(view='recurring')[0]['candidates'][0]['dueDate'],'2028-02-29')
        self.deny(self.money,'recurring.confirm','b',id=candidate)
        self.money('recurring.edit',id=recurring,version=1,**dict(rule,amount='20',title='New title'))
        self.assertEqual(self.money('recurring.generate',id=recurring,periodDate='2028-02-29'),candidate)
        self.money('recurring.generate',id=recurring,periodDate='2028-04-01')
        self.assertEqual([c['amount'] for c in self.view(view='recurring')[0]['candidates']],['20','10'])
        self.money('recurring.skip', id=candidate)
        self.deny(self.money,'recurring.confirm',id=candidate)
        self.money('recurring.end',id=recurring,version=2)
        self.deny(self.money,'recurring.resume',id=recurring,version=3)
        self.money('fx.save',baseCurrency='VND',quoteCurrency='JPY',rate='0.5',sourceLabel='A')
        summary = self.view(view='multi_currency_summary',targetCurrency='JPY')
        self.assertTrue(summary['fxIncomplete'])
        self.assertIsNone(summary['convertedTotal'])
        self.assertEqual(summary['residues'],[dict(currency='VND',remainder='0.5')])
        self.assertEqual(self.view('b',view='fx'), [])
        daily = self.money('recurring.create',title='Daily',amount='100',currency='VND',
                           cadence='daily',anchorDate='2028-01-01',timezone='Pacific/Kiritimati',
                           participants=[dict(accountId=self.a),dict(accountId=self.b)])
        occurrence = self.money('recurring.generate', id=daily, asOf='2028-02-28T10:01:00Z')
        self.assertEqual(occurrence, self.money('recurring.generate',id=daily,periodDate='2028-02-29'))
        command = key()
        pending = self.money('recurring.confirm',id=occurrence,cmd=command)
        self.assertEqual(pending,self.money('recurring.confirm',id=occurrence,cmd=command))
        self.assertEqual(self.view(view='expenses',id=pending)[0]['status'],'pending')
        self.assertEqual(self.view(view='expenses',id=pending)[0]['spentOn'],'2028-02-29')
        self.deny(self.money,'recurring.confirm',id=occurrence)
    def test_m07_fx_agreement_and_partial_outstanding(self):
        expense=self.money('expense.create',title='Rail',amount='10000',currency='JPY',
            spentOn='2026-12-26',splitMethod='equal',payments=[dict(accountId=self.a,amount='10000')],
            participants=[dict(accountId=self.a),dict(accountId=self.b)])
        version=self.view(view='expenses',id=expense)[0]['version']
        self.money('expense.grant',id=expense,version=version,space=self.space,recipient=self.b,role='viewer')
        self.money('expense.approve','b',id=expense,version=self.view('b',view='expenses',id=expense)[0]['version'])
        data=dict(receiverId=self.a,amount='2000',currency='JPY',receivedCurrency='VND',
                  receivedAmount='339900',fxRate='170',fxEffectiveDate='2026-12-26',fxSource='A/B',
                  fxFee='100',fxRemainder='0',acceptFx=True)
        for change in [dict(acceptFx=False),dict(fxRate=''),dict(receivedAmount='340000'),
                       dict(fxRemainder='1'),dict(amount='6000',receivedAmount='1019900')]:
            pending=self.money('settlement.create_cross_currency','b',**dict(data,**change))
            self.deny(self.money,'settlement.confirm','a',id=pending,version=1,acceptFx=True)
            self.assertEqual(self.view(view='balances')[0]['net'],'5000')
        approved=self.money('settlement.create_cross_currency','b',**data)
        self.deny(self.money,'settlement.confirm','a',id=approved,version=1)
        self.deny(self.money,'settlement.confirm','b',id=approved,version=1,acceptFx=True)
        command=key()
        for _ in range(2):
            self.money('settlement.confirm','a',id=approved,version=1,acceptFx=True,cmd=command)
        dashboard=self.view(view='workspace',targetCurrency='VND')
        self.assertEqual(dashboard['balances'][0]['net'],'3000')
        self.assertEqual(dashboard['multiSummary']['originals'][0]['total'],'10000')
        self.assertEqual(dashboard['settlements'][0]['fxSource'],'A/B')
        self.assertEqual(dashboard['settlements'][0]['fxEffectiveDate'],'2026-12-26')

    def test_m07_categories_duplicates_fx_immutability_and_non_cascade(self):
        # FN-16: Custom category create, rename, remap, archive + deny partner/builtin/empty mutations.
        self.deny(self.money, 'category.create', label='   ')
        cat_a = self.money('category.create', label='Thú cưng')
        cat_b = self.money('category.create', label='Sức khỏe')
        self.deny(self.money, 'category.rename', 'b', id=cat_a, label='Sửa trộm')
        self.deny(self.money, 'category.archive', 'b', id=cat_a)
        builtin = next(c['id'] for c in self.view(view='categories') if c['isBuiltin'])
        self.deny(self.money, 'category.rename', id=builtin, label='Không được')
        self.money('category.rename', id=cat_a, label='Mèo cưng')
        e_cat = self.money('expense.create', title='Cát mèo', amount='200000', currency='VND',
                           spentOn='2026-12-26', categoryId=cat_a,
                           payments=[dict(accountId=self.a, amount='200000')],
                           participants=[dict(accountId=self.a)])
        self.money('category.remap', id=cat_a, targetId=cat_b)
        self.assertEqual(self.view(view='expenses', id=e_cat)[0]['categoryId'], cat_b)
        self.money('category.archive', id=cat_a)
        self.assertTrue(next(c for c in self.view(view='categories') if c['id'] == cat_a)['isArchived'])

        # BR-M07-15: Void/trash Expense linked to Visit & Trip never deletes Visit or Trip.
        place = self.place_write('place', name='Quán test', categories=['cafe'], tags=[], details={})
        visit = self.place_write('visit', place=place, date='2026-12-20')
        trip = self.write('trip.save', title='Trip bền vững', planningMode='quick', timeZone='Asia/Ho_Chi_Minh')
        e_link = self.money('expense.create', title='Cà phê sáng', amount='100000', currency='VND',
                            spentOn='2026-12-20', payments=[dict(accountId=self.a, amount='100000')],
                            participants=[dict(accountId=self.a)])
        self.money('expense.source.link', id=e_link, version=1, sourceId=visit)
        self.money('expense.source.link', id=e_link, version=2, sourceId=trip)
        self.money('expense.void', id=e_link, version=3, reason='Không đi nữa')
        self.money('expense.trash', id=e_link, version=4, reason='Dọn sổ')
        self.assertEqual(self.query(f"SELECT count(*) FROM account_platform.resources WHERE id IN ('{visit}','{trip}') AND deleted_at IS NULL"), '2')

        # EX-M07-12, EX-M07-21, EX-M07-47, BR-M07-20, BR-M07-69:
        exp = self.money('expense.create', title='Shared split', amount='600000', currency='VND',
                         spentOn='2026-12-26', splitMethod='equal',
                         payments=[dict(accountId=self.a, amount='600000')],
                         participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.money('expense.grant', id=exp, version=1, recipient=self.b, space=self.space, role='editor')
        # EX-M07-47: Concurrent A/B editing the split with the same version -> only one succeeds.
        with ThreadPoolExecutor(2) as pool:
            res_a = pool.submit(self.money, 'expense.edit', 'a', id=exp, version=2, title='Shared A',
                                amount='600000', currency='VND', spentOn='2026-12-26', splitMethod='fixed',
                                payments=[dict(accountId=self.a, amount='600000')],
                                participants=[dict(accountId=self.a, value='400000'), dict(accountId=self.b, value='200000')])
            res_b = pool.submit(self.money, 'expense.edit', 'b', id=exp, version=2, title='Shared B',
                                amount='600000', currency='VND', spentOn='2026-12-26', splitMethod='fixed',
                                payments=[dict(accountId=self.a, amount='600000')],
                                participants=[dict(accountId=self.a, value='300000'), dict(accountId=self.b, value='300000')])
        self.assertEqual(sum(r.exception() is None for r in (res_a, res_b)), 1)
        loser = res_b if res_a.exception() is None else res_a
        self.assertIn('stale version', loser.exception().stderr)
        # Re-read and approve with both parties (A edits or approves).
        cur = self.view('a', view='expenses', id=exp)[0]
        if cur['myPendingApproval']:
            self.money('expense.approve', 'a', id=exp, version=cur['version'])
            cur = self.view('b', view='expenses', id=exp)[0]
        else:
            cur = self.view('b', view='expenses', id=exp)[0]
        if cur['myPendingApproval']:
            self.money('expense.approve', 'b', id=exp, version=cur['version'])
        # BR-M07-20: Payments (who paid) are distinct from allocations (who owes).
        confirmed = self.view('a', view='expenses', id=exp)[0]
        self.assertEqual(confirmed['status'], 'confirmed')
        self.assertEqual(len(confirmed['payments']), 1)
        self.assertEqual(len(confirmed['allocations']), 2)
        # EX-M07-21: Two identical settlements on the same date trigger duplicateWarning without silently merging.
        st1 = self.money('settlement.create', 'b', receiverId=self.a, amount='100000', currency='VND',
                         settledOn='2026-12-26', expenseId=exp)
        st2 = self.money('settlement.create', 'b', receiverId=self.a, amount='100000', currency='VND',
                         settledOn='2026-12-26', expenseId=exp)
        self.assertNotEqual(st1, st2)
        sts = [s for s in self.view('a', view='settlements') if s['id'] in (st1, st2)]
        self.assertEqual(len(sts), 2)
        self.assertTrue(all(s['duplicateWarning'] for s in sts))
        # EX-M07-12: Changing payer after a settlement exists MUST fail with conflict.
        self.deny(self.money, 'expense.edit', 'a', id=exp, version=confirmed['version'],
                  title='Changed payer', amount='600000', currency='VND', spentOn='2026-12-26',
                  payments=[dict(accountId=self.b, amount='600000')],
                  participants=[dict(accountId=self.a), dict(accountId=self.b)])
        # BR-M07-69: Confirmed mutations have audit_events rows.
        self.assertGreater(int(self.query(f"SELECT count(*) FROM app_internal.audit_events WHERE resource_id='{exp}'")), 0)

        # EX-M07-42: Updating FX snapshot does not mutate an already-confirmed cross-currency settlement.
        jpy_exp = self.money('expense.create', title='Hotel', amount='10000', currency='JPY',
                             spentOn='2026-12-26', splitMethod='equal',
                             payments=[dict(accountId=self.a, amount='10000')],
                             participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.money('expense.grant', id=jpy_exp, version=1, space=self.space, recipient=self.b, role='viewer')
        self.money('expense.approve', 'b', id=jpy_exp, version=2)
        self.money('fx.save', baseCurrency='JPY', quoteCurrency='VND', rate='170', sourceLabel='Old rate')
        cs = self.money('settlement.create_cross_currency', 'b', receiverId=self.a, amount='1000',
                        currency='JPY', receivedCurrency='VND', receivedAmount='169900',
                        fxRate='170', fxEffectiveDate='2026-12-26', fxSource='Old agreed',
                        fxFee='100', fxRemainder='0', acceptFx=True)
        self.money('settlement.confirm', 'a', id=cs, version=1, acceptFx=True)
        self.money('fx.save', baseCurrency='JPY', quoteCurrency='VND', rate='200', sourceLabel='New rate')
        st_after = next(s for s in self.view('a', view='settlements') if s['id'] == cs)
        self.assertEqual((st_after['fxRate'], st_after['receivedAmount'], st_after['fxSource']),
                         ('170', '169900', 'Old agreed'))

    def test_m07_review_fixes_receipt_unlink_and_single_reversal(self):
        # M07-NEW-01: Editor cannot unlink owner's private M02 receipt via API.
        media_id = self.query(
            f"SELECT app_internal.register_media(repeat('a',64),'{key()}','hoa-don-rieng.jpg','image/jpeg','media','{key()}',123,repeat('1',64));"
        )
        exp = self.money('expense.create', title='Bill with receipt', amount='500000', currency='VND',
                         spentOn='2026-12-26', splitMethod='equal',
                         payments=[dict(accountId=self.a, amount='500000')],
                         participants=[dict(accountId=self.a), dict(accountId=self.b)])
        self.money('expense.receipt.link', id=exp, version=1, mediaId=media_id)
        self.money('expense.grant', id=exp, version=2, recipient=self.b, space=self.space, role='editor')
        # Partner B (editor) cannot read the private receipt, so unlinking MUST fail.
        self.deny(self.money, 'expense.receipt.unlink', 'b', id=exp, version=3)
        self.assertEqual(self.view('a', view='expenses', id=exp)[0]['receipt']['id'], media_id)
        # Owner A CAN unlink the receipt cleanly.
        self.money('expense.receipt.unlink', 'a', id=exp, version=3)
        self.assertIsNone(self.view('a', view='expenses', id=exp)[0]['receipt'])

        # M07-NEW-02: Only one pending or confirmed reversal is allowed per confirmed fund movement.
        f = self.money('fund.create', title='Single Rev Fund', target='5000000', opening='1000000', currency='VND')
        self.act(f, 'grant', space=self.space, recipient=self.b, role='editor')
        self.act(f, 'propose', 'a', kind='contribution', currency='VND', amount='1000000', reason='Góp 1')
        m1 = self.fund(f, 'b')['movements'][0]['id']
        self.act(f, 'confirm', 'b', movement=m1)
        self.act(f, 'propose', 'a', kind='contribution', currency='VND', amount='1000000', reason='Góp 2')
        m2 = next(m['id'] for m in self.fund(f, 'b')['movements'] if m['decision'] == 'pending')
        self.act(f, 'confirm', 'b', movement=m2)
        self.assertEqual(self.fund(f)['balance'], '3000000')
        # Concurrent double reversal attempt for m1 -> ONLY ONE succeeds.
        with ThreadPoolExecutor(2) as pool:
            results = [pool.submit(self.act, f, 'correct_movement', 'a', movement=m1, reason='Sai số') for _ in range(2)]
        self.assertEqual(sum(r.exception() is None for r in results), 1)
        rev = next(m['id'] for m in self.fund(f, 'b')['movements'] if m['reversesMovementId'] == m1)
        self.act(f, 'confirm', 'b', movement=rev)
        self.assertEqual(self.fund(f)['balance'], '2000000')
        # Attempting a second reversal after confirmation MUST also be rejected.
        self.deny(self.act, f, 'correct_movement', 'a', movement=m1, reason='Thử đảo lại')
        self.assertEqual(self.fund(f)['balance'], '2000000')

    def test_rev0115_pre_disconnect_fx_settlement_preserved(self):
        jpy_exp = self.money(
            'expense.create', title='Tokyo FX Debt', amount='2000', currency='JPY',
            spentOn='2026-12-29', splitMethod='equal',
            payments=[dict(accountId=self.a, amount='2000')],
            participants=[dict(accountId=self.a), dict(accountId=self.b)],
        )
        self.money('expense.grant', id=jpy_exp, version=1, space=self.space, recipient=self.b, role='viewer')
        self.money('expense.approve', 'b', id=jpy_exp, version=2)
        fx_cmd = key()
        fx_payload = dict(
            receiverId=self.a, amount='1000', currency='JPY',
            receivedCurrency='VND', receivedAmount='169900',
            fxRate='170', fxEffectiveDate='2026-12-29', fxSource='A/B',
            fxFee='100', fxRemainder='0', acceptFx=True,
        )
        fx_id = self.money('settlement.create_cross_currency', 'b', cmd=fx_cmd, **fx_payload)
        self.money('settlement.confirm', 'a', id=fx_id, version=1, acceptFx=True)
        # Before disconnect: JPY settled to 0 for both A and B.
        self.assertEqual([x for x in self.view('a', view='balances') if x['currency'] == 'JPY'][0]['net'], '0')
        self.assertEqual([x for x in self.view('b', view='balances') if x['currency'] == 'JPY'][0]['net'], '0')

        # Freeze Space within the 30-day processing window (DEC-03 / REV-0115).
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
            VALUES ('{self.space}','{self.a}',clock_timestamp());
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        for who in ('a', 'b'):
            bals = [x for x in self.view(who, view='balances') if x['currency'] == 'JPY']
            self.assertEqual(len(bals), 1)
            self.assertEqual(bals[0]['net'], '0')
            sts = [s for s in self.view(who, view='settlements') if s['id'] == fx_id]
            self.assertEqual(len(sts), 1)
            self.assertEqual(sts[0]['status'], 'confirmed')
        # Idempotent replay returns exact same settlement ID with 0 duplicates.
        self.assertEqual(self.money('settlement.create_cross_currency', 'b', cmd=fx_cmd, **fx_payload), fx_id)
        self.assertEqual(self.query(f"SELECT count(*) FROM budget_savings.settlements WHERE space_id='{self.space}'"), '1')

        # Non-member C cannot see A/B settlements.
        outsider = key()
        self.query(f"""INSERT INTO account_platform.accounts(id,state) VALUES ('{outsider}','active');
          INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
            VALUES ('{key()}','{outsider}',repeat('c',64),clock_timestamp()+interval '1 hour');""")
        self.assertEqual(self.view('c', view='settlements'), [])

        # Post-disconnect cutoff check: decided_at >= initiated_at MUST be hidden.
        self.query(f"""UPDATE budget_savings.settlements
          SET decided_at = (SELECT initiated_at + interval '1 second' FROM account_platform.space_disconnects WHERE space_id='{self.space}')
          WHERE id='{fx_id}';""")
        self.assertEqual([s for s in self.view('a', view='settlements') if s['id'] == fx_id], [])
        self.query(f"""UPDATE budget_savings.settlements
          SET decided_at = (SELECT initiated_at - interval '1 second' FROM account_platform.space_disconnects WHERE space_id='{self.space}')
          WHERE id='{fx_id}';""")
        self.assertEqual(len([s for s in self.view('a', view='settlements') if s['id'] == fx_id]), 1)

        # After 30 days expired (closed Space) remains fail-closed (OP-03).
        inv2, space2 = key(), key()
        self.query(f"""BEGIN;
          INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('{inv2}','{self.a}',repeat('e',64));
          UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{self.b}',accepted_at=now() WHERE id='{inv2}';
          UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=now(),ended_at=now() WHERE id='{inv2}';
          INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space2}','{inv2}');
          INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('{space2}','{self.a}',1),('{space2}','{self.b}',2);
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
            VALUES ('{space2}','{self.a}',clock_timestamp()-interval '31 days');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space2}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space2}';
          UPDATE account_platform.couple_spaces SET state='closed' WHERE id='{space2}';
          UPDATE budget_savings.settlements SET space_id='{space2}' WHERE id='{fx_id}';
          COMMIT;""")
        self.assertEqual([s for s in self.view('a', view='settlements') if s['id'] == fx_id], [])
        self.assertEqual([s for s in self.view('b', view='settlements') if s['id'] == fx_id], [])
        self.deny(self.money, 'settlement.create_cross_currency', 'b', cmd=fx_cmd, **fx_payload)

        # Deleted partner account remains fail-closed even inside a 30-day window (OP-03).
        self.query(f"""UPDATE budget_savings.settlements SET space_id='{self.space}' WHERE id='{fx_id}';
          UPDATE account_platform.accounts SET state='deleted' WHERE id='{self.b}';""")
        self.assertEqual([s for s in self.view('a', view='settlements') if s['id'] == fx_id], [])
