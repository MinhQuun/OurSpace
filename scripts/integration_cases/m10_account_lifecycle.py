"""Stage 13.08 integration tests: Account Deactivate & Delete Request lifecycle (ST-23, QA-30, D36)."""
import json
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10AccountLifecycleTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_life_' + uuid.uuid4().hex[:12]
        compose('exec', '-T', 'db', 'createdb', '-U', 'ourspace_owner', self.database)
        migrate(database=self.database)
        seed(self.database)
        provision(self.database)
        self.a = '10000000-0000-4000-8000-000000000001'
        self.b = '10000000-0000-4000-8000-000000000002'
        self.tok_a = 'a' * 64
        self.tok_b = 'b' * 64
        self.inv = str(uuid.uuid4())
        self.space = str(uuid.uuid4())
        sql(f"""BEGIN;
UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{self.a}','{self.tok_a}',clock_timestamp()+interval '2 hours'),
         ('{uuid.uuid4()}','{self.b}','{self.tok_b}',clock_timestamp()+interval '2 hours');
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
  VALUES ('{self.inv}','{self.a}',repeat('1',64));
UPDATE account_platform.pairing_invitations
  SET state='awaiting_confirmation',accepted_by='{self.b}',accepted_at=clock_timestamp() WHERE id='{self.inv}';
UPDATE account_platform.pairing_invitations
  SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{self.inv}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{self.space}','{self.inv}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
  VALUES ('{self.space}','{self.a}',1),('{self.space}','{self.b}',2);
COMMIT;""", self.database)

    def tearDown(self):
        compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', '--if-exists', self.database)

    def q(self, query):
        return sql(query, self.database)

    def rt(self, query):
        return sql(f"SET ROLE ourspace_runtime;\n{query}", self.database)

    def rt_fails(self, query):
        with self.assertRaises(Exception):
            self.rt(query)

    def _stub_stepup(self):
        # Test-only override confined to this disposable database.
        self.assertTrue(self.database.startswith('ourspace_m10_life_'))
        self.q("""CREATE OR REPLACE FUNCTION app_internal.disconnect_actor(p_session_hash text, p_provider_token text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF p_provider_token IS DISTINCT FROM 'VALID_STEPUP' THEN
    RAISE EXCEPTION 'reauthentication required' USING ERRCODE = '42501';
  END IF;
  RETURN app_internal.session_actor(p_session_hash);
END $$;""")

    def test_deactivate_and_qa30_delete_request_preserves_partner_and_blocks_purge(self):
        # 1. Status endpoint reports active + OP-01/OP-02 lock + never deleted
        status = json.loads(self.rt(f"SELECT app_internal.read_account_lifecycle_status('{self.tok_a}');"))
        self.assertEqual(status['accountState'], 'active')
        self.assertFalse(status['reportedDeleted'])
        self.assertTrue(status['policyLock']['finalPurgeBlocked'])
        self.assertEqual(status['policyLock']['policyIds'], ['OP-01', 'OP-02'])

        # 2. Seed Shared Published Photobook (with Partner B grant), private resource grant,
        #    confirmed M07 expense, M08 delivered letter, and Partner B's book
        pb = str(uuid.uuid4())
        pb_pub = str(uuid.uuid4())
        priv_place = str(uuid.uuid4())
        expense = str(uuid.uuid4())
        letter = str(uuid.uuid4())
        b_pb = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
  ('{pb}','M01','photobook','{self.a}','standard'),
  ('{priv_place}','M03','place','{self.a}','standard'),
  ('{expense}','M07','expense','{self.a}','standard'),
  ('{letter}','M08','letter','{self.a}','standard'),
  ('{b_pb}','M01','photobook','{self.b}','standard');
INSERT INTO photobooks.photobooks(id,owner_id,title,orientation,status)
  VALUES ('{pb}','{self.a}','Shared Published','portrait','published'),
         ('{b_pb}','{self.b}','Partner Book','portrait','draft');
INSERT INTO photobooks.photobook_publications(id,book_id,published_by,publication_version,title,orientation,pages)
  VALUES ('{pb_pub}','{pb}','{self.a}',1,'Shared Published v1','portrait','[]'::jsonb);
UPDATE photobooks.photobooks SET published_publication_id='{pb_pub}' WHERE id='{pb}';
INSERT INTO special_moments.love_letters(id,author_id,space_id,recipient_id,title,state,delivered_at,delivered_revision)
  VALUES ('{letter}','{self.a}','{self.space}','{self.b}','Delivered Letter','delivered',clock_timestamp(),1);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
  ('{uuid.uuid4()}','{pb}','{self.a}','{self.b}','{self.space}','viewer'),
  ('{uuid.uuid4()}','{priv_place}','{self.a}','{self.b}','{self.space}','viewer'),
  ('{uuid.uuid4()}','{expense}','{self.a}','{self.b}','{self.space}','viewer'),
  ('{uuid.uuid4()}','{letter}','{self.a}','{self.b}','{self.space}','viewer');
INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status)
  VALUES ('{expense}','Confirmed Dinner',150000,'VND',current_date,'{self.a}','confirmed');
COMMIT;""")
        # Verify impact summary includes confirmed M07 expense
        impact_status = json.loads(self.rt(f"SELECT app_internal.read_account_lifecycle_status('{self.tok_a}');"))
        self.assertGreaterEqual(impact_status['impact']['confirmedObligationsPreserved'], 1)
        # Runtime role MUST NOT access account_lifecycle_requests directly
        self.rt_fails("SELECT count(*) FROM account_platform.account_lifecycle_requests;")

        # 3. Missing step-up proof or unconfirmed MUST fail
        self.rt_fails(f"SELECT app_internal.deactivate_my_account('{self.tok_a}','BAD','{uuid.uuid4()}',true);")
        self.rt_fails(f"SELECT app_internal.request_account_deletion('{self.tok_a}','BAD','{uuid.uuid4()}',true);")
        self.rt_fails(f"SELECT app_internal.request_account_deletion('{self.tok_a}','VALID_STEPUP','{uuid.uuid4()}',false);")

        # 4. Deactivate with valid step-up revokes all sessions and keeps Space active
        self._stub_stepup()
        deact = json.loads(self.rt(f"SELECT app_internal.deactivate_my_account('{self.tok_a}','VALID_STEPUP','{uuid.uuid4()}',true);"))
        self.assertEqual(deact['accountState'], 'deactivated')
        self.assertEqual(deact['status'], 'active_deactivated')
        self.assertFalse(deact['reportedDeleted'])
        self.assertEqual(self.q(f"SELECT state FROM account_platform.couple_spaces WHERE id='{self.space}';").strip(), 'active')
        self.rt_fails(f"SELECT app_internal.read_account_lifecycle_status('{self.tok_a}');")

        # Re-activate fixture account A with a fresh session to test delete request from active state
        # (deactivated accounts cannot hold active sessions per session_actor/disconnect_actor).
        tok_a2 = 'd' * 64
        pending_inv = str(uuid.uuid4())
        self.q(f"""BEGIN;
UPDATE account_platform.accounts SET state='active' WHERE id='{self.a}';
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{self.a}','{tok_a2}',clock_timestamp()+interval '2 hours');
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash,state)
  VALUES ('{pending_inv}','{self.a}',repeat('2',64),'pending');
COMMIT;""")

        # 5. QA-30: Request account deletion freezes Space, revokes A's sessions/invitations & non-preserved grants,
        #    NEVER reports 'deleted', preserves Published Photobook, M08 delivered letter, confirmed M07 obligation & Partner B's book!
        dele = json.loads(self.rt(f"SELECT app_internal.request_account_deletion('{tok_a2}','VALID_STEPUP','{uuid.uuid4()}',true);"))
        self.assertEqual(dele['accountState'], 'deletion_requested')
        self.assertEqual(dele['status'], 'pending_policy_lock')
        self.assertEqual(dele['policyLockReason'], 'OP-01/OP-02 POLICY_BLOCKED')
        self.assertEqual(dele['disconnectedSpaceId'], self.space)
        self.assertFalse(dele['reportedDeleted'])

        self.assertEqual(self.q(f"SELECT state FROM account_platform.accounts WHERE id='{self.a}';").strip(), 'deletion_requested')
        self.assertEqual(self.q(f"SELECT state FROM account_platform.couple_spaces WHERE id='{self.space}';").strip(), 'frozen')
        # A's sessions all revoked and recorded in session_revocations with reason 'account_inactive'
        self.assertEqual(self.q(f"SELECT count(*)::int FROM account_platform.sessions WHERE account_id='{self.a}' AND revoked_at IS NULL;").strip(), '0')
        self.assertGreaterEqual(int(self.q(f"SELECT count(*)::int FROM account_platform.session_revocations WHERE actor_id='{self.a}' AND reason='account_inactive';").strip()), 2)
        # Pending pairing invitation revoked
        self.assertEqual(self.q(f"SELECT state FROM account_platform.pairing_invitations WHERE id='{pending_inv}';").strip(), 'revoked')
        # Non-preserved grant (M03 place) revoked; preserved grants (Published Photobook, M08 delivered letter, confirmed M07 expense) intact!
        self.assertEqual(self.q(f"SELECT revoked_at IS NOT NULL FROM account_platform.resource_grants WHERE resource_id='{priv_place}';").strip(), 't')
        self.assertEqual(self.q(f"SELECT revoked_at IS NULL FROM account_platform.resource_grants WHERE resource_id='{pb}';").strip(), 't')
        self.assertEqual(self.q(f"SELECT revoked_at IS NULL FROM account_platform.resource_grants WHERE resource_id='{letter}';").strip(), 't')
        self.assertEqual(self.q(f"SELECT revoked_at IS NULL FROM account_platform.resource_grants WHERE resource_id='{expense}';").strip(), 't')
        # Partner B's Photobook untouched
        self.assertEqual(self.q(f"SELECT count(*)::int FROM photobooks.photobooks WHERE id='{b_pb}' AND owner_id='{self.b}';").strip(), '1')

        # 6. Fresh re-registration with a new UUID inherits ZERO old Space/ACL/grants
        new_a = str(uuid.uuid4())
        new_tok = 'e' * 64
        self.q(f"""BEGIN;
INSERT INTO account_platform.accounts(id,state) VALUES ('{new_a}','active');
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{new_a}','{new_tok}',clock_timestamp()+interval '2 hours');
COMMIT;""")
        new_status = json.loads(self.rt(f"SELECT app_internal.read_account_lifecycle_status('{new_tok}');"))
        self.assertIsNone(new_status['activeSpace'])
        self.assertEqual(new_status['impact']['ownedResources'], 0)
        self.assertEqual(self.q(f"SELECT app_internal.can_read_resource('{new_tok}','{pb}');").strip(), 'f')

    def test_op03_account_deletion_preserves_unsettled_debt_history_fail_closed(self):
        # Create shared confirmed M07 expense 200000 VND (A paid, split equally -> B owes 100000 VND)
        exp_payload = json.dumps({
            'op': 'expense.create',
            'title': 'OP03 Unsettled Debt',
            'amount': '200000',
            'currency': 'VND',
            'spentOn': '2026-12-30',
            'splitMethod': 'equal',
            'payments': [{'accountId': self.a, 'amount': '200000'}],
            'participants': [{'accountId': self.a}, {'accountId': self.b}],
            'draft': False,
        })
        exp_id = self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{exp_payload}'::jsonb);").strip()
        grant_payload = json.dumps({
            'op': 'expense.grant',
            'id': exp_id,
            'version': 1,
            'recipient': self.b,
            'space': self.space,
            'role': 'viewer',
        })
        self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{grant_payload}'::jsonb);")
        self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{json.dumps({'op': 'expense.approve', 'id': exp_id, 'version': 2})}'::jsonb);")

        # B records pending settlement of 40000 VND (not yet confirmed)
        s_payload = json.dumps({
            'op': 'settlement.create',
            'receiverId': self.a,
            'amount': '40000',
            'currency': 'VND',
            'settledOn': '2026-12-30',
            'method': 'transfer',
            'expenseId': exp_id,
        })
        s_id = self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{s_payload}'::jsonb);").strip()

        # A requests account deletion with valid step-up
        self._stub_stepup()
        dele = json.loads(self.rt(f"SELECT app_internal.request_account_deletion('{self.tok_a}','VALID_STEPUP','{uuid.uuid4()}',true);"))
        self.assertEqual(dele['accountState'], 'deletion_requested')
        self.assertFalse(dele['reportedDeleted'])
        self.assertEqual(self.q(f"SELECT state FROM account_platform.couple_spaces WHERE id='{self.space}';").strip(), 'frozen')

        # Unsettled debt and pending settlement history preserved verbatim (no auto-confirm, no debt wipe)
        self.assertEqual(
            self.q(f"SELECT amount::bigint||'|'||status FROM budget_savings.expenses WHERE id='{exp_id}';").strip(),
            '200000|confirmed',
        )
        self.assertEqual(
            self.q(f"SELECT amount::bigint||'|'||status FROM budget_savings.settlements WHERE id='{s_id}';").strip(),
            '40000|pending',
        )

        # Fail-closed: B cannot create new settlement, confirm pending settlement, or void/edit expense
        for bad_op in [
            {'op': 'settlement.create', 'receiverId': self.a, 'amount': '60000', 'currency': 'VND',
             'settledOn': '2026-12-30', 'method': 'transfer', 'expenseId': exp_id},
            {'op': 'settlement.confirm', 'id': s_id, 'version': 1},
            {'op': 'expense.void', 'id': exp_id, 'version': 3, 'reason': 'Attempt wipe'},
        ]:
            self.rt_fails(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{json.dumps(bad_op)}'::jsonb);")

        # Verify zero mutations occurred in budget_savings
        self.assertEqual(self.q(f"SELECT count(*) FROM budget_savings.settlements WHERE space_id='{self.space}';").strip(), '1')
        self.assertEqual(
            self.q(f"SELECT amount::bigint||'|'||status FROM budget_savings.settlements WHERE id='{s_id}';").strip(),
            '40000|pending',
        )
        self.assertEqual(
            self.q(f"SELECT amount::bigint||'|'||status FROM budget_savings.expenses WHERE id='{exp_id}';").strip(),
            '200000|confirmed',
        )
