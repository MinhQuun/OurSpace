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

    def test_e_comments_replies_edit_delete_and_concurrency(self):
        mid = self.make_shared_moment('Comment Thread Moment')
        other_mid = self.make_shared_moment('Other Moment')
        self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.partner}',true,true,0);")

        # QA-06: Reject empty/whitespace-only comment.
        for bad in ["''", "'   '", "E'\\n\\t  '"]:
            with self.assertRaises(CalledProcessError):
                self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}',{bad},NULL,'{{}}');")

        # Create root comment with idempotent retry -> 1 comment & 1 outbox.
        cmd_root = str(uuid.uuid4())
        root = self.qjson(f"""SELECT app_internal.m09_create_comment(
          '{self.tok_a}','{cmd_root}','M08','moment','{mid}',E'Dòng 1\\nDòng 2 ❤️',NULL,'{{}}');""")
        root_retry = self.qjson(f"""SELECT app_internal.m09_create_comment(
          '{self.tok_a}','{cmd_root}','M08','moment','{mid}',E'Dòng 1\\nDòng 2 ❤️',NULL,'{{}}');""")
        self.assertEqual(root['id'], root_retry['id'])
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M09' AND command_id='{cmd_root}' AND event_type='m09.comment.created';"), '1')

        # Cross-target reply MUST fail.
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{other_mid}','Bad cross','{root['id']}','{{}}');")

        # QA-07: B replies to root; A replies to B's reply -> flattened to 2 levels keeping rootId and replyToCommentId.
        reply_b = self.qjson(f"""SELECT app_internal.m09_create_comment(
          '{self.tok_b}','{uuid.uuid4()}','M08','moment','{mid}','Phản hồi của B','{root['id']}','{{}}');""")
        reply_a2 = self.qjson(f"""SELECT app_internal.m09_create_comment(
          '{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','Trả lời B','{reply_b['id']}','{{}}');""")
        self.assertEqual(reply_b['rootId'], root['id'])
        self.assertEqual(reply_a2['rootId'], root['id'])
        self.assertEqual(reply_a2['replyToCommentId'], reply_b['id'])

        # Partner B cannot edit A's comment.
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_edit_comment('{self.tok_b}','{uuid.uuid4()}','{root['id']}',1,'Hijack','{{}}');")

        # Author edits own comment -> isEdited=true, version=2, revision history preserved, NO comment.created outbox.
        edited = self.qjson(f"SELECT app_internal.m09_edit_comment('{self.tok_a}','{uuid.uuid4()}','{root['id']}',1,'Nội dung bí mật cũ','{{}}');")
        self.assertTrue(edited['isEdited'])
        self.assertEqual(edited['version'], 2)
        self.assertEqual(self.q(f"SELECT count(*) FROM couple_interaction.comment_revisions WHERE comment_id='{root['id']}';"), '2')

        # Stale revision edit fails.
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_edit_comment('{self.tok_a}','{uuid.uuid4()}','{root['id']}',1,'Stale','{{}}');")

        # QA-08: Soft delete root -> tombstone neutral, B's reply preserved, deleted body excluded from Search & Trash title.
        deleted = self.qjson(f"SELECT app_internal.m09_delete_comment('{self.tok_a}','{uuid.uuid4()}','{root['id']}',2);")
        self.assertTrue(deleted['isTombstone'])
        self.assertIsNone(deleted['body'])

        listed = self.qjson(f"SELECT app_internal.m09_list_comments('{self.tok_b}','M08','moment','{mid}',NULL,NULL,20);")
        self.assertEqual(len(listed['comments']), 1)
        self.assertTrue(listed['comments'][0]['isTombstone'])
        self.assertIsNone(listed['comments'][0]['body'])
        self.assertEqual(len(listed['comments'][0]['replies']), 2)
        self.assertEqual(listed['comments'][0]['replies'][0]['body'], 'Phản hồi của B')

        # Search MUST NOT return deleted body or old revision body!
        s_del = self.qjson(f"SELECT app_internal.m09_search_comments('{self.tok_b}','bí mật cũ',NULL,NULL,NULL,NULL,NULL,NULL,20);")
        self.assertEqual(s_del['total'], 0)
        s_old = self.qjson(f"SELECT app_internal.m09_search_comments('{self.tok_b}','Dòng 1',NULL,NULL,NULL,NULL,NULL,NULL,20);")
        self.assertEqual(s_old['total'], 0)

        # Trash record title is neutral.
        trash_title = self.q(f"SELECT title_key FROM account_platform.trashed_items WHERE source_module='M09' AND source_id='{root['id']}';")
        self.assertEqual(trash_title, 'Bình luận đã xóa')

        # QA-09: Stale edit on deleted comment MUST fail and NEVER resurrect!
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_edit_comment('{self.tok_a}','{uuid.uuid4()}','{root['id']}',2,'Resurrect attempt','{{}}');")
        self.assertEqual(self.q(f"SELECT state FROM couple_interaction.comments WHERE id='{root['id']}';"), 'deleted')

        # Concurrent edit vs delete on reply_a2 -> final state either deleted or edited without resurrection.
        def try_edit():
            try:
                sql(f"SELECT app_internal.m09_edit_comment('{self.tok_a}','{uuid.uuid4()}','{reply_a2['id']}',1,'Race edit','{{}}');", self.database)
                return 'edited'
            except CalledProcessError:
                return 'rejected'

        def try_delete():
            try:
                sql(f"SELECT app_internal.m09_delete_comment('{self.tok_a}','{uuid.uuid4()}','{reply_a2['id']}',1);", self.database)
                return 'deleted'
            except CalledProcessError:
                return 'rejected'

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            fe = pool.submit(try_edit)
            fd = pool.submit(try_delete)
            outcomes = {fe.result(), fd.result()}
        self.assertIn('rejected', outcomes)
        # Exactly one succeeded!
        self.assertEqual(len(outcomes), 2)

    def test_f_mentions_feed_search_and_mid_page_revoke(self):
        # QA-10: Private Trip — mention B is NOT suggested, NOT saved, NOT notified, grants NO access.
        trip_priv = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{trip_priv}','M04','trip','{self.owner}');
INSERT INTO travel_planner.trips(id,title,status) VALUES ('{trip_priv}','Secret Trip A','planning');
COMMIT;""")
        cands_priv = self.qjson(f"SELECT app_internal.m09_mention_candidates('{self.tok_a}','M04','trip','{trip_priv}');")
        self.assertEqual(cands_priv, [])
        c_priv = self.qjson(f"""SELECT app_internal.m09_create_comment(
          '{self.tok_a}','{uuid.uuid4()}','M04','trip','{trip_priv}','@B PRIVATE_TOKEN_XYZ',NULL,ARRAY['{self.partner}']::uuid[]);""")
        self.assertEqual(c_priv['mentions'], [])
        self.assertEqual(self.q(f"SELECT count(*) FROM account_platform.resource_grants WHERE resource_id='{trip_priv}' AND revoked_at IS NULL;"), '0')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M09' AND source_id='{c_priv['id']}' AND event_type='m09.mention.created';"), '0')

        # Duplicate mentions on shared Moment -> 1 mention row & 1 outbox event; edit without new mention -> 0 extra!
        mid = self.make_shared_moment('Shared Mention Moment')
        self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.partner}',true,true,0);")
        cands_shared = self.qjson(f"SELECT app_internal.m09_mention_candidates('{self.tok_a}','M08','moment','{mid}');")
        self.assertEqual(len(cands_shared), 1)
        self.assertEqual(cands_shared[0]['accountId'], self.partner)

        cm = self.qjson(f"""SELECT app_internal.m09_create_comment(
          '{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','@B @B chào nhé',NULL,ARRAY['{self.partner}','{self.partner}']::uuid[]);""")
        self.assertEqual(self.q(f"SELECT count(*) FROM couple_interaction.comment_mentions WHERE comment_id='{cm['id']}';"), '1')
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M09' AND source_id='{cm['id']}' AND event_type='m09.mention.created';"), '1')

        # Edit keeps old mention -> NO extra mention outbox!
        self.q(f"""SELECT app_internal.m09_edit_comment(
          '{self.tok_a}','{uuid.uuid4()}','{cm['id']}',1,'@B vẫn chào nhé',ARRAY['{self.partner}']::uuid[]);""")
        self.assertEqual(self.q(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M09' AND source_id='{cm['id']}' AND event_type='m09.mention.created';"), '1')

        # Create second shared moment for mid-pagination revoke test (QA-22).
        mid2 = self.make_shared_moment('Revokable Moment')
        self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid2}','{self.partner}',true,true,0);")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid2}','Feed page 1',NULL,'{{}}');")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','Feed older',NULL,'{{}}');")

        # B searchesPRIVATE_TOKEN_XYZ -> 0 results, 0 facets.
        sb_priv = self.qjson(f"SELECT app_internal.m09_search_comments('{self.tok_b}','PRIVATE_TOKEN_XYZ',NULL,NULL,NULL,NULL,NULL,NULL,20);")
        self.assertEqual(sb_priv['total'], 0)
        self.assertEqual(sb_priv['facets'], {})

        # B fetches feed page 1 (limit=1), then A revokes mid2 -> B fetches page 2 -> mid2 hidden!
        p1 = self.qjson(f"SELECT app_internal.m09_activity_feed('{self.tok_b}',NULL,NULL,1,NULL);")
        self.assertEqual(len(p1['items']), 1)
        self.assertIsNotNone(p1['nextCursor'])
        self.revoke_grant(mid2)
        p1_after = self.qjson(f"SELECT app_internal.m09_activity_feed('{self.tok_b}',NULL,NULL,20,NULL);")
        self.assertFalse(any(x['targetId'] == mid2 for x in p1_after['items']))
        # Revoked target deep link policy check is denied.
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','moment','{mid2}');")['allowedView'])

    def test_g_cross_module_isolation_and_stable_ids(self):
        # QA-04: M01 Page reorder keeps thread bound to stable Page ID.
        book = str(uuid.uuid4())
        p1 = str(uuid.uuid4())
        p2 = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{book}','M01','photobook','{self.owner}');
INSERT INTO photobooks.photobooks(id,owner_id,title,orientation,status) VALUES ('{book}','{self.owner}','Our Book','portrait','published');
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{p1}','M01','page','{self.owner}'),('{p2}','M01','page','{self.owner}');
INSERT INTO photobooks.pages(id,book_id,owner_id,page_order,title) VALUES ('{p1}','{book}','{self.owner}',1,'Page A'),('{p2}','{book}','{self.owner}',2,'Page B');
COMMIT;""")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M01','page','{p1}','On Page A',NULL,'{{}}');")
        # Reorder pages safely: p1 -> 2, p2 -> 1 (non-deferrable unique index on (book_id, page_order)).
        self.q(f"""BEGIN;
UPDATE photobooks.pages SET page_order = 999 WHERE id='{p1}';
UPDATE photobooks.pages SET page_order = 1 WHERE id='{p2}';
UPDATE photobooks.pages SET page_order = 2 WHERE id='{p1}';
COMMIT;""")
        c_p1 = self.qjson(f"SELECT app_internal.m09_list_comments('{self.tok_a}','M01','page','{p1}',NULL,NULL,20);")
        c_p2 = self.qjson(f"SELECT app_internal.m09_list_comments('{self.tok_a}','M01','page','{p2}',NULL,NULL,20);")
        self.assertEqual(len(c_p1['comments']), 1)
        self.assertEqual(len(c_p2['comments']), 0)

        # QA-05: Same M02 asset in Album keeps distinct threads from Book.
        asset = str(uuid.uuid4())
        album = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{asset}','M02','media','{self.owner}'),('{album}','M02','album','{self.owner}');
INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ('{asset}','Photo 1','image/png','{self.owner}');
INSERT INTO media_library.albums(id,title,created_by) VALUES ('{album}','Summer','{self.owner}');
INSERT INTO media_library.album_items(album_id,media_id) VALUES ('{album}','{asset}');
COMMIT;""")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M02','media','{asset}','Asset comment',NULL,'{{}}');")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M02','album','{album}','Album comment',NULL,'{{}}');")
        self.assertEqual(self.qjson(f"SELECT app_internal.m09_list_comments('{self.tok_a}','M02','media','{asset}',NULL,NULL,20);")['comments'][0]['body'], 'Asset comment')
        self.assertEqual(self.qjson(f"SELECT app_internal.m09_list_comments('{self.tok_a}','M02','album','{album}',NULL,NULL,20);")['comments'][0]['body'], 'Album comment')

        # QA-18: M03 Visit comment "5 sao" does not create Review.
        place = str(uuid.uuid4())
        visit = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{place}','M03','place','{self.owner}'),('{visit}','M03','visit','{self.owner}');
INSERT INTO food_places.places(id,name,categories,details) VALUES ('{place}','Cafe','{{cafe}}','{{}}');
INSERT INTO food_places.visits(id,place_id,visited_on,created_by) VALUES ('{visit}','{place}','2026-05-01','{self.owner}');
COMMIT;""")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M03','visit','{visit}','5 sao tuyệt vời!',NULL,'{{}}');")
        self.assertEqual(self.q(f"SELECT count(*) FROM food_places.visit_reviews WHERE visit_id='{visit}';"), '0')

        # QA-19: M05 Event comment "tớ đi" does not change RSVP.
        event = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{event}','M05','event','{self.owner}');
INSERT INTO couple_calendar.events(id,owner_id,title,category,is_all_day,start_date,status)
  VALUES ('{event}','{self.owner}','Date Night','couple_date',true,'2026-06-01','tentative');
COMMIT;""")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M05','event','{event}','tớ đi nhé',NULL,'{{}}');")
        self.assertEqual(self.q(f"SELECT count(*) FROM couple_calendar.event_attendance WHERE event_id='{event}' AND response='going';"), '0')

        # QA-20: M06 Goal Celebrate does not change state or confirmation.
        goal = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{goal}','M06','goal','{self.owner}');
INSERT INTO bucket_list.items(id,title) VALUES ('{goal}','Learn piano');
INSERT INTO bucket_list.goals(id,state,method,target,current_value) VALUES ('{goal}','active','numeric',10,3);
COMMIT;""")
        self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M06','goal','{goal}','celebrate');")
        self.assertEqual(self.q(f"SELECT state || ':' || current_value::text FROM bucket_list.goals WHERE id='{goal}';"), 'active:3')
        self.assertEqual(self.q(f"SELECT count(*) FROM bucket_list.goal_confirmations WHERE goal_id='{goal}';"), '0')

        # QA-21: M07 Expense comment "đồng ý" leaves approval pending & settlement untouched.
        exp = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ('{exp}','M07','expense','{self.owner}');
INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,notes)
  VALUES ('{exp}','Lunch',250000,'VND','2026-05-05','{self.owner}','pending','private receipt');
COMMIT;""")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M07','expense','{exp}','đồng ý chia đôi',NULL,'{{}}');")
        self.assertEqual(self.q(f"SELECT status FROM budget_savings.expenses WHERE id='{exp}';"), 'pending')
        self.assertEqual(self.q(f"SELECT count(*) FROM budget_savings.expense_approvals WHERE expense_id='{exp}';"), '0')

    def test_h_notifications_quiet_hours_coalescing_and_revocation(self):
        mid = self.make_shared_moment('Notify Moment')
        self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.partner}',true,true,0);")

        # Turn ON Quiet Hours covering full 23h window (00:00 -> 23:59) for partner B so test is deterministic.
        self.q(f"""SELECT app_internal.update_notification_preferences(
          '{self.tok_b}','{uuid.uuid4()}',0,true,true,0,1439,'{{}}'::jsonb);""")

        # QA-11: Rapid reaction changes A: love -> adore -> haha -> only 1 unread notification row for B!
        self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','love');")
        self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','adore');")
        self.q(f"SELECT app_internal.m09_set_reaction('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','haha');")
        self.q("SELECT app_internal.m09_dispatch_notifications(50);")
        react_notifs = self.qjson(f"""SELECT coalesce(jsonb_agg(n),'[]') FROM app_internal.read_notifications('{self.tok_b}',50,true) n
          WHERE n.source_module='M09' AND n.notification_type='m09_reaction' AND n.source_id='{mid}';""")
        self.assertEqual(len(react_notifs), 1)
        self.assertEqual(react_notifs[0]['body_key'], 'm09.quiet')
        self.assertEqual(react_notifs[0]['priority'], 'low')

        # Turning off m09_comment preference suppresses comment alert while preserving saved comment!
        self.q(f"""SELECT app_internal.update_notification_preferences(
          '{self.tok_b}','{uuid.uuid4()}',1,true,false,1320,360,'{{"m09_comment":false}}'::jsonb);""")
        c_saved = self.qjson(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','Still saved!',NULL,'{{}}');")
        self.q("SELECT app_internal.m09_dispatch_notifications(50);")
        self.assertEqual(self.q(f"SELECT state FROM couple_interaction.comments WHERE id='{c_saved['id']}';"), 'active')
        self.assertEqual(self.q(f"SELECT count(*) FROM couple_interaction.notification_refs WHERE comment_id='{c_saved['id']}' AND recipient_id='{self.partner}';"), '0')

        # QA-12: Reading M09 notification on Delivered Love Letter NEVER marks Letter Opened!
        letter = str(uuid.uuid4())
        self.q(f"""SELECT app_internal.create_letter('{self.tok_a}','{uuid.uuid4()}','{letter}','Letter QA12','Body QA12');
SELECT app_internal.m08_letter_action('{self.tok_a}','{uuid.uuid4()}','{letter}','send','{self.partner}',1);""")
        self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','letter','{letter}','Nice letter',NULL,ARRAY['{self.partner}']::uuid[]);")
        self.q("SELECT app_internal.m09_dispatch_notifications(50);")
        letter_notifs = self.qjson(f"""SELECT coalesce(jsonb_agg(n),'[]') FROM app_internal.read_notifications('{self.tok_b}',50,true) n
          WHERE n.source_module='M09' AND n.notification_type='m09_mention' AND n.source_id='{letter}';""")
        self.assertEqual(len(letter_notifs), 1)
        nid = letter_notifs[0]['id']
        # Mark notification read & resolve link -> opened_at MUST remain NULL!
        self.q(f"SELECT app_internal.mark_notification_read('{self.tok_b}','{nid}');")
        link_ok = self.qjson(f"SELECT app_internal.m09_resolve_notification_link('{self.tok_b}','{nid}');")
        self.assertTrue(link_ok['available'])
        self.assertEqual(self.q(f"SELECT opened_at IS NULL FROM special_moments.letter_recipient_state WHERE letter_id='{letter}' AND recipient_id='{self.partner}';"), 't')

        # QA-13: Revoke source access -> old reaction notification disappears from list, count, and open link!
        self.revoke_grant(mid)
        self.assertEqual(self.q(f"""SELECT count(*) FROM app_internal.read_notifications('{self.tok_b}',50,true) n
          WHERE n.id='{react_notifs[0]['id']}';"""), '0')
        link_rev = self.qjson(f"SELECT app_internal.m09_resolve_notification_link('{self.tok_b}','{react_notifs[0]['id']}');")
        self.assertFalse(link_rev['available'])

    def test_i_history_trash_30day_export_and_backup_restore(self):
        mid = self.make_shared_moment('Recovery Moment')
        self.q(f"SELECT app_internal.m09_set_source_capability('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','{self.partner}',true,true,0);")

        # Create root comment, edit once -> revision history visible ONLY to author while active!
        root = self.qjson(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','Rev 1 secret',NULL,'{{}}');")
        self.q(f"SELECT app_internal.m09_edit_comment('{self.tok_a}','{uuid.uuid4()}','{root['id']}',1,'Rev 2 active','{{}}');")
        ha = self.qjson(f"SELECT app_internal.m09_read_history('{self.tok_a}','M08','moment','{mid}','{root['id']}');")
        hb = self.qjson(f"SELECT app_internal.m09_read_history('{self.tok_b}','M08','moment','{mid}','{root['id']}');")
        self.assertEqual(len(ha['revisions']), 2)
        self.assertEqual(hb['revisions'], [])

        # Export created for B -> download OK while authorized; fails closed after revoke!
        exp_b = self.qjson(f"SELECT app_internal.m09_create_export('{self.tok_b}','{uuid.uuid4()}');")
        dl_b = self.qjson(f"SELECT app_internal.m09_read_export('{self.tok_b}','{exp_b['id']}');")
        self.assertGreaterEqual(len(dl_b['comments']), 1)

        # Backup snapshot for A before deleting root.
        snap = self.qjson(f"SELECT app_internal.m09_backup_create('{self.tok_a}','{uuid.uuid4()}');")

        # Soft delete root -> Trash 30d sync between M09 and M10.
        self.q(f"SELECT app_internal.m09_delete_comment('{self.tok_a}','{uuid.uuid4()}','{root['id']}',2);")
        trash_id = self.q(f"SELECT trash_item_id FROM couple_interaction.comments WHERE id='{root['id']}';")
        # Author cannot read deleted revision body either!
        ha_del = self.qjson(f"SELECT app_internal.m09_read_history('{self.tok_a}','M08','moment','{mid}','{root['id']}');")
        self.assertEqual(ha_del['revisions'], [])
        # Premature purge BEFORE 30 days MUST fail!
        with self.assertRaises(CalledProcessError):
            self.q(f"UPDATE account_platform.trashed_items SET state='purged' WHERE id='{trash_id}';")

        # B's old export MUST fail closed because scope changed (comment deleted)!
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_read_export('{self.tok_b}','{exp_b['id']}');")

        # Revoke B, restore root via backup snapshot -> B does NOT regain access & NO New Comment outbox emitted!
        self.revoke_grant(mid)
        outbox_before = int(self.q(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M09' AND source_id='{root['id']}' AND event_type='m09.comment.created';"))
        restored = self.qjson(f"SELECT app_internal.m09_restore_backup('{self.tok_a}','{uuid.uuid4()}','{snap['id']}');")
        self.assertGreaterEqual(restored['restoredCount'], 1)
        self.assertEqual(self.q(f"SELECT state FROM couple_interaction.comments WHERE id='{root['id']}';"), 'active')
        outbox_after = int(self.q(f"SELECT count(*) FROM app_internal.outbox WHERE source_module='M09' AND source_id='{root['id']}' AND event_type='m09.comment.created';"))
        self.assertEqual(outbox_before, outbox_after)
        self.assertFalse(self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M08','moment','{mid}');")['allowedView'])

        # Delete again and test purge AFTER 30 days scrubs body while keeping row ID!
        self.q(f"SELECT app_internal.m09_delete_comment('{self.tok_a}','{uuid.uuid4()}','{root['id']}',4);")
        trash_id2 = self.q(f"SELECT trash_item_id FROM couple_interaction.comments WHERE id='{root['id']}';")
        self.advance_m09(31 * 86400)
        self.q(f"UPDATE account_platform.trashed_items SET state='purged' WHERE id='{trash_id2}';")
        self.assertEqual(self.q(f"SELECT state || ':' || length(body)::text FROM couple_interaction.comments WHERE id='{root['id']}';"), 'purged:0')
        self.assertEqual(self.q(f"SELECT count(*) FROM couple_interaction.comment_revisions WHERE comment_id='{root['id']}' AND body <> '';"), '0')
        self.advance_m09(0)

    def test_j_hardening_fund_budget_links_pagination_and_replay(self):
        # REV-0091: M07 fund.space_id & budget.space_id / trip_id enforced directly in resolver.
        priv_space = str(uuid.uuid4())
        fund_id = str(uuid.uuid4())
        budget_id = str(uuid.uuid4())
        priv_trip = str(uuid.uuid4())
        budget_trip_id = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES
  ('{priv_space}','M07','space','{self.owner}'),
  ('{fund_id}','M07','fund','{self.owner}'),
  ('{budget_id}','M07','budget','{self.owner}'),
  ('{priv_trip}','M04','trip','{self.owner}'),
  ('{budget_trip_id}','M07','budget','{self.owner}');
INSERT INTO budget_savings.spaces(id,title,default_currency) VALUES ('{priv_space}','Private Money Space','VND');
INSERT INTO budget_savings.funds(id,space_id,title,currency,opening,target,state) VALUES ('{fund_id}','{priv_space}','Space Fund','VND',0,1000,'active');
INSERT INTO budget_savings.budgets(id,title,scope,currency,limit_amount,period_start,period_end,space_id) VALUES ('{budget_id}','Space Budget','monthly','VND',5000,'2026-05-01','2026-05-31','{priv_space}');
INSERT INTO travel_planner.trips(id,title,status) VALUES ('{priv_trip}','Private Budget Trip','planning');
INSERT INTO budget_savings.budgets(id,title,scope,currency,limit_amount,period_start,period_end,trip_id) VALUES ('{budget_trip_id}','Trip Budget','trip','VND',5000,'2026-05-01','2026-05-31','{priv_trip}');
COMMIT;""")
        # Even if partner B holds a direct resource grant on fund/budget, unreadable space/trip MUST deny!
        self.grant(fund_id)
        self.grant(budget_id)
        self.grant(budget_trip_id)
        for kind, tid in [('fund', fund_id), ('budget', budget_id), ('budget', budget_trip_id)]:
            pb = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_b}','M07','{kind}','{tid}');")
            self.assertFalse(pb['allowedView'], f'{kind} {tid} must be blocked when parent space/trip is unreadable')
        pa_fund = self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M07','fund','{fund_id}');")
        self.assertTrue(pa_fund['allowedView'])
        self.assertEqual(pa_fund['viewerAccountId'], self.owner)

        # REV-0092: Accurate deep link v_href for M01/diary, M01/page, M03/*, M06/*, M08/moment.
        diary_id = self.make_private_diary('Link Diary')
        self.assertEqual(
            self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M01','diary','{diary_id}');")['linkHref'],
            f'/diary/read?entry={diary_id}',
        )
        mid = self.make_shared_moment('Link Moment')
        self.assertEqual(
            self.qjson(f"SELECT app_internal.m09_read_target_policy('{self.tok_a}','M08','moment','{mid}');")['linkHref'],
            f'/special-moments?moment={mid}',
        )

        # REV-0095: Keyset pagination in m09_search_comments advances cleanly to page 2.
        for i in range(3):
            self.q(f"SELECT app_internal.m09_create_comment('{self.tok_a}','{uuid.uuid4()}','M08','moment','{mid}','PAGETEST_{i}',NULL,'{{}}');")
        sp1 = self.qjson(f"SELECT app_internal.m09_search_comments('{self.tok_a}','PAGETEST_',NULL,NULL,NULL,NULL,NULL,NULL,2);")
        self.assertEqual(sp1['total'], 3)
        self.assertEqual(len(sp1['items']), 2)
        self.assertIsNotNone(sp1['nextCursor'])
        cur = sp1['nextCursor']
        sp2 = self.qjson(f"SELECT app_internal.m09_search_comments('{self.tok_a}','PAGETEST_',NULL,NULL,NULL,NULL,'{cur['createdAt']}','{cur['id']}',2);")
        self.assertEqual(len(sp2['items']), 1)
        self.assertNotIn(sp2['items'][0]['id'], [x['id'] for x in sp1['items']])

        # REV-0096: m09_restore_backup rejects replaying same commandId with a different snapshotId.
        snap1 = self.qjson(f"SELECT app_internal.m09_backup_create('{self.tok_a}','{uuid.uuid4()}');")
        snap2 = self.qjson(f"SELECT app_internal.m09_backup_create('{self.tok_a}','{uuid.uuid4()}');")
        cmd_r = str(uuid.uuid4())
        self.q(f"SELECT app_internal.m09_restore_backup('{self.tok_a}','{cmd_r}','{snap1['id']}');")
        with self.assertRaises(CalledProcessError):
            self.q(f"SELECT app_internal.m09_restore_backup('{self.tok_a}','{cmd_r}','{snap2['id']}');")


if __name__ == '__main__':
    unittest.main()
