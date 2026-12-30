"""Stage 13.02 integration tests: Frozen Space guards (M01/M05/M08/M09),
Partner contribution retention, M07 Space-scoped reconciliation, and Space closure."""
import json
import subprocess
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10LifecycleTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_lc_' + uuid.uuid4().hex[:12]
        compose('exec', '-T', 'db', 'createdb', '-U', 'ourspace_owner', self.database)
        migrate(database=self.database)
        seed(self.database)
        provision(self.database)
        self.a = '10000000-0000-4000-8000-000000000001'
        self.b = '10000000-0000-4000-8000-000000000002'
        self.tok_a = 'a' * 64
        self.tok_b = 'b' * 64
        sql(f"""BEGIN;
UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{self.a}','{self.tok_a}',clock_timestamp()+interval '2 hours'),
         ('{uuid.uuid4()}','{self.b}','{self.tok_b}',clock_timestamp()+interval '2 hours');
COMMIT;""", self.database)

    def tearDown(self):
        compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', '--if-exists', self.database)

    def q(self, stmt):
        return sql(stmt, self.database)

    def rt(self, stmt):
        return sql(f'SET ROLE ourspace_runtime; {stmt}', self.database)

    def rt_json(self, stmt):
        return json.loads(self.rt(stmt))

    def make_active_space(self, token_seed):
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

    def freeze_space(self, space_id, days_ago=0):
        ts = f"clock_timestamp()-interval '{days_ago} days'" if days_ago else "clock_timestamp()"
        self.q(f"""BEGIN;
INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
  VALUES ('{space_id}','{self.a}',{ts});
UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space_id}';
UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space_id}';
COMMIT;""")

    def test_rev0102_frozen_m01_m05_and_partner_contribution_retention(self):
        space1 = self.make_active_space('1')
        book = self.rt(f"SELECT app_internal.register_photobook('{self.tok_a}','{uuid.uuid4()}','Shared Book','desc','landscape');")
        event = self.rt(f"SELECT app_internal.register_calendar_event('{self.tok_a}','{uuid.uuid4()}','Shared Event','couple_date',NULL,'confirmed',true,'2028-05-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);")
        # Share both book and event with partner B in space1.
        self.q(f"""BEGIN;
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
  VALUES ('{uuid.uuid4()}','{book}','{self.a}','{self.b}','{space1}','editor'),
         ('{uuid.uuid4()}','{event}','{self.a}','{self.b}','{space1}','viewer');
COMMIT;""")
        # Test idempotent replay of set_photobook_archive AFTER Space freeze returns cached result_ref.
        space2_book = self.rt(f"SELECT app_internal.register_photobook('{self.tok_a}','{uuid.uuid4()}','Co-authored Book','desc','portrait');")
        self.q(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES ('{uuid.uuid4()}','{space2_book}','{self.a}','{self.b}','{space1}','editor');""")
        arch_cmd = str(uuid.uuid4())
        arch_ref = self.rt(f"SELECT app_internal.set_photobook_archive('{self.tok_a}','{arch_cmd}','{space2_book}',1,'archive',true);")
        # Freeze space1 -> owner cannot archive/trash shared book or trash shared event.
        self.freeze_space(space1)
        for stmt in [
            f"SELECT app_internal.set_photobook_archive('{self.tok_a}','{uuid.uuid4()}','{book}',1,'archive',true);",
            f"SELECT app_internal.trash_photobook('{self.tok_a}','{uuid.uuid4()}','{book}',1,true);",
            f"SELECT app_internal.trash_calendar_event('{self.tok_a}','{uuid.uuid4()}','{event}',1,'event',true);",
        ]:
            with self.assertRaises(subprocess.CalledProcessError):
                self.rt(stmt)

        # Replay of committed archive command MUST succeed even after space1 is frozen.
        self.assertEqual(
            self.rt(f"SELECT app_internal.set_photobook_archive('{self.tok_a}','{arch_cmd}','{space2_book}',1,'archive',true);"),
            arch_ref,
        )

        # Sole-owner-trashed book that HAS a Partner contribution (M01 audit_event by partner) must NOT be purgeable even after 720h.
        partner_cmd = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
  VALUES ('{self.b}','{partner_cmd}','M01','page.element.update',repeat('f',64),'{space2_book}');
INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
  VALUES ('{uuid.uuid4()}','{self.b}','{partner_cmd}','M01','page.element.update','{space2_book}');
COMMIT;""")
        # Unshare temporarily so we can test sole-owner trash + partner-contribution purge guard on an active-free book.
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{space2_book}';")
        trash_id = self.rt(f"SELECT app_internal.trash_photobook('{self.tok_a}','{uuid.uuid4()}','{space2_book}',2,true);")
        self.q(f"""UPDATE account_platform.trashed_items
          SET trashed_at=clock_timestamp()-interval '32 days', expires_at=clock_timestamp()-interval '2 days'
          WHERE id='{trash_id}';""")
        rows = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_trashed_items_with_status('{self.tok_a}') t WHERE t.id='{trash_id}';")
        self.assertEqual(len(rows), 1)
        self.assertTrue(rows[0]['is_expired'])
        self.assertFalse(rows[0]['is_purgeable'])
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.hide_trashed_item('{self.tok_a}','{uuid.uuid4()}','{trash_id}');")
        self.assertEqual(self.rt(f"SELECT app_internal.hide_expired_trashed_items('{self.tok_a}',ARRAY['{trash_id}']::uuid[]);"), '0')
        self.assertEqual(self.q(f"SELECT state FROM account_platform.trashed_items WHERE id='{trash_id}';"), 'trashed')

    def test_rev0103_m08_m09_frozen_and_reconnect_space_binding(self):
        space1 = self.make_active_space('2')
        moment = str(uuid.uuid4())
        milestone = str(uuid.uuid4())
        priv_moment = str(uuid.uuid4())
        self.rt(f"SELECT app_internal.create_moment('{self.tok_a}','{uuid.uuid4()}','{moment}','Shared Moment','body','2026-06-01',NULL,NULL,'published',true);")
        self.rt(f"SELECT app_internal.create_milestone('{self.tok_a}','{uuid.uuid4()}','{milestone}','Shared Milestone','desc','2026-06-02',NULL,true);")
        self.rt(f"SELECT app_internal.create_moment('{self.tok_a}','{uuid.uuid4()}','{priv_moment}','Private Moment','body','2026-06-03',NULL,NULL,'published',false);")
        # Allow M09 interaction on shared moment in space1.
        self.rt(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{moment}','{self.b}',true,true,0);")
        c1 = self.rt_json(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{moment}','Before freeze',NULL,'{{}}');")
        self.rt(f"SELECT app_internal.m09_set_reaction('{self.tok_b}','{uuid.uuid4()}','M08','moment','{moment}','love');")

        # Freeze space1, then reconnect A & B into a new active space2.
        self.freeze_space(space1)
        space2 = self.make_active_space('3')
        self.assertNotEqual(space1, space2)

        # Shared M08 owner writes on Space 1 item MUST stay blocked even though Space 2 is active.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.m08_write_perspective('{self.tok_a}','{uuid.uuid4()}','{moment}','Late edit',0);")
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.m08_edit_milestone('{self.tok_a}','{uuid.uuid4()}','{milestone}','Edited','desc','published',1,'2026-06-02',NULL);")

        # M09 policy MUST deny mutations for both A and B on Space 1 item even with active Space 2.
        pol_a = self.rt_json(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M08','moment','{moment}');")
        self.assertTrue(pol_a['allowedView'])
        self.assertFalse(pol_a['spaceActive'])
        self.assertFalse(pol_a['canReact'])
        self.assertFalse(pol_a['canComment'])
        self.assertFalse(pol_a['canManageSettings'])
        pol_b = self.rt_json(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','moment','{moment}');")
        if pol_b['allowedView']:
            self.assertFalse(pol_b['spaceActive'])
            self.assertFalse(pol_b['canReact'])
            self.assertFalse(pol_b['canComment'])
            self.assertFalse(pol_b['canManageSettings'])

        # All M09 writes on Space 1 item MUST fail for both A and B even with active Space 2!
        for stmt in [
            f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{moment}','haha');",
            f"SELECT app_internal.m09_set_reaction('{self.tok_b}','{uuid.uuid4()}','M08','moment','{moment}','haha');",
            f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{moment}','Blocked',NULL,'{{}}');",
            f"SELECT app_internal.m09_create_comment('{self.tok_b}','{uuid.uuid4()}','M08','moment','{moment}','Blocked',NULL,'{{}}');",
            f"SELECT app_internal.m09_edit_comment('{self.tok_a}','{uuid.uuid4()}','{c1['id']}',1,'Blocked edit','{{}}');",
            f"SELECT app_internal.m09_delete_comment('{self.tok_a}','{uuid.uuid4()}','{c1['id']}',1);",
            f"SELECT app_internal.m09_set_target_mode('{self.tok_a}','{uuid.uuid4()}','M08','moment','{moment}','read_only',0);",
            f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{moment}','{self.b}',false,false,1);",
        ]:
            with self.assertRaises(subprocess.CalledProcessError):
                self.rt(stmt)

        # Purely private owner M08/M09 item still works normally.
        priv_react = self.rt_json(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{priv_moment}','love');")
        self.assertEqual(priv_react['total'], 1)

    def test_rev0103_m06_achievement_and_runtime_revoke(self):
        # Verify ourspace_runtime cannot directly execute ANY renamed pre-0415 wrapper targets.
        renamed = [
            "app_internal.set_photobook_archive_0223(text,uuid,uuid,bigint,text,boolean)",
            "app_internal.trash_photobook_0223(text,uuid,uuid,bigint,boolean)",
            "app_internal.trash_calendar_event_0299(text,uuid,uuid,bigint,text,boolean)",
            "app_internal.m09_resolve_target_for_account_0413(uuid,text,text,text,uuid)",
            "app_internal.m09_set_reaction_0408(text,uuid,text,text,uuid,text)",
            "app_internal.m09_create_comment_0409(text,uuid,text,text,uuid,text,uuid,uuid[])",
            "app_internal.m09_edit_comment_0409(text,uuid,uuid,bigint,text,uuid[])",
            "app_internal.m09_delete_comment_0413(text,uuid,uuid,bigint)",
            "app_internal.m09_set_target_mode_0407(text,uuid,text,text,uuid,text,bigint)",
            "app_internal.m09_set_source_capability_0407(text,uuid,text,text,uuid,uuid,boolean,boolean,bigint)",
            "app_internal.read_budget_savings_0363(text,jsonb)",
        ]
        for sig in renamed:
            allowed = self.q(f"SELECT has_function_privilege('ourspace_runtime','{sig}'::regprocedure,'EXECUTE');")
            self.assertEqual(allowed, 'f', f'ourspace_runtime must not have EXECUTE on {sig}')

        # Verify ('M06','achievement') resolves ACL & governing Space through its wish/goal.
        space1 = self.make_active_space('6')
        wish_id = str(uuid.uuid4())
        ach_id = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,owner_id,module,kind,access_mode)
  VALUES ('{wish_id}','{self.a}','M06','wish','standard');
INSERT INTO bucket_list.items(id,title,status,fulfilled_date)
  VALUES ('{wish_id}','Shared Wish','fulfilled','2026-06-05');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
  VALUES ('{uuid.uuid4()}','{wish_id}','{self.a}','{self.b}','{space1}','editor');
INSERT INTO bucket_list.achievements(id,owner_id,wish_id,title,achieved_on,created_by)
  VALUES ('{ach_id}','{self.a}','{wish_id}','Done Wish','2026-06-05','{self.a}');
COMMIT;""")
        # Active Space 1: Partner B MUST see spaceActive=true and be able to react!
        self.rt(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M06','achievement','{ach_id}','{self.b}',true,true,0);")
        pol_b_active = self.rt_json(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M06','achievement','{ach_id}');")
        self.assertTrue(pol_b_active['spaceActive'])
        self.assertTrue(pol_b_active['canReact'])
        self.rt(f"SELECT app_internal.m09_set_reaction('{self.tok_b}','{uuid.uuid4()}','M06','achievement','{ach_id}','love');")

        # Freeze Space 1 & Reconnect into Space 2: Owner A MUST ALSO be blocked on Space 1 achievement!
        self.freeze_space(space1)
        self.make_active_space('7')
        pol_a_frozen = self.rt_json(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M06','achievement','{ach_id}');")
        self.assertFalse(pol_a_frozen['spaceActive'])
        self.assertFalse(pol_a_frozen['canReact'])
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M06','achievement','{ach_id}','haha');")

    def test_rev0104_m07_space_scoped_balances_and_finalize_closed_space(self):
        space1 = self.make_active_space('4')
        # A creates shared confirmed expense 100000 VND split equally (B owes A 50000 VND) in Space 1.
        exp_payload = json.dumps({
            'op': 'expense.create',
            'title': 'Dinner Space 1',
            'amount': '100000',
            'currency': 'VND',
            'spentOn': '2026-06-01',
            'splitMethod': 'equal',
            'payments': [{'accountId': self.a, 'amount': '100000'}],
            'participants': [{'accountId': self.a}, {'accountId': self.b}],
            'draft': False,
        })
        exp_id = self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{exp_payload}'::jsonb);")
        grant_payload = json.dumps({
            'op': 'expense.grant',
            'id': exp_id,
            'version': 1,
            'recipient': self.b,
            'space': space1,
            'role': 'viewer',
        })
        self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{grant_payload}'::jsonb);")
        approve_payload = json.dumps({'op': 'expense.approve', 'id': exp_id, 'version': 2})
        self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{approve_payload}'::jsonb);")

        # B records pending settlement 20000 VND tied to exp_id in Space 1.
        s1_payload = json.dumps({
            'op': 'settlement.create',
            'receiverId': self.a,
            'amount': '20000',
            'currency': 'VND',
            'settledOn': '2026-06-02',
            'method': 'transfer',
            'expenseId': exp_id,
        })
        s1_id = self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{s1_payload}'::jsonb);")
        self.assertEqual(self.q(f"SELECT space_id FROM budget_savings.settlements WHERE id='{s1_id}';"), space1)

        # Freeze Space 1, then reconnect into Space 2.
        self.freeze_space(space1)
        space2 = self.make_active_space('5')

        # Default balances (Space 2) MUST be empty; Space 1 scoped balances MUST show 50000 net.
        bal_s2 = self.rt_json(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{{\"view\":\"balances\"}}'::jsonb);")
        self.assertEqual(bal_s2, [])
        bal_s1 = self.rt_json(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{json.dumps({'view': 'balances', 'spaceId': space1})}'::jsonb);")
        self.assertEqual(len(bal_s1), 1)
        self.assertEqual(bal_s1[0]['spaceId'], space1)
        self.assertEqual(bal_s1[0]['net'], '50000')
        ws = self.rt_json(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{{\"view\":\"workspace\"}}'::jsonb);")
        self.assertEqual(len(ws['legacySpaceBalances']), 1)
        self.assertEqual(ws['legacySpaceBalances'][0]['spaceId'], space1)

        # Sender B cannot confirm on behalf of receiver A.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{json.dumps({'op': 'settlement.confirm', 'id': s1_id, 'version': 1})}'::jsonb);")

        # Receiver A confirms s1 -> Space 1 net drops to 30000, Space 2 stays empty.
        self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{json.dumps({'op': 'settlement.confirm', 'id': s1_id, 'version': 1})}'::jsonb);")
        bal_s1_after = self.rt_json(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{json.dumps({'view': 'balances', 'spaceId': space1})}'::jsonb);")
        self.assertEqual(bal_s1_after[0]['net'], '30000')

        # B creates another settlement tied to Space 1's confirmed expense while Space 2 is active -> binds to Space 1!
        s2_payload = json.dumps({
            'op': 'settlement.create',
            'receiverId': self.a,
            'amount': '30000',
            'currency': 'VND',
            'settledOn': '2026-06-03',
            'method': 'transfer',
            'expenseId': exp_id,
        })
        s2_id = self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{s2_payload}'::jsonb);")
        self.assertEqual(self.q(f"SELECT space_id FROM budget_savings.settlements WHERE id='{s2_id}';"), space1)
        self.assertEqual(self.rt_json(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{{\"view\":\"balances\"}}'::jsonb);"), [])

        # finalize_expired_space MUST reject before 30 days.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.finalize_expired_space('{self.tok_a}','{uuid.uuid4()}','{space1}');")

        # Confirm s2 first inside 30-day window -> net 0!
        self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_a}','{uuid.uuid4()}','{json.dumps({'op': 'settlement.confirm', 'id': s2_id, 'version': 1})}'::jsonb);")
        bal_s1_zero = self.rt_json(f"SELECT app_internal.read_budget_savings('{self.tok_a}','{json.dumps({'view': 'balances', 'spaceId': space1})}'::jsonb);")
        self.assertEqual(bal_s1_zero[0]['net'], '0')

        # Build a separate expired-window Frozen space by disconnecting Space 2 with initiated_at 31 days ago.
        self.freeze_space(space2, days_ago=31)
        fin_cmd = str(uuid.uuid4())
        self.assertEqual(self.rt(f"SELECT app_internal.finalize_expired_space('{self.tok_a}','{fin_cmd}','{space2}');"), space2)
        self.assertEqual(self.rt(f"SELECT app_internal.finalize_expired_space('{self.tok_a}','{fin_cmd}','{space2}');"), space2)
        self.assertEqual(self.q(f"SELECT state FROM account_platform.couple_spaces WHERE id='{space2}';"), 'closed')
        with self.assertRaises(subprocess.CalledProcessError):
            self.q(f"UPDATE account_platform.couple_spaces SET state='active' WHERE id='{space2}';")

        # OP-03 fail-closed: creating a settlement on closed Space 2 is denied.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.write_budget_savings('{self.tok_b}','{uuid.uuid4()}','{json.dumps({'op': 'settlement.create', 'receiverId': self.a, 'amount': '1000', 'currency': 'VND', 'settledOn': '2026-06-04', 'method': 'transfer'})}'::jsonb);")
