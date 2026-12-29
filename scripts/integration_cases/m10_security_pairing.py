"""Stage 13.03 integration tests: Pairing/Space name masking, idempotent
pairing creation, hashed-subject auth rate limiting, and redacted ST-24 activity."""
import base64
import hashlib
import hmac
import json
import secrets
import subprocess
import time
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10SecurityPairingTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_sec_' + uuid.uuid4().hex[:12]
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
UPDATE account_platform.profiles SET display_name='Partner A Name' WHERE user_id='{self.a}';
UPDATE account_platform.profiles SET display_name='Partner B Name' WHERE user_id='{self.b}';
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

    def test_pairing_idempotent_create_and_name_masking(self):
        inv_id = str(uuid.uuid4())
        tok_hash = hashlib.sha256(b'proposal-secret-1').hexdigest()
        other_hash = hashlib.sha256(b'proposal-secret-2').hexdigest()

        first = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.create_pairing_invitation('{self.tok_a}','{inv_id}','{tok_hash}') t;")
        replay = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.create_pairing_invitation('{self.tok_a}','{inv_id}','{tok_hash}') t;")
        self.assertEqual(first['id'], inv_id)
        self.assertEqual(replay['id'], inv_id)
        self.assertEqual(self.q("SELECT count(*) FROM account_platform.pairing_invitations;"), '1')
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT * FROM app_internal.create_pairing_invitation('{self.tok_a}','{inv_id}','{other_hash}');")

        # Pending: creator name visible to valid holder.
        pending = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.inspect_pairing_invitation('{self.tok_b}','{inv_id}','{tok_hash}') t;")
        self.assertEqual(pending['creator_name'], 'Partner A Name')

        # Revoked: creator name MUST be masked (NULL), also via list_pairing_invitations.
        self.rt(f"SELECT * FROM app_internal.decide_pairing_invitation('{self.tok_a}','{uuid.uuid4()}','{inv_id}','revoke',NULL);")
        revoked = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.inspect_pairing_invitation('{self.tok_a}','{inv_id}',NULL) t;")
        self.assertEqual(revoked['state'], 'revoked')
        self.assertIsNone(revoked['creator_name'])
        listed = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_pairing_invitations('{self.tok_a}') t WHERE t.id='{inv_id}';")
        self.assertIsNone(listed[0]['creator_name'])

        # Rejected: both creator_name and recipient_name MUST be masked (NULL).
        rej_inv = str(uuid.uuid4())
        rej_hash = hashlib.sha256(b'proposal-reject').hexdigest()
        self.rt(f"SELECT * FROM app_internal.create_pairing_invitation('{self.tok_a}','{rej_inv}','{rej_hash}');")
        self.rt(f"SELECT * FROM app_internal.decide_pairing_invitation('{self.tok_b}','{uuid.uuid4()}','{rej_inv}','reject','{rej_hash}');")
        rejected = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.inspect_pairing_invitation('{self.tok_a}','{rej_inv}',NULL) t;")
        self.assertEqual(rejected['state'], 'rejected')
        self.assertIsNone(rejected['creator_name'])
        self.assertIsNone(rejected['recipient_name'])

        # Non-participant with wrong token cannot inspect pending invitation.
        wrong_inv = str(uuid.uuid4())
        wrong_hash = hashlib.sha256(b'proposal-wrong').hexdigest()
        self.rt(f"SELECT * FROM app_internal.create_pairing_invitation('{self.tok_a}','{wrong_inv}','{wrong_hash}');")
        self.assertEqual(
            self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.inspect_pairing_invitation('{self.tok_b}','{wrong_inv}','{other_hash}') t;"),
            [],
        )
        self.rt(f"SELECT * FROM app_internal.decide_pairing_invitation('{self.tok_a}','{uuid.uuid4()}','{wrong_inv}','revoke',NULL);")

        # Expired: creator name MUST be masked (NULL).
        exp_inv = str(uuid.uuid4())
        exp_hash = hashlib.sha256(b'proposal-expired').hexdigest()
        self.q(f"""WITH ts AS (SELECT clock_timestamp()-interval '49 hours' AS t)
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash,created_at,expires_at)
  SELECT '{exp_inv}','{self.a}','{exp_hash}',ts.t,ts.t+interval '48 hours' FROM ts;""")
        expired = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.inspect_pairing_invitation('{self.tok_a}','{exp_inv}',NULL) t;")
        self.assertEqual(expired['state'], 'expired')
        self.assertIsNone(expired['creator_name'])

        # Active -> Frozen -> Closed Space: partner_name visible while active/frozen, masked (NULL) once closed.
        pair_inv = str(uuid.uuid4())
        pair_hash = hashlib.sha256(b'proposal-pair').hexdigest()
        self.rt(f"SELECT * FROM app_internal.create_pairing_invitation('{self.tok_a}','{pair_inv}','{pair_hash}');")
        self.rt(f"SELECT * FROM app_internal.decide_pairing_invitation('{self.tok_b}','{uuid.uuid4()}','{pair_inv}','accept','{pair_hash}');")
        space_id = self.rt(f"SELECT app_internal.confirm_pairing('{self.tok_a}','{uuid.uuid4()}','{pair_inv}','{self.b}',2,true);")
        spaces_active = self.rt_json(f"SELECT json_agg(row_to_json(t)) FROM app_internal.list_my_spaces('{self.tok_a}') t;")
        self.assertEqual(spaces_active[0]['partner_name'], 'Partner B Name')

        self.q(f"""BEGIN;
INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
  VALUES ('{space_id}','{self.a}',clock_timestamp()-interval '31 days');
UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{space_id}';
UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{space_id}';
COMMIT;""")
        self.rt(f"SELECT app_internal.finalize_expired_space('{self.tok_a}','{uuid.uuid4()}','{space_id}');")
        spaces_closed = self.rt_json(f"SELECT json_agg(row_to_json(t)) FROM app_internal.list_my_spaces('{self.tok_a}') t;")
        self.assertEqual(spaces_closed[0]['state'], 'closed')
        self.assertIsNone(spaces_closed[0]['partner_name'])

        inv_closed = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.inspect_pairing_invitation('{self.tok_a}','{pair_inv}',NULL) t;")
        self.assertIsNone(inv_closed['creator_name'])
        self.assertIsNone(inv_closed['recipient_name'])

    def test_auth_rate_limits_and_least_privilege(self):
        subject = hashlib.sha256(b'alice@ourspace.test').hexdigest()
        # Reject raw email / non-hex hash.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt("SELECT * FROM app_internal.consume_auth_rate_limit('login_fail','alice@ourspace.test');")
        # Direct table access denied for ourspace_runtime.
        for tbl in ['app_internal.auth_rate_buckets', 'app_internal.auth_rate_policies', 'account_platform.security_events']:
            with self.assertRaises(subprocess.CalledProcessError):
                self.rt(f"SELECT * FROM {tbl};")

        # password_recovery policy allows 5 requests per window, 6th is denied with just_blocked=true, 7th just_blocked=false.
        for i in range(5):
            row = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.consume_auth_rate_limit('password_recovery','{subject}') t;")
            self.assertTrue(row['allowed'], f'attempt {i+1} should be allowed')
            self.assertFalse(row['just_blocked'])
        blocked = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.consume_auth_rate_limit('password_recovery','{subject}') t;")
        self.assertFalse(blocked['allowed'])
        self.assertTrue(blocked['just_blocked'])
        self.assertGreater(blocked['retry_after'], 0)
        blocked_again = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.consume_auth_rate_limit('password_recovery','{subject}') t;")
        self.assertFalse(blocked_again['allowed'])
        self.assertFalse(blocked_again['just_blocked'])
        chk = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.check_auth_rate_limit('password_recovery','{subject}') t;")
        self.assertFalse(chk['allowed'])

        # Reset validates inputs and clears bucket.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt("SELECT app_internal.reset_auth_rate_limit('bogus_action','alice@ourspace.test');")
        self.rt(f"SELECT app_internal.reset_auth_rate_limit('password_recovery','{subject}');")
        chk_after = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.check_auth_rate_limit('password_recovery','{subject}') t;")
        self.assertTrue(chk_after['allowed'])

    def test_security_activity_isolation_and_redaction(self):
        # Pair A and B into an active Space to verify real Partner isolation.
        pair_inv = str(uuid.uuid4())
        pair_hash = hashlib.sha256(b'pair-iso-test').hexdigest()
        self.rt(f"SELECT * FROM app_internal.create_pairing_invitation('{self.tok_a}','{pair_inv}','{pair_hash}');")
        self.rt(f"SELECT * FROM app_internal.decide_pairing_invitation('{self.tok_b}','{uuid.uuid4()}','{pair_inv}','accept','{pair_hash}');")
        self.rt(f"SELECT app_internal.confirm_pairing('{self.tok_a}','{uuid.uuid4()}','{pair_inv}','{self.b}',2,true);")

        # Record events for A and B separately, plus trigger transactional session revocation.
        self.rt(f"SELECT app_internal.record_my_security_event('{self.tok_a}','login_succeeded','allowed');")
        self.rt(f"SELECT app_internal.record_my_security_event('{self.tok_a}','mfa_enabled','allowed');")
        self.rt(f"SELECT app_internal.record_my_security_event('{self.tok_b}','mfa_failed','denied');")
        other_sess = str(uuid.uuid4())
        self.q(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{other_sess}','{self.a}',repeat('e',64),clock_timestamp()+interval '1 hour');")
        self.assertEqual(self.rt(f"SELECT app_internal.revoke_session('{self.tok_a}','{other_sess}');"), 't')

        # Limit clamping (0, -1, 1000, NULL) never errors or exceeds 100.
        for lim in ['0', '-1', '1000', 'NULL']:
            self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_my_security_activity('{self.tok_a}',{lim}) t;")

        # Invalid event type or outcome rejected.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.record_my_security_event('{self.tok_a}','secret_dump','allowed');")
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.record_my_security_event('{self.tok_a}','login_succeeded','bogus');")

        # A MUST see own security + session_revoked + M10 audit events, NEVER B's mfa_failed or pairing.accept!
        events_a = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_my_security_activity('{self.tok_a}',50) t;")
        types_a = {e['event_type'] for e in events_a}
        self.assertIn('login_succeeded', types_a)
        self.assertIn('mfa_enabled', types_a)
        self.assertIn('session_revoked', types_a)
        self.assertIn('pairing.invite', types_a)
        self.assertIn('pairing.confirm', types_a)
        self.assertNotIn('pairing.accept', types_a)
        self.assertNotIn('mfa_failed', types_a)
        self.assertNotIn(pair_hash, json.dumps(events_a))

        # B MUST only see own mfa_failed + pairing.accept events.
        events_b = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_my_security_activity('{self.tok_b}',50) t;")
        self.assertEqual({e['event_type'] for e in events_b}, {'mfa_failed', 'pairing.accept'})

        # Revoked session cannot record or read security activity.
        self.q(f"UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash='{self.tok_a}';")
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.record_my_security_event('{self.tok_a}','logout','allowed');")
        revoked_list = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_my_security_activity('{self.tok_a}',50) t;")
        self.assertEqual(revoked_list, [])

    def test_mfa_removal_receipt_renewal_preserves_state_and_logs_event(self):
        key = secrets.token_urlsafe(48)
        self.q(f"INSERT INTO app_internal.auth_verifier VALUES (true, 'https://auth.ourspace.test', '{key}');")

        def make_jwt(sub, aal='aal2'):
            def encode(value):
                return base64.urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip('=')
            now = int(time.time())
            payload = dict(iss='https://auth.ourspace.test', aud='authenticated', role='authenticated',
                           sub=sub, email='synthetic@ourspace.test', is_anonymous=False,
                           aal=aal, iat=now - 5, exp=now + 300)
            body = encode({'alg': 'HS256', 'typ': 'JWT'}) + '.' + encode(payload)
            sig = base64.urlsafe_b64encode(hmac.new(key.encode(), body.encode(), hashlib.sha256).digest()).decode().rstrip('=')
            return body + '.' + sig

        def new_session(sub):
            tok = secrets.token_hex(32)
            self.q(f"INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ('{uuid.uuid4()}','{sub}','{tok}',clock_timestamp()+interval '1 hour');")
            return tok

        # Case 1: verified -> cancelling -> renew receipt stays 'cancelling'.
        enr_cancel = str(uuid.uuid4())
        fac_cancel = str(uuid.uuid4())
        self.q(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{enr_cancel}','{self.a}');")
        self.q(f"UPDATE account_platform.mfa_enrollments SET provider_factor_id='{fac_cancel}', verified_at=clock_timestamp(), state='verified' WHERE id='{enr_cancel}';")
        ver = int(self.q(f"SELECT version FROM account_platform.mfa_enrollments WHERE id='{enr_cancel}';"))
        tok1 = new_session(self.a)
        jwt_aal2 = make_jwt(self.a, 'aal2')
        r1 = hashlib.sha256(b'receipt-c-1').hexdigest()
        r2 = hashlib.sha256(b'receipt-c-2').hexdigest()

        # Negative: AAL1 must be rejected.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.authorize_mfa_removal('{tok1}','{make_jwt(self.a, 'aal1')}','{enr_cancel}',{ver},'{r1}');")

        self.assertEqual(
            self.rt(f"SELECT app_internal.authorize_mfa_removal('{tok1}','{jwt_aal2}','{enr_cancel}',{ver},'{r1}');"),
            'cancelling',
        )
        # Negative: stale version rejected.
        tok2 = new_session(self.a)
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.authorize_mfa_removal('{tok2}','{jwt_aal2}','{enr_cancel}',{ver},'{r2}');")
        # Renew from 'cancelling' must succeed and preserve 'cancelling'.
        ver2 = int(self.q(f"SELECT version FROM account_platform.mfa_enrollments WHERE id='{enr_cancel}';"))
        self.assertEqual(
            self.rt(f"SELECT app_internal.authorize_mfa_removal('{tok2}','{jwt_aal2}','{enr_cancel}',{ver2},'{r2}');"),
            'cancelling',
        )
        self.assertEqual(self.q(f"SELECT removal_receipt_hash FROM account_platform.mfa_enrollments WHERE id='{enr_cancel}';"), r2)
        self.q(f"UPDATE account_platform.mfa_enrollments SET state='cancelled' WHERE id='{enr_cancel}';")
        ver_done = int(self.q(f"SELECT version FROM account_platform.mfa_enrollments WHERE id='{enr_cancel}';"))
        tok_done = new_session(self.a)
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(f"SELECT app_internal.authorize_mfa_removal('{tok_done}','{jwt_aal2}','{enr_cancel}',{ver_done},'{r1}');")

        # Case 2: enabled -> disabling -> renew receipt stays 'disabling'.
        enr_dis = str(uuid.uuid4())
        fac_dis = str(uuid.uuid4())
        self.q(f"INSERT INTO account_platform.mfa_enrollments(id,account_id) VALUES ('{enr_dis}','{self.a}');")
        self.q(f"UPDATE account_platform.mfa_enrollments SET provider_factor_id='{fac_dis}', verified_at=clock_timestamp(), state='verified' WHERE id='{enr_dis}';")
        self.q(f"UPDATE account_platform.mfa_enrollments SET recovery_issued_at=clock_timestamp() WHERE id='{enr_dis}';")
        self.q(f"UPDATE account_platform.mfa_enrollments SET recovery_acknowledged_at=clock_timestamp(), enabled_at=clock_timestamp(), state='enabled' WHERE id='{enr_dis}';")
        ver_d = int(self.q(f"SELECT version FROM account_platform.mfa_enrollments WHERE id='{enr_dis}';"))
        tok_d1 = new_session(self.a)
        rd1 = hashlib.sha256(b'receipt-d-1').hexdigest()
        rd2 = hashlib.sha256(b'receipt-d-2').hexdigest()
        self.assertEqual(
            self.rt(f"SELECT app_internal.authorize_mfa_removal('{tok_d1}','{jwt_aal2}','{enr_dis}',{ver_d},'{rd1}');"),
            'disabling',
        )
        tok_d2 = new_session(self.a)
        ver_d2 = int(self.q(f"SELECT version FROM account_platform.mfa_enrollments WHERE id='{enr_dis}';"))
        self.assertEqual(
            self.rt(f"SELECT app_internal.authorize_mfa_removal('{tok_d2}','{jwt_aal2}','{enr_dis}',{ver_d2},'{rd2}');"),
            'disabling',
        )
        self.assertEqual(self.q(f"SELECT removal_receipt_hash FROM account_platform.mfa_enrollments WHERE id='{enr_dis}';"), rd2)
        self.assertEqual(
            int(self.q(f"SELECT count(*) FROM account_platform.security_events WHERE account_id='{self.a}' AND event_type='mfa_removal_started';")),
            4,
        )
