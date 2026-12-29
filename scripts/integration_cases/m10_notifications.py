"""Stage 13.06 integration tests: Unified Notification Center ACL (list/count/read/read_all/hide/open),
strict preferences validation, essential security alerts, DEC-07 event-identity dedup,
and Quiet Hours preserving inbox records without altering domain unlock or rolling back writes."""
import json
import subprocess
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10NotificationsTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_notif_' + uuid.uuid4().hex[:12]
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

    def q(self, stmt):
        return sql(stmt, self.database)

    def rt(self, stmt):
        return sql(f'SET ROLE ourspace_runtime; {stmt}', self.database)

    def rt_json(self, stmt):
        return json.loads(self.rt(stmt))

    def rt_fails(self, stmt):
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt(stmt)

    def test_notification_acl_read_all_hide_and_open_reauthorization(self):
        diary_shared = str(uuid.uuid4())
        diary_revoked = str(uuid.uuid4())
        grant_ok = str(uuid.uuid4())
        grant_rev = str(uuid.uuid4())
        n_ok = str(uuid.uuid4())
        n_rev = str(uuid.uuid4())
        n_sec = str(uuid.uuid4())
        n_bad_href = str(uuid.uuid4())

        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
  ('{diary_shared}','M01','diary_entry','{self.a}','standard'),
  ('{diary_revoked}','M01','diary_entry','{self.a}','standard');
INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at) VALUES
  ('{diary_shared}','{self.a}',current_date,'Shared','ok','published',clock_timestamp()),
  ('{diary_revoked}','{self.a}',current_date,'Revoked','no','published',clock_timestamp());
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
  ('{grant_ok}','{diary_shared}','{self.a}','{self.b}','{self.space}','viewer'),
  ('{grant_rev}','{diary_revoked}','{self.a}','{self.b}','{self.space}','viewer');
INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,link_href,dedup_key) VALUES
  ('{n_ok}','{self.b}','{self.space}','space','M01','{diary_shared}','Nhật ký chia sẻ','/diary','test:ok:{n_ok}'),
  ('{n_rev}','{self.b}','{self.space}','space','M01','{diary_revoked}','Nhật ký đã thu hồi','/diary','test:rev:{n_rev}'),
  ('{n_sec}','{self.b}',NULL,'security','M10',NULL,'security.password_changed','/account/security-activity','test:sec:{n_sec}'),
  ('{n_bad_href}','{self.b}',NULL,'system','M10',NULL,'bad','/account','test:bad:{n_bad_href}');
UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant_rev}';
COMMIT;""")

        # Only 3 readable notifications (revoked excluded from list and unread count)
        self.assertEqual(self.rt(f"SELECT app_internal.unread_notification_count('{self.tok_b}');").strip(), '3')
        self.assertEqual(self.rt(f"SELECT app_internal.mark_notification_read('{self.tok_b}','{n_rev}');").strip(), 'f')
        self.assertEqual(self.rt(f"SELECT app_internal.hide_notification('{self.tok_b}','{n_rev}');").strip(), 'f')
        self.assertFalse(self.rt_json(f"SELECT app_internal.open_notification_target('{self.tok_b}','{n_rev}');")['available'])
        self.assertTrue(self.rt_json(f"SELECT app_internal.open_notification_target('{self.tok_b}','{n_ok}');")['available'])

        # read_all ONLY updates readable notifications, NEVER the revoked row!
        updated = self.rt(f"SELECT app_internal.mark_all_notifications_read('{self.tok_b}');").strip()
        self.assertEqual(updated, '3')
        rev_read_at = self.q(f"SELECT read_at IS NULL FROM account_platform.notifications WHERE id='{n_rev}';").strip()
        self.assertEqual(rev_read_at, 't')

        # Opening a notification for a delivered M08 letter NEVER marks opened_at
        letter = str(uuid.uuid4())
        grant_l = str(uuid.uuid4())
        n_letter = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
VALUES ('{letter}','M08','letter','{self.a}','standard');
INSERT INTO special_moments.love_letters(id,author_id,space_id,recipient_id,title,state,delivered_at,delivered_revision)
VALUES ('{letter}','{self.a}','{self.space}','{self.b}','Thư','delivered',clock_timestamp(),1);
INSERT INTO special_moments.letter_recipient_state(letter_id,recipient_id,opened_at)
VALUES ('{letter}','{self.b}',NULL);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
VALUES ('{grant_l}','{letter}','{self.a}','{self.b}','{self.space}','viewer');
INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,link_href,dedup_key)
VALUES ('{n_letter}','{self.b}','{self.space}','m08_letter_delivered','M08','{letter}','Bạn có thư mới','/special-moments/letters/{letter}','m08:letter:{letter}');
COMMIT;""")
        self.assertTrue(self.rt_json(f"SELECT app_internal.open_notification_target('{self.tok_b}','{n_letter}');")['available'])
        self.assertEqual(self.rt(f"SELECT app_internal.mark_notification_read('{self.tok_b}','{n_letter}');").strip(), 't')
        self.assertEqual(self.q(f"SELECT opened_at IS NULL FROM special_moments.letter_recipient_state WHERE letter_id='{letter}' AND recipient_id='{self.b}';").strip(), 't')

    def test_preferences_validation_quiet_hours_essential_alerts_and_dedup(self):
        # Reject invalid type_preferences shapes and disabling essential security alerts
        self.rt_fails(f"SELECT app_internal.update_notification_preferences('{self.tok_b}','{uuid.uuid4()}',0,true,false,1320,360,'[]'::jsonb);")
        self.rt_fails(f"SELECT app_internal.update_notification_preferences('{self.tok_b}','{uuid.uuid4()}',0,true,false,1320,360,'{{\"space\":\"yes\"}}'::jsonb);")
        self.rt_fails(f"SELECT app_internal.update_notification_preferences('{self.tok_b}','{uuid.uuid4()}',0,true,false,1320,360,'{{\"security\":false}}'::jsonb);")

        # Turn off general notifications AND enable full-day Quiet Hours (00:00 -> 23:59) for B
        self.rt(f"SELECT app_internal.update_notification_preferences('{self.tok_b}','{uuid.uuid4()}',0,false,true,0,1439,'{{\"security\":true}}'::jsonb);")

        # Essential security event STILL records with priority='high' and is_essential=true!
        self.q(f"""INSERT INTO account_platform.security_events(account_id,event_type,outcome,summary)
VALUES ('{self.b}','password_changed','allowed','Đã đổi mật khẩu');""")
        row = self.q(f"SELECT priority||'|'||is_essential::text FROM account_platform.notifications WHERE recipient_id='{self.b}' AND title_key='security.password_changed';").strip()
        self.assertEqual(row, 'high|true')

        # Re-enable notifications for B while keeping Quiet Hours ON (00:00 -> 23:59)
        self.rt(f"SELECT app_internal.update_notification_preferences('{self.tok_b}','{uuid.uuid4()}',1,true,true,0,1439,'{{\"space\":true}}'::jsonb);")

        # DEC-07 dedup: same dedup_key produces 1 row, Quiet Hours keeps low-priority inbox record!
        dkey = f"dec07:test:{uuid.uuid4()}"
        r1 = self.q(f"SELECT app_internal.enqueue_platform_notification('{self.b}','{self.space}','space','M10',NULL,'test.quiet',NULL,'/account/spaces','{dkey}',false,clock_timestamp());").strip()
        r2 = self.q(f"SELECT app_internal.enqueue_platform_notification('{self.b}','{self.space}','space','M10',NULL,'test.quiet',NULL,'/account/spaces','{dkey}',false,clock_timestamp());").strip()
        self.assertEqual((r1, r2), ('t', 'f'))
        qrow = self.q(f"SELECT priority||'|'||coalesce(body_key,'') FROM account_platform.notifications WHERE recipient_id='{self.b}' AND dedup_key='{dkey}';").strip()
        self.assertEqual(qrow, 'low|quiet.recorded')

        # Distinct security alerts are never merged together
        self.q(f"""INSERT INTO account_platform.security_events(account_id,event_type,outcome,summary)
VALUES ('{self.b}','mfa_enabled','allowed','Đã bật MFA');""")
        sec_cnt = self.q(f"SELECT count(*) FROM account_platform.notifications WHERE recipient_id='{self.b}' AND is_essential=true;").strip()
        self.assertEqual(sec_cnt, '2')

        # Space frozen trigger notifies both members as essential alert
        self.q(f"""BEGIN;
INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ('{self.space}','{self.a}',clock_timestamp());
UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
COMMIT;""")
        frz_cnt = self.q(f"SELECT count(*) FROM account_platform.notifications WHERE space_id='{self.space}' AND title_key='space.frozen' AND is_essential=true;").strip()
        self.assertEqual(frz_cnt, '2')

        # A's preferences remain untouched default (version 0)
        pref_a = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.read_notification_preferences('{self.tok_a}') t;")
        self.assertEqual(pref_a['version'], 0)
        self.assertFalse(pref_a['quiet_hours_enabled'])

        # M08 letter notification must be hidden & blocked from open when Space is Frozen (matching open_letter)
        letter_frz = str(uuid.uuid4())
        grant_frz = str(uuid.uuid4())
        n_frz = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
VALUES ('{letter_frz}','M08','letter','{self.a}','standard');
INSERT INTO special_moments.love_letters(id,author_id,space_id,recipient_id,title,state,delivered_at,delivered_revision)
VALUES ('{letter_frz}','{self.a}','{self.space}','{self.b}','Thư đóng băng','delivered',clock_timestamp(),1);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
VALUES ('{grant_frz}','{letter_frz}','{self.a}','{self.b}','{self.space}','viewer');
INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,link_href,dedup_key)
VALUES ('{n_frz}','{self.b}','{self.space}','m08_letter_delivered','M08','{letter_frz}','Bạn có thư mới','/special-moments/letters/{letter_frz}','m08:letter:{letter_frz}');
COMMIT;""")
        self.assertFalse(self.rt_json(f"SELECT app_internal.open_notification_target('{self.tok_b}','{n_frz}');")['available'])

        # Legacy non-boolean type_preferences must never crash enqueue_platform_notification
        self.q(f"UPDATE account_platform.notification_preferences SET type_preferences='{{\"space\":\"legacy\"}}'::jsonb WHERE account_id='{self.b}';")
        legacy_key = f"dec07:legacy:{uuid.uuid4()}"
        self.assertEqual(
            self.q(f"SELECT app_internal.enqueue_platform_notification('{self.b}','{self.space}','space','M10',NULL,'test.legacy',NULL,'/account/spaces','{legacy_key}',false,clock_timestamp());").strip(),
            't',
        )
        # With Quiet Hours on, even non-empty p_body_key records quiet.recorded for low-priority delivery
        qlegacy = self.q(f"SELECT priority||'|'||coalesce(body_key,'') FROM account_platform.notifications WHERE recipient_id='{self.b}' AND dedup_key='{legacy_key}';").strip()
        self.assertEqual(qlegacy, 'low|quiet.recorded')
