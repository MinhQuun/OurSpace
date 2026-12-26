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
            VALUES ('{self.space}','{self.a}',clock_timestamp()-interval '5 days');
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
