"""M07 GS-01..12: a separate synthetic database and actual pg_restore per scenario."""
from uuid import uuid4

from integration_cases.budget_savings import MoneyCase
from integration_cases.travel_common import key
from local_db import compose, sql


class MoneyRecoveryTests(MoneyCase):
    def snapshot(self):
        # Compare canonical rows as text (no float conversion), including IDs,
        # FK targets, approval versions, idempotency keys and audit chronology.
        tables = self.query("""SELECT schemaname || '.' || tablename FROM pg_tables
            WHERE schemaname='budget_savings'
            ORDER BY tablename""").splitlines()
        self.assertIn('budget_savings.expenses', tables)
        tables.extend(['account_platform.resources', 'account_platform.resource_grants',
                       'account_platform.trashed_items', 'account_platform.export_jobs',
                       'app_internal.command_receipts', 'app_internal.audit_events',
                       'travel_planner.trips', 'account_platform.couple_memberships'])
        return self.query(' UNION ALL '.join(
            f"SELECT '{table}', coalesce(jsonb_agg(to_jsonb(r) ORDER BY to_jsonb(r)::text), '[]') FROM {table} r"
            for table in tables) + ' ORDER BY 1')

    def reload_pair(self):
        return [self.view(who, view='workspace', targetCurrency='VND') for who in ('a', 'b')]

    def recover(self, retry=None):
        before = self.snapshot()
        views = self.reload_pair()
        self.assertEqual(self.reload_pair(), views)
        source = self.db
        self.assertRegex(source, r'^ourspace_test_[0-9a-f]{32}$')
        restored = 'ourspace_test_recovery_' + uuid4().hex
        archive = compose('exec', '-T', 'db', 'pg_dump', '-U', 'ourspace_owner',
                          '--format=custom', source, capture_output=True).stdout
        self.assertTrue(archive.startswith(b'PGDMP'))
        sql(f'CREATE DATABASE {restored}')
        try:
            compose('exec', '-T', 'db', 'pg_restore', '--exit-on-error', '--single-transaction',
                    '-U', 'ourspace_owner', '-d', restored, input=archive)
            self.db = restored
            self.assertEqual(self.snapshot(), before)
            self.assertEqual(self.reload_pair(), views)
            if retry:
                retry()
                self.assertEqual(self.snapshot(), before)
                self.assertEqual(self.reload_pair(), views)
        finally:
            self.db = source
            sql(f'DROP DATABASE {restored}')

    def expense(self, total='600000', *, partner_payment='0', shared=True, approve=True,
                participants=None, retry=None, **extra):
        payments = []
        if int(total) > int(partner_payment):
            payments.append(dict(accountId=self.a, amount=str(int(total)-int(partner_payment))))
        if int(partner_payment):
            payments.append(dict(accountId=self.b, amount=partner_payment))
        args = dict(op='expense.create', cmd=key(), title=self._testMethodName, amount=total,
                    currency='VND', splitMethod='equal', payments=payments, spentOn='2026-12-26',
                    participants=participants or [dict(accountId=p) for p in
                                                  ([self.a, self.b] if shared else [self.a])])
        args.update(extra)
        expense = self.money(**args)
        if retry is not None:
            retry.append((args, expense))
        if shared:
            self.money('expense.grant', id=expense, version=1, recipient=self.b, role='viewer', space=self.space)
            if approve:
                self.money('expense.approve', 'b', id=expense, version=2)
        return expense

    def settle(self, expense, amount, retry=None):
        args = dict(op='settlement.create', who='b', cmd=key(), receiverId=self.a, amount=amount,
                    currency='VND', settledOn='2026-12-27', expenseId=expense)
        settlement = self.money(**args)
        if retry is not None:
            retry.append((args, settlement))
        self.money('settlement.confirm', id=settlement, version=1)
        return settlement

    def net(self, amount):
        for who, expected in [('a', amount), ('b', -amount)]:
            rows = self.view(who, view='balances')
            self.assertEqual([(r['currency'], r['net']) for r in rows], [('VND', str(expected))])

    def test_m07_recovery_gs01(self):
        exp = self.expense(approve=False)
        self.assertEqual(self.view('b', view='balances'), [])
        self.money('expense.approve', 'b', id=exp, version=2)
        self.net(300000)
        self.recover()

    def test_m07_recovery_gs02(self):
        self.expense('1000000', partner_payment='300000')
        self.net(200000)
        self.assertEqual([x['amount'] for x in self.view(view='expenses')[0]['allocations']], ['500000']*2)
        self.recover()

    def test_m07_recovery_gs03(self):
        self.expense()
        self.expense('200000', partner_payment='200000')
        self.net(200000)
        self.assertEqual(len(self.view(view='balances')[0]['lines']), 2)
        self.recover()

    def test_m07_recovery_gs04(self):
        exp = self.expense('1000000')
        self.net(500000)
        self.settle(exp, '200000')
        self.net(300000)
        self.assertEqual(self.view(view='expenses')[0]['netAmount'], '1000000')
        self.deny(self.money, 'expense.trash', id=exp, version=3, reason='settled')
        self.recover()

    def test_m07_recovery_gs05(self):
        exp = self.expense()
        st = self.settle(exp, '300000')
        refund = self.money('refund.create', expenseId=exp, amount='100000', refundedTo=self.a,
                            reason='Return', date='2027-01-01',
                            allocations=[dict(accountId=p, amount='50000') for p in (self.a, self.b)])
        self.net(0)
        self.money('refund.approve', 'b', id=refund)
        self.net(-50000)
        self.assertEqual(self.view(view='refunds')[0]['refundedOn'], '2027-01-01')
        self.assertEqual(self.view(view='expenses')[0]['netAmount'], '500000')
        self.assertEqual([(s['id'], s['status']) for s in self.view(view='settlements')], [(st, 'confirmed')])
        self.recover()

    def test_m07_recovery_gs06(self):
        exp = self.expense('5000000', shared=False, title='Vé')
        fund = self.money('fund.create', title='Vé', opening='30000000', target='30000000', currency='VND')
        self.act(fund, 'propose', kind='withdrawal', amount='5000000', currency='VND', reason='Vé', expense=exp)
        self.act(fund, 'confirm', movement=self.fund(fund)['movements'][0]['id'])
        self.assertEqual(self.fund(fund)['balance'], '25000000')
        self.assertEqual(self.fund(fund)['movements'][0]['expense'], exp)
        self.assertEqual([e['netAmount'] for e in self.view(view='expenses')], ['5000000'])
        self.recover()

    def test_m07_recovery_gs07(self):
        self.expense('101001', remainderAssignee=self.a)
        self.assertEqual([a['amount'] for a in self.view(view='expenses')[0]['allocations']], ['50501', '50500'])
        self.net(50500)
        self.recover()

    def test_m07_recovery_gs08(self):
        self.expense('1000000', shared=False)
        self.expense('10000', shared=False, currency='JPY')
        summary = self.view(view='multi_currency_summary', targetCurrency='VND')
        self.assertEqual({x['currency']: x['total'] for x in summary['originals']},
                         {'VND': '1000000', 'JPY': '10000'})
        self.assertTrue(summary['fxIncomplete'])
        self.assertIsNone(summary['convertedTotal'])
        self.recover()

    def test_m07_recovery_gs09(self):
        trip = self.write('trip.save', title='GS09', planningMode='quick', timeZone='Asia/Ho_Chi_Minh')
        cat = '20000000-0000-4000-8000-000000000001'
        exp = self.expense(shared=False, categoryId=cat)
        self.money('expense.source.link', id=exp, version=1, sourceId=trip)
        for scope, kwargs in [('trip', dict(tripId=trip)), ('category', dict(categoryId=cat))]:
            self.money('budget.create', title=scope, scope=scope, currency='VND', limitAmount='700000',
                       periodStart='2026-12-01', periodEnd='2026-12-31', **kwargs)
        self.assertEqual([(b['actualNet'], b['expenseIds']) for b in self.view(view='budgets')],
                         [('600000', [exp])]*2)
        self.recover()

    def test_m07_recovery_gs10(self):
        commands = []
        exp = self.expense(retry=commands)
        self.settle(exp, '300000', commands)
        fund = self.money('fund.create', title='Góp', target='500000', opening='0', currency='VND')
        proposal = dict(op='fund.propose', cmd=key(), id=fund, version=1, kind='contribution',
                        amount='100000', currency='VND', reason='retry')
        commands.append((proposal, self.money(**proposal)))
        self.act(fund, 'confirm', movement=self.fund(fund)['movements'][0]['id'])

        def retry():
            for args, expected in commands:
                self.assertEqual(self.money(**args), expected)
        retry()
        self.net(0)
        self.assertEqual(len(self.view(view='expenses')), 1)
        self.assertEqual(len(self.view(view='settlements')), 1)
        self.assertEqual(len(self.fund(fund)['movements']), 1)
        self.assertEqual(self.fund(fund)['balance'], '100000')
        self.recover(retry)

    def test_m07_recovery_gs11(self):
        private = self.expense('400000', shared=False)
        shared = self.expense()
        other = self.view('b', view='workspace')
        self.assertNotIn(private, str(other))
        self.assertNotIn('400000', str(other['multiSummary']))
        self.assertEqual([e['id'] for e in other['expenses']], [shared])
        self.assertEqual(other['multiSummary']['originals'],
                         [dict(currency='VND', total='600000', expenseCount=1)])
        self.recover()

    def test_m07_recovery_gs12(self):
        self.expense('2000000', participants=[dict(accountId=self.b)], approve=False)
        pending = self.view('b', view='expenses')[0]
        self.assertEqual(pending['status'], 'pending')
        self.assertEqual(pending['allocations'][0]['amount'], '2000000')
        self.assertEqual(self.view('b', view='balances'), [])
        self.recover()
