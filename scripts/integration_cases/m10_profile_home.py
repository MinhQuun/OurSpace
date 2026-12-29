"""Stage 13.05 integration tests: Profile avatar M02 ACL, Couple Profile cover &
live M05 anniversary links, and per-account Home personalization with strict
ACL-before-count filtering across M01, M05, M06, M08, and M10."""
import json
import subprocess
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10ProfileHomeTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_home_' + uuid.uuid4().hex[:12]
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
UPDATE account_platform.profiles SET display_name='User A' WHERE user_id='{self.a}';
UPDATE account_platform.profiles SET display_name='User B' WHERE user_id='{self.b}';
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

    def test_profile_avatar_and_couple_profile_links_acl_and_live_projection(self):
        media_a = str(uuid.uuid4())
        media_b_priv = str(uuid.uuid4())
        media_secret = str(uuid.uuid4())
        anniv_a = str(uuid.uuid4())
        anniv_secret = str(uuid.uuid4())
        grant_anniv = str(uuid.uuid4())

        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
  ('{media_a}','M02','media','{self.a}','standard'),
  ('{media_b_priv}','M02','media','{self.b}','standard'),
  ('{media_secret}','M02','media','{self.a}','conditional'),
  ('{anniv_a}','M05','anniversary','{self.a}','standard'),
  ('{anniv_secret}','M05','anniversary','{self.a}','conditional');
INSERT INTO couple_calendar.anniversaries(id,owner_id,name,anniversary_type,original_date,reference_timezone,yearly,feb_29_policy,counter_mode)
VALUES ('{anniv_a}','{self.a}','Ngày đầu gặp','first_met',DATE '2024-02-29','Asia/Ho_Chi_Minh',true,'feb_28','elapsed'),
       ('{anniv_secret}','{self.a}','Secret anniv','custom',DATE '2024-03-01','UTC',true,'feb_28','elapsed');
COMMIT;""")

        # Avatar: rejects partner's private media and conditional media
        self.rt_fails(f"SELECT app_internal.update_my_profile_avatar('{self.tok_a}','{uuid.uuid4()}',1,'{media_b_priv}');")
        self.rt_fails(f"SELECT app_internal.update_my_profile_avatar('{self.tok_a}','{uuid.uuid4()}',1,'{media_secret}');")

        # Avatar: owner sets own M02 media, idempotent replay, conflict rejected
        v_av = int(self.q(f"SELECT version FROM account_platform.profiles WHERE user_id='{self.a}';").strip())
        cmd_av = str(uuid.uuid4())
        self.rt(f"SELECT app_internal.update_my_profile_avatar('{self.tok_a}','{cmd_av}',{v_av},'{media_a}');")
        self.rt(f"SELECT app_internal.update_my_profile_avatar('{self.tok_a}','{cmd_av}',{v_av},'{media_a}');")
        self.rt_fails(f"SELECT app_internal.update_my_profile_avatar('{self.tok_a}','{uuid.uuid4()}',{v_av},NULL);")
        st = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.read_my_avatar_status('{self.tok_a}') t;")
        self.assertEqual(st['avatar_ref'], media_a)
        self.assertTrue(st['avatar_accessible'])

        # Soft-deleting M02 hides avatar_ref safely
        self.q(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media_a}';")
        st_del = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.read_my_avatar_status('{self.tok_a}') t;")
        self.assertTrue(st_del['has_avatar_ref'])
        self.assertIsNone(st_del['avatar_ref'])
        self.assertFalse(st_del['avatar_accessible'])
        self.q(f"UPDATE account_platform.resources SET deleted_at=NULL WHERE id='{media_a}';")

        # Clearing avatar succeeds
        self.rt(f"SELECT app_internal.update_my_profile_avatar('{self.tok_a}','{uuid.uuid4()}',{v_av + 1},NULL);")
        st_clr = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.read_my_avatar_status('{self.tok_a}') t;")
        self.assertFalse(st_clr['has_avatar_ref'])

        # Couple profile links: reject private/conditional media and conditional anniversary
        self.rt_fails(f"SELECT app_internal.update_couple_profile_links('{self.tok_a}','{uuid.uuid4()}','{self.space}',0,'{media_b_priv}',NULL);")
        self.rt_fails(f"SELECT app_internal.update_couple_profile_links('{self.tok_a}','{uuid.uuid4()}','{self.space}',0,'{media_secret}',NULL);")
        self.rt_fails(f"SELECT app_internal.update_couple_profile_links('{self.tok_a}','{uuid.uuid4()}','{self.space}',0,NULL,'{anniv_secret}');")

        # Owner links cover media + Feb 29 anniversary
        cmd_link = str(uuid.uuid4())
        self.rt(f"SELECT app_internal.update_couple_profile_links('{self.tok_a}','{cmd_link}','{self.space}',0,'{media_a}','{anniv_a}');")
        self.rt(f"SELECT app_internal.update_couple_profile_links('{self.tok_a}','{cmd_link}','{self.space}',0,'{media_a}','{anniv_a}');")
        self.rt_fails(f"SELECT app_internal.update_couple_profile_links('{self.tok_b}','{uuid.uuid4()}','{self.space}',0,NULL,NULL);")

        # Owner A sees live anniversary & Feb 29 date preserved
        ext_a = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.read_couple_profile_extended('{self.tok_a}','{self.space}') t;")
        self.assertEqual(ext_a['cover_media_ref'], media_a)
        self.assertEqual(ext_a['anniversary_name'], 'Ngày đầu gặp')
        self.assertEqual(ext_a['anniversary_date'], '2024-02-29')
        self.assertEqual(ext_a['anniversary_timezone'], 'Asia/Ho_Chi_Minh')
        self.assertEqual(ext_a['anniversary_feb_29_policy'], 'feb_28')

        # Partner B WITHOUT grants must NOT see cover_media_ref or anniversary details
        ext_b = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.read_couple_profile_extended('{self.tok_b}','{self.space}') t;")
        self.assertTrue(ext_b['has_cover_media'])
        self.assertIsNone(ext_b['cover_media_ref'])
        self.assertFalse(ext_b['cover_media_accessible'])
        self.assertTrue(ext_b['has_anniversary_link'])
        self.assertIsNone(ext_b['anniversary_id'])
        self.assertIsNone(ext_b['anniversary_name'])
        self.assertIsNone(ext_b['anniversary_date'])
        self.assertFalse(ext_b['anniversary_accessible'])

        # Grant B viewer on anniversary + rename anniversary -> live projection updates immediately
        self.q(f"""BEGIN;
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
VALUES ('{grant_anniv}','{anniv_a}','{self.a}','{self.b}','{self.space}','viewer');
UPDATE couple_calendar.anniversaries SET name='Kỷ niệm mới' WHERE id='{anniv_a}';
COMMIT;""")
        ext_b2 = self.rt_json(f"SELECT row_to_json(t) FROM app_internal.read_couple_profile_extended('{self.tok_b}','{self.space}') t;")
        self.assertTrue(ext_b2['anniversary_accessible'])
        self.assertEqual(ext_b2['anniversary_name'], 'Kỷ niệm mới')
        self.assertEqual(ext_b2['anniversary_date'], '2024-02-29')

        # Revision history recorded the links
        rev = self.q(f"SELECT coalesce(cover_media_ref::text,'')||'|'||coalesce(anniversary_id::text,'') FROM account_platform.couple_profile_revisions WHERE space_id='{self.space}' ORDER BY version DESC LIMIT 1;")
        self.assertEqual(rev.strip(), f"{media_a}|{anniv_a}")

        # Freeze space -> link updates rejected
        self.q(f"""BEGIN;
INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
VALUES ('{self.space}','{self.a}',clock_timestamp());
UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
COMMIT;""")
        self.rt_fails(f"SELECT app_internal.update_couple_profile_links('{self.tok_a}','{uuid.uuid4()}','{self.space}',1,NULL,NULL);")

    def test_home_personalization_acl_filtering_and_isolation(self):
        ev_shared = str(uuid.uuid4())
        ev_private_a = str(uuid.uuid4())
        ev_secret_a = str(uuid.uuid4())
        ev_completed = str(uuid.uuid4())
        ev_multiday = str(uuid.uuid4())
        diary_shared = str(uuid.uuid4())
        diary_draft_shared = str(uuid.uuid4())
        diary_private_a = str(uuid.uuid4())
        pb_draft_shared = str(uuid.uuid4())
        pb_pub = str(uuid.uuid4())
        pb_pub_id = str(uuid.uuid4())
        moment_secret_a = str(uuid.uuid4())
        goal_shared = str(uuid.uuid4())
        goal_private_a = str(uuid.uuid4())
        goal_linked_missing = str(uuid.uuid4())
        missing_place = str(uuid.uuid4())
        grant_ev = str(uuid.uuid4())
        grant_ev_multi = str(uuid.uuid4())
        grant_diary = str(uuid.uuid4())
        grant_diary_draft = str(uuid.uuid4())
        grant_pb_draft = str(uuid.uuid4())
        grant_pb_pub = str(uuid.uuid4())
        grant_goal = str(uuid.uuid4())
        grant_goal_linked = str(uuid.uuid4())
        notif_a = str(uuid.uuid4())

        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
  ('{ev_shared}','M05','event','{self.a}','standard'),
  ('{ev_private_a}','M05','event','{self.a}','standard'),
  ('{ev_secret_a}','M05','event','{self.a}','conditional'),
  ('{ev_completed}','M05','event','{self.a}','standard'),
  ('{ev_multiday}','M05','event','{self.a}','standard'),
  ('{diary_shared}','M01','diary_entry','{self.a}','standard'),
  ('{diary_draft_shared}','M01','diary_entry','{self.a}','standard'),
  ('{diary_private_a}','M01','diary_entry','{self.a}','standard'),
  ('{pb_draft_shared}','M01','photobook','{self.a}','standard'),
  ('{pb_pub}','M01','photobook','{self.a}','standard'),
  ('{moment_secret_a}','M08','moment','{self.a}','conditional'),
  ('{goal_shared}','M06','goal','{self.a}','standard'),
  ('{goal_private_a}','M06','goal','{self.a}','standard'),
  ('{goal_linked_missing}','M06','goal','{self.a}','standard');
INSERT INTO couple_calendar.events(id,owner_id,title,category,status,is_all_day,start_date,end_date)
VALUES ('{ev_shared}','{self.a}','Hẹn hò chung','couple_date','confirmed',true,current_date + 2,NULL),
       ('{ev_private_a}','{self.a}','Lịch riêng A','personal','confirmed',true,current_date + 1,NULL),
       ('{ev_secret_a}','{self.a}','Bí mật A','custom','confirmed',true,current_date + 1,NULL),
       ('{ev_completed}','{self.a}','Sự kiện đã xong','couple_date','completed',true,current_date,NULL),
       ('{ev_multiday}','{self.a}','Chuyến đi nhiều ngày','trip','confirmed',true,current_date - 3,current_date + 2);
INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at)
VALUES ('{diary_shared}','{self.a}',current_date,'Nhật ký chung','ok','published',clock_timestamp()),
       ('{diary_draft_shared}','{self.a}',current_date,'Bản nháp nhật ký A','draft','draft',NULL),
       ('{diary_private_a}','{self.a}',current_date,'Nhật ký riêng A','secret','published',clock_timestamp());
INSERT INTO photobooks.photobooks(id,owner_id,title,orientation,status)
VALUES ('{pb_draft_shared}','{self.a}','Sách nháp A','portrait','draft'),
       ('{pb_pub}','{self.a}','Tiêu đề working copy chưa publish','portrait','published');
INSERT INTO photobooks.photobook_publications(id,book_id,published_by,publication_version,title,description,orientation,pages)
VALUES ('{pb_pub_id}','{pb_pub}','{self.a}',1,'Tiêu đề đã xuất bản',NULL,'portrait','[]'::jsonb);
UPDATE photobooks.photobooks SET published_publication_id='{pb_pub_id}' WHERE id='{pb_pub}';
INSERT INTO special_moments.moments(id,owner_id,space_id,title,body,occurred_on,state)
VALUES ('{moment_secret_a}','{self.a}','{self.space}','Khoảnh khắc bí mật','x',current_date,'published');
INSERT INTO bucket_list.items(id,title,description,status,fulfilled_date)
VALUES ('{goal_shared}','Mục tiêu chung','','planned',NULL),
       ('{goal_private_a}','Mục tiêu riêng A','','planned',NULL),
       ('{goal_linked_missing}','Mục tiêu quán đã mất quyền','','planned',NULL);
INSERT INTO bucket_list.goals(id,state,method,target,current_value,unit,metric,participant)
VALUES ('{goal_shared}','active','numeric',10,3,'lần',NULL,'visible'),
       ('{goal_private_a}','active','numeric',5,1,'lần',NULL,'visible'),
       ('{goal_linked_missing}','active','linked',3,NULL,'lần','visits','visible');
INSERT INTO bucket_list.goal_sources(goal_id,source_id) VALUES ('{goal_linked_missing}','{missing_place}');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
VALUES ('{grant_ev}','{ev_shared}','{self.a}','{self.b}','{self.space}','viewer'),
       ('{grant_ev_multi}','{ev_multiday}','{self.a}','{self.b}','{self.space}','viewer'),
       ('{grant_diary}','{diary_shared}','{self.a}','{self.b}','{self.space}','viewer'),
       ('{grant_diary_draft}','{diary_draft_shared}','{self.a}','{self.b}','{self.space}','viewer'),
       ('{grant_pb_draft}','{pb_draft_shared}','{self.a}','{self.b}','{self.space}','viewer'),
       ('{grant_pb_pub}','{pb_pub}','{self.a}','{self.b}','{self.space}','viewer'),
       ('{grant_goal}','{goal_shared}','{self.a}','{self.b}','{self.space}','viewer'),
       ('{grant_goal_linked}','{goal_linked_missing}','{self.a}','{self.b}','{self.space}','viewer');
INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,link_href)
VALUES ('{notif_a}','{self.a}','{self.space}','diary_shared','M01','{diary_shared}','Nhật ký mới','/diary');
COMMIT;""")

        # B sees ONLY shared standard items & published snapshots; NO draft diary/photobook/working-copy edits/completed events!
        dash_b = self.rt_json(f"SELECT app_internal.read_home_dashboard('{self.tok_b}');")
        self.assertEqual(dash_b['upcomingEvents']['totalCount'], 2)
        self.assertEqual([i['title'] for i in dash_b['upcomingEvents']['items']], ['Chuyến đi nhiều ngày', 'Hẹn hò chung'])
        self.assertEqual(dash_b['recentMemories']['totalCount'], 2)
        mem_titles_b = [i['title'] for i in dash_b['recentMemories']['items']]
        self.assertIn('Nhật ký chung', mem_titles_b)
        self.assertIn('Tiêu đề đã xuất bản', mem_titles_b)
        self.assertNotIn('Bản nháp nhật ký A', mem_titles_b)
        self.assertNotIn('Sách nháp A', mem_titles_b)
        self.assertNotIn('Tiêu đề working copy chưa publish', mem_titles_b)
        self.assertEqual(dash_b['goalsProgress']['activeCount'], 2)
        linked_item = next(i for i in dash_b['goalsProgress']['items'] if i['id'] == goal_linked_missing)
        self.assertTrue(linked_item['unavailable'])
        self.assertEqual(dash_b['unreadNotifications']['unreadCount'], 0)

        # Even Owner A does NOT see conditional/Secret items or completed events inside Home dashboard widgets
        dash_a = self.rt_json(f"SELECT app_internal.read_home_dashboard('{self.tok_a}');")
        self.assertEqual(dash_a['upcomingEvents']['totalCount'], 3)
        self.assertNotIn('Sự kiện đã xong', [i['title'] for i in dash_a['upcomingEvents']['items']])
        self.assertNotIn('Bí mật A', [i['title'] for i in dash_a['upcomingEvents']['items']])
        self.assertNotIn('Khoảnh khắc bí mật', [i['title'] for i in dash_a['recentMemories']['items']])
        self.assertIn('Tiêu đề working copy chưa publish', [i['title'] for i in dash_a['recentMemories']['items']])
        self.assertEqual(dash_a['unreadNotifications']['unreadCount'], 1)

        # Revoke B's diary grant -> immediately removed from items AND totalCount (published photobook remains)
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{grant_diary}';")
        dash_b2 = self.rt_json(f"SELECT app_internal.read_home_dashboard('{self.tok_b}');")
        self.assertEqual(dash_b2['recentMemories']['totalCount'], 1)
        self.assertEqual([i['title'] for i in dash_b2['recentMemories']['items']], ['Tiêu đề đã xuất bản'])

        # Validation rejects invalid widget payloads
        self.rt_fails(f"SELECT app_internal.update_home_widgets('{self.tok_a}','{uuid.uuid4()}',0,'[]'::jsonb);")
        self.rt_fails(f"SELECT app_internal.update_home_widgets('{self.tok_a}','{uuid.uuid4()}',0,'[{{\"id\":\"bad\",\"enabled\":true}}]'::jsonb);")

        # Update A's preferences: reorder & disable recent_memories + goals_progress
        custom = [
            {"id": "unread_notifications", "enabled": True},
            {"id": "upcoming_events", "enabled": True},
            {"id": "couple_summary", "enabled": True},
            {"id": "recent_memories", "enabled": False},
            {"id": "goals_progress", "enabled": False},
        ]
        cmd_w = str(uuid.uuid4())
        payload = json.dumps(custom).replace("'", "''")
        v1 = self.rt(f"SELECT app_internal.update_home_widgets('{self.tok_a}','{cmd_w}',0,'{payload}'::jsonb);").strip()
        self.assertEqual(v1, '1')
        # Idempotent replay
        self.assertEqual(
            self.rt(f"SELECT app_internal.update_home_widgets('{self.tok_a}','{cmd_w}',0,'{payload}'::jsonb);").strip(),
            '1',
        )
        # Stale version conflict
        self.rt_fails(f"SELECT app_internal.update_home_widgets('{self.tok_a}','{uuid.uuid4()}',0,'{payload}'::jsonb);")

        dash_a2 = self.rt_json(f"SELECT app_internal.read_home_dashboard('{self.tok_a}');")
        self.assertEqual(dash_a2['preferences']['version'], 1)
        self.assertEqual(dash_a2['preferences']['widgets'][0]['id'], 'unread_notifications')
        self.assertIsNone(dash_a2['recentMemories'])
        self.assertIsNone(dash_a2['goalsProgress'])

        # B's layout remains untouched default (version 0, all enabled)
        dash_b3 = self.rt_json(f"SELECT app_internal.read_home_dashboard('{self.tok_b}');")
        self.assertEqual(dash_b3['preferences']['version'], 0)
        self.assertEqual(dash_b3['preferences']['widgets'][0]['id'], 'couple_summary')
        self.assertIsNotNone(dash_b3['recentMemories'])
