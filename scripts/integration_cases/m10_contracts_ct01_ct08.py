"""Stage 13.09 integration tests: Cross-module contracts CT-01..08 and remaining QA scenarios
(QA-11, QA-12, QA-14, QA-18, QA-26, QA-27, QA-28, QA-29)."""
import json
import subprocess
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10CrossModuleContractsTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_ct_' + uuid.uuid4().hex[:12]
        compose('exec', '-T', 'db', 'createdb', '-U', 'ourspace_owner', self.database)
        migrate(database=self.database)
        seed(self.database)
        provision(self.database)
        self.a = '10000000-0000-4000-8000-000000000001'
        self.b = '10000000-0000-4000-8000-000000000002'
        self.c = str(uuid.uuid4())
        self.tok_a = 'a' * 64
        self.tok_b = 'b' * 64
        self.tok_c = 'c' * 64
        self.space = self._make_active_space('1')
        self.q(f"""BEGIN;
INSERT INTO account_platform.accounts(id,state) VALUES ('{self.c}','active');
UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{self.a}','{self.tok_a}',clock_timestamp()+interval '2 hours'),
         ('{uuid.uuid4()}','{self.b}','{self.tok_b}',clock_timestamp()+interval '2 hours'),
         ('{uuid.uuid4()}','{self.c}','{self.tok_c}',clock_timestamp()+interval '2 hours');
COMMIT;""")

    def tearDown(self):
        compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', '--if-exists', self.database)

    def q(self, stmt):
        return sql(stmt, self.database)

    def rt(self, stmt):
        return sql(f"SET ROLE ourspace_runtime;\n{stmt}", self.database)

    def rt_json(self, stmt):
        return json.loads(self.rt(stmt))

    def rt_fails(self, stmt, expected=None):
        with self.assertRaises(subprocess.CalledProcessError) as ctx:
            self.rt(stmt)
        if expected:
            detail = (ctx.exception.stderr or "") + (ctx.exception.stdout or "")
            self.assertIn(expected, detail.lower(), f"Expected '{expected}' in error output: {detail}")

    def _make_active_space(self, token_seed):
        inv = str(uuid.uuid4())
        sp = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
  VALUES ('{inv}','{self.a}',repeat('{token_seed}',64));
UPDATE account_platform.pairing_invitations
  SET state='awaiting_confirmation',accepted_by='{self.b}',accepted_at=clock_timestamp() WHERE id='{inv}';
UPDATE account_platform.pairing_invitations
  SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{inv}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{sp}','{inv}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
  VALUES ('{sp}','{self.a}',1),('{sp}','{self.b}',2);
COMMIT;""")
        return sp

    def _freeze_space(self, space_id):
        self.q(f"""BEGIN;
INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
  VALUES ('{space_id}','{self.a}',clock_timestamp());
UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space_id}';
UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space_id}';
COMMIT;""")

    def test_ct01_ct03_ct08_qa11_qa12_qa14_qa18(self):
        # CT-01 / QA-11: Shared Trip MUST NOT leak Partner B's Private Expense via read_budget_savings or export
        trip = str(uuid.uuid4())
        priv_exp = str(uuid.uuid4())
        shared_exp = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
  ('{trip}','M04','trip','{self.a}','standard'),
  ('{priv_exp}','M07','expense','{self.b}','standard'),
  ('{shared_exp}','M07','expense','{self.b}','standard');
INSERT INTO travel_planner.trips(id,title) VALUES ('{trip}','Da Lat Shared');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
  ('{uuid.uuid4()}','{trip}','{self.a}','{self.b}','{self.space}','editor'),
  ('{uuid.uuid4()}','{shared_exp}','{self.b}','{self.a}','{self.space}','viewer');
INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,confirmed_at) VALUES
  ('{priv_exp}','B Secret Gift',999000,'VND',current_date,'{self.b}','confirmed',clock_timestamp()),
  ('{shared_exp}','Shared Coffee',80000,'VND',current_date,'{self.b}','confirmed',clock_timestamp());
INSERT INTO budget_savings.expense_payments(expense_id,payer_id,amount) VALUES
  ('{shared_exp}','{self.b}',80000);
INSERT INTO budget_savings.expense_allocations(expense_id,account_id,amount) VALUES
  ('{shared_exp}','{self.a}',50000),
  ('{shared_exp}','{self.b}',30000);
INSERT INTO budget_savings.expense_sources(expense_id,source_id,source_kind,linked_by) VALUES
  ('{priv_exp}','{trip}','trip','{self.b}'),
  ('{shared_exp}','{trip}','trip','{self.b}');
COMMIT;""")
        trip_budget_a = self.q(f"SELECT travel_planner.trip_budget('{self.tok_a}','{trip}')::text;")
        self.assertNotIn('B Secret Gift', trip_budget_a)
        self.assertNotIn('999000', trip_budget_a)
        self.assertIn('Shared Coffee', trip_budget_a)
        a_money = self.rt(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{{\"view\":\"expenses\"}}'::jsonb)::text;")
        self.assertNotIn('B Secret Gift', a_money)
        self.assertNotIn('999000', a_money)
        self.assertIn('Shared Coffee', a_money)
        # ST-19 Export bundle for A MUST include shared coffee and exclude B's private trip expense
        exp_job = self.rt(f"SELECT app_internal.create_export_job('{self.tok_a}','{uuid.uuid4()}','shared');").strip()
        bundle = self.rt(f"SELECT app_internal.download_export_job('{self.tok_a}','{exp_job}')::text;")
        self.assertIn('Shared Coffee', bundle)
        self.assertNotIn('B Secret Gift', bundle)
        self.assertNotIn('999000', bundle)

        # CT-01 / QA-12: Sender/Owner A CANNOT confirm a Settlement on behalf of receiver B
        st_payload = json.dumps({
            'op': 'settlement.create',
            'receiverId': self.b,
            'amount': '50000',
            'currency': 'VND',
            'settledOn': '2026-12-29',
            'expenseId': shared_exp,
        })
        st_id = self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{st_payload}'::jsonb)::text;").strip()
        confirm_payload = json.dumps({'op': 'settlement.confirm', 'id': st_id, 'version': 1})
        self.rt_fails(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{confirm_payload}'::jsonb);", 'forbidden')
        # Receiver B CAN confirm
        self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{confirm_payload}'::jsonb);")
        self.assertEqual(self.q(f"SELECT status FROM budget_savings.settlements WHERE id='{st_id}';").strip(), 'confirmed')

        # CT-08 / QA-14: Positive baseline (B comments while granted), then revoke blocks Edit/Comment and preserves version
        diary = str(uuid.uuid4())
        d_grant = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
  VALUES ('{diary}','M01','diary_entry','{self.a}','standard');
INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at,version)
  VALUES ('{diary}','{self.a}',current_date,'Shared Diary','v1 body','published',clock_timestamp(),1);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
  VALUES ('{d_grant}','{diary}','{self.a}','{self.b}','{self.space}','editor');
COMMIT;""")
        # Positive baseline before revoke: explicitly grant M09 comment capability, B comments successfully
        self.rt(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M01','diary','{diary}','{self.b}',true,true,0);")
        self.rt(f"SELECT app_internal.m09_create_comment('{self.tok_b}','{uuid.uuid4()}','M01','diary','{diary}','Before revoke',NULL,NULL);")
        # Revoke mid-edit
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{d_grant}';")
        self.rt_fails(f"SELECT app_internal.update_diary_entry('{self.tok_b}','{uuid.uuid4()}','{diary}',1,current_date,'Tampered','Tampered body');", 'diary entry denied')
        self.rt_fails(f"SELECT app_internal.m09_create_comment('{self.tok_b}','{uuid.uuid4()}','M01','diary','{diary}','Late comment',NULL,NULL);", 'denied')
        self.assertEqual(self.q(f"SELECT version FROM photobooks.diary_entries WHERE id='{diary}';").strip(), '1')

        # CT-03 / QA-18: Changing personal timezone does NOT shift all-day Anniversary (2024-02-29) in RPC read
        anniv = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
  VALUES ('{anniv}','M05','anniversary','{self.a}','standard');
INSERT INTO couple_calendar.anniversaries(id,owner_id,name,anniversary_type,original_date,reference_timezone,feb_29_policy)
  VALUES ('{anniv}','{self.a}','Leap Day','relationship','2024-02-29'::date,'Asia/Ho_Chi_Minh','feb_28');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
  VALUES ('{uuid.uuid4()}','{anniv}','{self.a}','{self.b}','{self.space}','viewer');
INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ('{self.a}','America/New_York')
  ON CONFLICT (user_id) DO UPDATE SET timezone='America/New_York';
INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ('{self.b}','Pacific/Auckland')
  ON CONFLICT (user_id) DO UPDATE SET timezone='Pacific/Auckland';
COMMIT;""")
        a_anniv = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_anniversaries('{self.tok_a}') t WHERE t.id='{anniv}';")
        b_anniv = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_anniversaries('{self.tok_b}') t WHERE t.id='{anniv}';")
        self.assertEqual(len(a_anniv), 1)
        self.assertEqual(len(b_anniv), 1)
        self.assertEqual(str(a_anniv[0]['original_date']), '2024-02-29')
        self.assertEqual(str(b_anniv[0]['original_date']), '2024-02-29')

    def test_ct02_ct04_ct05_ct07_qa26_qa27_qa28_qa29(self):
        # Seed Shared Goal (QA-26), Pending Settlement (QA-27), and Sealed Capsule before unlock (QA-28)
        goal = str(uuid.uuid4())
        exp = str(uuid.uuid4())
        pending_st = str(uuid.uuid4())
        cap = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
  ('{goal}','M06','goal','{self.a}','standard'),
  ('{exp}','M07','expense','{self.a}','standard'),
  ('{cap}','M08','capsule','{self.a}','conditional');
INSERT INTO bucket_list.items(id,title,description,status,fulfilled_date)
  VALUES ('{goal}','Shared Goal','','planned',NULL);
INSERT INTO bucket_list.goals(id,state,method,target,current_value,unit)
  VALUES ('{goal}','active','numeric',10,3,'lần');
INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,confirmed_at)
  VALUES ('{exp}','Shared Bill',120000,'VND',current_date,'{self.a}','confirmed',clock_timestamp());
INSERT INTO budget_savings.settlements(id,sender_id,receiver_id,amount,currency,settled_on,expense_id,space_id,status)
  VALUES ('{pending_st}','{self.b}','{self.a}',60000,'VND',current_date,'{exp}','{self.space}','pending');
INSERT INTO special_moments.time_capsules(id,owner_id,recipient_id,space_id,title,content,unlock_at,timezone,sealed_at,state,reveal_mode)
  VALUES ('{cap}','{self.a}','{self.b}','{self.space}','Paused Cap','Do not reveal',clock_timestamp()-interval '2 minutes','UTC',clock_timestamp()-interval '5 minutes','sealed','secret');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
  ('{uuid.uuid4()}','{goal}','{self.a}','{self.b}','{self.space}','editor'),
  ('{uuid.uuid4()}','{exp}','{self.a}','{self.b}','{self.space}','viewer');
COMMIT;""")

        # Positive baselines BEFORE Freeze (Space active):
        # 1) B updates Shared Goal progress from 3 -> 4 successfully using real key 'current'
        self.rt(f"SELECT app_internal.write_bucket_list('{self.tok_b}','{uuid.uuid4()}','{{\"op\":\"goal.progress\",\"id\":\"{goal}\",\"version\":1,\"current\":4}}'::jsonb);")
        self.assertEqual(self.q(f"SELECT current_value::text FROM bucket_list.goals WHERE id='{goal}';").strip(), '4')
        # 2) Capsule is visible to B via runtime RPC once past unlock_at while Space is active
        self.assertEqual(
            self.rt(f"SELECT count(*)::int FROM app_internal.available_time_capsules('{self.tok_b}','{cap}');").strip(),
            '1',
        )
        # Snapshot baseline balance before freeze
        before_balances = self.rt(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{{\"view\":\"balances\"}}'::jsonb)::text;")

        # Freeze space (Disconnect)
        self._freeze_space(self.space)

        # CT-02 / CT-07 / QA-26: Shared Goal value preserved (4); new shared writes blocked on Frozen Space
        self.rt_fails(
            f"SELECT app_internal.write_bucket_list('{self.tok_b}','{uuid.uuid4()}','{{\"op\":\"goal.progress\",\"id\":\"{goal}\",\"version\":2,\"current\":5}}'::jsonb);",
            'forbidden',
        )
        self.assertEqual(self.q(f"SELECT current_value::text FROM bucket_list.goals WHERE id='{goal}';").strip(), '4')

        # CT-04 / QA-27: Pending settlement does NOT create new debt; creating new non-legacy settlement blocked ('space frozen')
        self.assertEqual(self.q(f"SELECT status FROM budget_savings.settlements WHERE id='{pending_st}';").strip(), 'pending')
        new_non_legacy = json.dumps({'op': 'settlement.create', 'receiverId': self.a, 'amount': '10000', 'currency': 'VND', 'settledOn': '2026-12-29'})
        self.rt_fails(
            f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{new_non_legacy}'::jsonb);",
            'space frozen',
        )
        # After freeze: balances preserve pending settlement without creating new debt (exact match to before_balances)
        after_balances = self.rt_json(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{{\"view\":\"balances\"}}'::jsonb);")
        self.assertEqual(len(after_balances), 1)
        self.assertEqual(after_balances[0]['spaceId'], self.space)
        self.assertEqual(str(after_balances[0]['net']), '0')
        self.assertEqual(str(after_balances[0]['settlementsPendingIn']), '60000')
        self.assertEqual(after_balances, json.loads(before_balances))

        # CT-05 / QA-28: Sealed Capsule stays Paused (0 rows available via runtime RPC) even though unlock_at is in the past
        self.assertEqual(
            self.rt(f"SELECT count(*)::int FROM app_internal.available_time_capsules('{self.tok_b}','{cap}');").strip(),
            '0',
        )
        self.assertEqual(
            self.q(f"SELECT state FROM special_moments.time_capsules WHERE id='{cap}';").strip(),
            'sealed',
        )

        # CT-03 / CT-05 / QA-29: Reconnect via REAL pairing RPCs requires dual consent (single-side confirm fails)
        # and creates a NEW Space without auto-restoring old Capsule/ACL
        inv2 = str(uuid.uuid4())
        self.rt(f"SELECT app_internal.create_pairing_invitation('{self.tok_a}','{inv2}',repeat('2',64));")
        # Single-sided confirm BEFORE B accepts MUST fail
        self.rt_fails(
            f"SELECT app_internal.confirm_pairing('{self.tok_a}','{uuid.uuid4()}','{inv2}','{self.b}',1,true);",
            'pairing denied',
        )
        # Simulate B's acceptance -> awaiting_confirmation, then A confirms -> NEW Space
        self.q(f"UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='{self.b}',accepted_at=clock_timestamp() WHERE id='{inv2}';")
        new_space = self.rt(f"SELECT app_internal.confirm_pairing('{self.tok_a}','{uuid.uuid4()}','{inv2}','{self.b}',2,true);").strip()
        self.assertNotEqual(new_space, self.space)
        self.assertEqual(
            self.rt(f"SELECT count(*)::int FROM app_internal.available_time_capsules('{self.tok_b}','{cap}');").strip(),
            '0',
        )
        self.assertEqual(
            self.q(f"SELECT count(*)::int FROM account_platform.resource_grants WHERE space_id='{new_space}';").strip(),
            '0',
        )
