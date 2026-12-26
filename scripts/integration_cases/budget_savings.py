"""M07 security-definer boundary under an unprivileged role on fresh synthetic data."""
from concurrent.futures import ThreadPoolExecutor
import json
import subprocess

from integration_cases.travel_common import TravelCase, key


class BudgetSavingsTests(TravelCase):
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
