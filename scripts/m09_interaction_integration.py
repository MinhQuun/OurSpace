"""Synthetic PostgreSQL integration tests for M09 Couple Interaction (Stage 12)."""
import concurrent.futures
import json
from subprocess import CalledProcessError
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class CoupleInteractionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.database = 'ourspace_m09_' + uuid.uuid4().hex[:14]
        compose('exec', '-T', 'db', 'createdb', '-U', 'ourspace_owner', cls.database)
        try:
            migrate(database=cls.database)
            seed(cls.database)
            provision(cls.database)
            cls.owner = '10000000-0000-4000-8000-000000000001'
            cls.partner = '10000000-0000-4000-8000-000000000002'
            cls.outsider = '10000000-0000-4000-8000-000000000003'
            cls.tok_a = 'a' * 64
            cls.tok_b = 'b' * 64
            cls.tok_c = 'c' * 64
            cls.space = str(uuid.uuid4())
            invitation = str(uuid.uuid4())
            sql(f"""BEGIN;
INSERT INTO account_platform.accounts(id) VALUES ('{cls.outsider}');
UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
  VALUES ('{invitation}','{cls.owner}',repeat('d',64));
UPDATE account_platform.pairing_invitations
  SET state='awaiting_confirmation',accepted_by='{cls.partner}',accepted_at=clock_timestamp()
  WHERE id='{invitation}';
UPDATE account_platform.pairing_invitations
  SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp()
  WHERE id='{invitation}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{cls.space}','{invitation}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
  VALUES ('{cls.space}','{cls.owner}',1),('{cls.space}','{cls.partner}',2);
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{cls.owner}','{cls.tok_a}',clock_timestamp()+interval '4 hours'),
         ('{uuid.uuid4()}','{cls.partner}','{cls.tok_b}',clock_timestamp()+interval '4 hours'),
         ('{uuid.uuid4()}','{cls.outsider}','{cls.tok_c}',clock_timestamp()+interval '4 hours');
COMMIT;""", cls.database)
        except Exception:
            compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', '--if-exists', cls.database)
            raise

    @classmethod
    def tearDownClass(cls):
        compose('exec', '-T', 'db', 'dropdb', '-U', 'ourspace_owner', '--if-exists', cls.database)

    def q(self, statement):
        return sql(statement, self.database)

    def qjson(self, statement):
        return json.loads(self.q(statement))

    def advance_m08(self, seconds):
        assert self.database.startswith('ourspace_m09_')
        self.q(f"""CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
          LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
            SELECT clock_timestamp()+make_interval(secs=>{int(seconds)})
          $$;""")

    def advance_m09(self, seconds):
        assert self.database.startswith('ourspace_m09_')
        self.q(f"""CREATE OR REPLACE FUNCTION app_internal.m09_now() RETURNS timestamptz
          LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
            SELECT clock_timestamp()+make_interval(secs=>{int(seconds)})
          $$;""")

    def grant(self, resource_id, role='viewer'):
        self.q(f"""INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
          VALUES ('{uuid.uuid4()}','{resource_id}','{self.owner}','{self.partner}','{self.space}','{role}')
          ON CONFLICT DO NOTHING;""")

    def revoke_grant(self, resource_id):
        self.q(f"""UPDATE account_platform.resource_grants
          SET revoked_at=clock_timestamp()
          WHERE resource_id='{resource_id}' AND revoked_at IS NULL;""")

    def make_shared_moment(self, title='Shared Moment'):
        mid = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_moment('{self.tok_a}','{uuid.uuid4()}','{mid}',
          '{title}','Body','2026-05-01',NULL,NULL,'published',true);""")
        return mid

    def make_private_diary(self, title='Private Diary'):
        did = self.q(f"""SELECT app_internal.create_diary_entry('{self.tok_a}','{uuid.uuid4()}',
          '2026-05-02','{title}','Secret text');""")
        return did

    def test_a_reaction_types_immutable_and_non_allowlisted_denied(self):
        # Exact 6 reaction types.
        types = self.q("SELECT string_agg(id, ',' ORDER BY sort_order) FROM couple_interaction.reaction_types;")
        self.assertEqual(types, 'love,adore,haha,touched,celebrate,special')
        with self.assertRaises(CalledProcessError):
            self.q("INSERT INTO couple_interaction.reaction_types(id,label,symbol,sort_order) VALUES ('like','Like','👍',7);")

        # Non-allowlisted targets MUST return allowedView=false.
        for mod, kind in [
            ('M01', 'layer'),
            ('M01', 'cursor'),
            ('M02', 'variant'),
            ('M04', 'booking'),
            ('M04', 'transport'),
            ('M04', 'stay'),
            ('M05', 'reminder'),
            ('M06', 'task'),
            ('M07', 'settlement'),
            ('M08', 'capsule_item'),
            ('M08', 'surprise_draft'),
        ]:
            pol = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','{mod}','{kind}','{uuid.uuid4()}');")
            self.assertFalse(pol['allowedView'], f'{mod}/{kind} should be denied')

        # Private diary hidden from partner B and outsider C.
        diary_id = self.make_private_diary()
        self.assertTrue(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M01','diary','{diary_id}');")['allowedView'])
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M01','diary','{diary_id}');")['allowedView'])
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_c}','M01','diary','{diary_id}');")['allowedView'])
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_list_reactions('{self.tok_b}','M01','diary','{diary_id}');")

        # Runtime least-privilege: ourspace_runtime has NO direct table access.
        with self.assertRaises(CalledProcessError):
            self.q("SET ROLE ourspace_runtime; SELECT * FROM couple_interaction.reactions;")

        # M07 expense safe label excludes amount, payer, receipt.
        exp_id = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{exp_id}','M07','expense','{self.owner}');
INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,notes)
  VALUES ('{exp_id}','Dinner date',1234567,'VND','2026-05-03','{self.owner}','pending','secret receipt note');
COMMIT;""")
        exp_pol = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M07','expense','{exp_id}');")
        self.assertTrue(exp_pol['allowedView'])
        self.assertEqual(exp_pol['mode'], 'comments_only')
        self.assertEqual(exp_pol['safeLabel'], 'Dinner date')
        self.assertNotIn('1234567', json.dumps(exp_pol))
        self.assertNotIn('secret receipt', json.dumps(exp_pol))

    def test_b_modes_and_explicit_capability_ceiling(self):
        mid = self.make_shared_moment('Mode Matrix Moment')
        # Partner B has viewer grant on Moment, WITHOUT explicit M09 capability -> CANNOT react or comment!
        pol_b0 = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','moment','{mid}');")
        self.assertTrue(pol_b0['allowedView'])
        self.assertFalse(pol_b0['canReact'])
        self.assertFalse(pol_b0['canComment'])
        self.assertFalse(pol_b0['canManageSettings'])
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_b}','{uuid.uuid4()}','M08','moment','{mid}','love');")

        # Partner B cannot modify mode or capability.
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_set_target_mode('{self.tok_b}','{uuid.uuid4()}','M08','moment','{mid}','read_only',0);")

        # Owner cannot grant capability to outsider C (who lacks allowed_view).
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.outsider}',true,true,0);")

        # Owner grants B explicit (can_react=true, can_comment=true).
        pol_a = self.qjson(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.partner}',true,true,0);")
        self.assertTrue(pol_a['partnerCapability']['canReact'])
        self.assertTrue(pol_a['partnerCapability']['canComment'])

        # Test all 4 modes (QA-14): mode only narrows source capabilities.
        ver = 0
        for mode, expect_react, expect_comment in [
            ('both', True, True),
            ('reactions_only', True, False),
            ('comments_only', False, True),
            ('read_only', False, False),
        ]:
            cmd = str(uuid.uuid4())
            self.q(f"SELECT app_internal.m09_set_target_mode('{self.tok_a}','{cmd}','M08','moment','{mid}','{mode}',{ver});")
            # Replay same command idempotently.
            self.q(f"SELECT app_internal.m09_set_target_mode('{self.tok_a}','{cmd}','M08','moment','{mid}','{mode}',{ver});")
            ver += 1
            pb = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','moment','{mid}');")
            self.assertEqual(pb['mode'], mode)
            self.assertEqual(pb['canReact'], expect_react)
            self.assertEqual(pb['canComment'], expect_comment)

        # Stale expected_version fails with conflict.
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_set_target_mode('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','both',0);")

        # Source denies comment even when mode='both' -> effective canComment stays false!
        self.q(f"SELECT app_internal.m09_set_target_mode('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','both',{ver});")
        self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.partner}',true,false,1);")
        pb_narrow = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','moment','{mid}');")
        self.assertTrue(pb_narrow['canReact'])
        self.assertFalse(pb_narrow['canComment'])

        # Revoke B's source grant -> B immediately loses allowedView and cannot react even with capability row.
        self.revoke_grant(mid)
        pb_revoked = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','moment','{mid}');")
        self.assertFalse(pb_revoked['allowedView'])
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_b}','{uuid.uuid4()}','M08','moment','{mid}','love');")

    def test_c_reactions_replace_remove_retry_and_concurrency(self):
        mid = self.make_shared_moment('Reaction Lifecycle')
        self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.partner}',true,true,0);")

        # QA-01: Love -> Haha -> remove.
        cmd_love = str(uuid.uuid4())
        r1 = self.qjson(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{cmd_love}','M08','moment','{mid}','love');")
        self.assertEqual(r1['myReaction'], 'love')
        self.assertEqual(r1['total'], 1)
        self.assertEqual(r1['counts']['love'], 1)

        # Retry same command -> no duplicate row, no extra outbox event.
        r1_retry = self.qjson(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{cmd_love}','M08','moment','{mid}','love');")
        self.assertEqual(r1_retry['total'], 1)
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M09' AND command_id='{cmd_love}';"), '1')

        # Invalid reaction type rejected.
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','invalid');")

        # Replace Love -> Haha.
        r2 = self.qjson(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','haha');")
        self.assertEqual(r2['myReaction'], 'haha')
        self.assertEqual(r2['counts']['love'], 0)
        self.assertEqual(r2['counts']['haha'], 1)
        self.assertEqual(r2['total'], 1)

        # Partner reacts Celebrate independently.
        rb = self.qjson(f"SELECT app_internal.m09_set_reaction('{self.tok_b}','{uuid.uuid4()}','M08','moment','{mid}','celebrate');")
        self.assertEqual(rb['total'], 2)

        # Toggle Haha again removes A's reaction without touching B's.
        r3 = self.qjson(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','haha');")
        self.assertIsNone(r3['myReaction'])
        self.assertEqual(r3['total'], 1)
        self.assertEqual(r3['counts']['celebrate'], 1)

        # QA-02: Concurrent toggles from two sessions of actor A -> at most 1 active row.
        def toggle(rtype):
            return sql(
                f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{rtype}');",
                self.database,
            )

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            futs = [pool.submit(toggle, rt) for rt in ['love', 'adore', 'touched', 'special']]
            for f in futs:
                f.result()
        active_a = self.q(f"""SELECT count(*) FROM couple_interaction.reactions
          WHERE source_module='M08' AND target_type='moment' AND target_id='{mid}'
            AND actor_id='{self.owner}' AND is_active;""")
        self.assertEqual(active_a, '1')

    def test_d_m08_gates_secret_surprise_letter_and_capsule(self):
        # QA-15: Secret Surprise blocked before Reveal, allowed after Reveal.
        surprise = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.m08_plan_surprise('{self.tok_a}','{uuid.uuid4()}','{surprise}',0,
          'scheduled','Hidden','Secret content','Prep','{self.partner}',NULL,
          clock_timestamp()+interval '2 hours','UTC','secret',NULL);""")
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M08','surprise','{surprise}');")['allowedView'])
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','surprise','{surprise}');")['allowedView'])
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_b}','{uuid.uuid4()}','M08','surprise','{surprise}','love');")

        # QA-17: Love Letter blocked before Delivered, allowed after Delivered.
        letter = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_letter('{self.tok_a}','{uuid.uuid4()}','{letter}','Letter title','Body text');
SELECT app_internal.schedule_letter('{self.tok_a}','{uuid.uuid4()}','{letter}','{self.partner}',clock_timestamp()+interval '2 hours','UTC');""")
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M08','letter','{letter}');")['allowedView'])
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','letter','{letter}');")['allowedView'])

        # QA-16: Sealed Capsule blocked before unlock AND A-opened/B-unopened strict DEC-02.A4 isolation.
        cap = str(uuid.uuid4())
        due = self.q("SELECT (clock_timestamp()+interval '2 hours')::text;")
        self.q(f"""SELECT app_internal.create_capsule_draft('{self.tok_a}','{uuid.uuid4()}','{cap}','Capsule Title','{due}','UTC','countdown',NULL);
SELECT app_internal.set_capsule_recipients('{self.tok_a}','{uuid.uuid4()}','{cap}',ARRAY['{self.owner}','{self.partner}']::uuid[]);
SELECT app_internal.set_capsule_item('{self.tok_a}','{uuid.uuid4()}','{cap}',0,'text','Inside capsule',NULL,NULL);
SELECT app_internal.confirm_capsule('{self.tok_a}','{uuid.uuid4()}','{cap}',3);
SELECT app_internal.m08_seal_verified('{self.tok_a}','{uuid.uuid4()}','{cap}',true,3,'[]');""")
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M08','time_capsule','{cap}');")['allowedView'])
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','time_capsule','{cap}');")['allowedView'])

        # Advance past unlock/delivery time and run M08 workers.
        self.advance_m08(10800)
        self.q("SELECT app_internal.m08_run_letters(); SELECT app_internal.m08_run_surprises();")

        # Now Surprise is Revealed & Letter is Delivered (still NOT opened!).
        self.assertTrue(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','surprise','{surprise}');")['canReact'])
        self.assertTrue(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','letter','{letter}');")['canReact'])
        self.assertEqual(self.q(f"SELECT opened_at IS NULL FROM special_moments.letter_recipient_state WHERE letter_id='{letter}' AND recipient_id='{self.partner}';"), 't')

        # Eligible Capsule is STILL blocked before individual Open!
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M08','time_capsule','{cap}');")['allowedView'])
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','time_capsule','{cap}');")['allowedView'])

        # A opens capsule; B has NOT opened -> A allowed, B MUST stay completely blocked (DEC-02.A4).
        self.q(f"SELECT app_internal.m08_checked_capsule('{self.tok_a}','{cap}','open','[]');")
        self.assertTrue(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M08','time_capsule','{cap}');")['canReact'])
        self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','time_capsule','{cap}','special');")
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','time_capsule','{cap}');")['allowedView'])
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_list_reactions('{self.tok_b}','M08','time_capsule','{cap}');")

        # Per-account helper matches session helper (no leak to B before Open).
        self.assertEqual(self.q(f"SELECT app_internal.m09_m08_capsule_visible_for_account('{self.owner}','{cap}');"), 't')
        self.assertEqual(self.q(f"SELECT app_internal.m09_m08_capsule_visible_for_account('{self.partner}','{cap}');"), 'f')

        # B opens capsule -> now B can see and react.
        self.q(f"SELECT app_internal.m08_checked_capsule('{self.tok_b}','{cap}','open','[]');")
        self.assertTrue(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','time_capsule','{cap}');")['canReact'])
        rb = self.qjson(f"SELECT app_internal.m09_list_reactions('{self.tok_b}','M08','time_capsule','{cap}');")
        self.assertEqual(rb['total'], 1)
        self.assertEqual(rb['counts']['special'], 1)


if __name__ == '__main__':
    unittest.main()
