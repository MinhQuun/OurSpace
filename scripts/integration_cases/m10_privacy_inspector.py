"""Stage 13.04 integration tests: Privacy Center (ST-11) and Effective Permission
Inspector (ST-12) covering QA-10..14, AC-M10-28..43, D13-18, D38."""
import json
import subprocess
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10PrivacyInspectorTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_priv_' + uuid.uuid4().hex[:12]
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
UPDATE account_platform.profiles SET display_name='Owner A' WHERE user_id='{self.a}';
UPDATE account_platform.profiles SET display_name='Partner B' WHERE user_id='{self.b}';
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

    def inspect_eff(self, token, res_id):
        rows = self.rt_json(
            f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.inspect_effective_resource_access('{token}','{res_id}') t;"
        )
        return rows[0] if rows else None

    def test_effective_inspector_capabilities_linked_isolation_and_secret(self):
        diary = str(uuid.uuid4())
        priv_media = str(uuid.uuid4())
        expense = str(uuid.uuid4())
        capsule = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,owner_id,module,kind,access_mode) VALUES
  ('{diary}','{self.a}','M01','diary','standard'),
  ('{priv_media}','{self.a}','M02','media','standard'),
  ('{expense}','{self.a}','M07','expense','standard'),
  ('{capsule}','{self.a}','M08','time_capsule','conditional');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
  ('{uuid.uuid4()}','{diary}','{self.a}','{self.b}','{self.space}','commenter'),
  ('{uuid.uuid4()}','{expense}','{self.a}','{self.b}','{self.space}','editor');
COMMIT;""")

        # QA-10: Shared diary grants B commenter, does NOT grant B access to A's Private media.
        b_diary = self.inspect_eff(self.tok_b, diary)
        self.assertIsNotNone(b_diary)
        self.assertEqual(b_diary['role'], 'commenter')
        self.assertTrue(b_diary['can_view'])
        self.assertFalse(b_diary['can_edit'])
        self.assertTrue(b_diary['can_comment'])
        self.assertTrue(b_diary['can_react'])
        self.assertFalse(b_diary['can_download'])
        self.assertFalse(b_diary['can_share'])
        self.assertTrue(b_diary['linked_resources_independent'])
        self.assertIsNone(self.inspect_eff(self.tok_b, priv_media))

        # QA-12: M07 shared expense sets requires_domain_policy=true (never infer Approval/Export from Editor).
        b_exp = self.inspect_eff(self.tok_b, expense)
        self.assertTrue(b_exp['requires_domain_policy'])
        self.assertTrue(b_exp['can_edit'])
        self.assertFalse(b_exp['can_download'])
        self.assertFalse(b_exp['can_export'])

        # QA-13: M08 conditional Sealed capsule yields 0 rows for B (zero leak), and can_view/can_share/can_export=false at base ACL for A.
        self.assertIsNone(self.inspect_eff(self.tok_b, capsule))
        a_cap = self.inspect_eff(self.tok_a, capsule)
        self.assertIsNotNone(a_cap)
        self.assertEqual(a_cap['read_reason'], 'domain_conditions_required')
        self.assertFalse(a_cap['can_view'])
        self.assertFalse(a_cap['can_share'])
        self.assertFalse(a_cap['can_export'])
        self.assertTrue(a_cap['requires_domain_policy'])

        # Invalid session token returns 0 rows.
        self.assertIsNone(self.inspect_eff('z' * 64, diary))

        # Deleted resource: owner sees source_deleted + can_restore=true, grantee sees 0 rows, excluded from privacy overview.
        deleted_res = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,owner_id,module,kind,access_mode,deleted_at)
  VALUES ('{deleted_res}','{self.a}','M01','diary','standard',clock_timestamp());
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
  VALUES ('{uuid.uuid4()}','{deleted_res}','{self.a}','{self.b}','{self.space}','viewer');
COMMIT;""")
        a_del = self.inspect_eff(self.tok_a, deleted_res)
        self.assertEqual(a_del['read_reason'], 'source_deleted')
        self.assertTrue(a_del['can_restore'])
        self.assertFalse(a_del['can_view'])
        self.assertIsNone(self.inspect_eff(self.tok_b, deleted_res))

        # Grants detailed returns both grantee_id/recipient_id and recipient_name.
        grants_a = self.rt_json(
            f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_owned_resource_grants_detailed('{self.tok_a}','{diary}') t;"
        )
        self.assertEqual(len(grants_a), 1)
        self.assertEqual(grants_a[0]['grantee_id'], self.b)
        self.assertEqual(grants_a[0]['recipient_id'], self.b)
        self.assertEqual(grants_a[0]['recipient_name'], 'Partner B')
        self.assertEqual(grants_a[0]['space_state'], 'active')

        # B cannot list A's owned grants.
        self.assertEqual(
            self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_owned_resource_grants_detailed('{self.tok_b}','{diary}') t;"),
            [],
        )

        # ST-11 Privacy Center: A sees ONLY A's 2 live shared items (never private media or deleted), B sees 0 items.
        ov_a = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_my_privacy_overview('{self.tok_a}') t;")
        self.assertEqual({x['resource_id'] for x in ov_a}, {diary, expense})
        self.assertFalse(ov_a[0]['has_more'])
        ov_b = self.rt_json(f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_my_privacy_overview('{self.tok_b}') t;")
        self.assertEqual(ov_b, [])

        # Freeze Space 1 -> can_edit/can_comment/can_react/can_share drop to false immediately!
        # Then Reconnect into Active Space 2 with viewer grant on SAME expense -> winning grant MUST be Space 2 viewer (NOT Space 1 editor!).
        self.q(f"""BEGIN;
INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at)
  VALUES ('{self.space}','{self.a}',clock_timestamp());
UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
COMMIT;""")
        b_diary_frozen = self.inspect_eff(self.tok_b, diary)
        self.assertTrue(b_diary_frozen['is_frozen'])
        self.assertFalse(b_diary_frozen['can_comment'])
        self.assertFalse(b_diary_frozen['can_react'])
        a_diary_frozen = self.inspect_eff(self.tok_a, diary)
        self.assertTrue(a_diary_frozen['is_frozen'])
        self.assertFalse(a_diary_frozen['can_edit'])
        self.assertFalse(a_diary_frozen['can_share'])

        two_space_doc = str(uuid.uuid4())
        inv2 = str(uuid.uuid4())
        space2 = str(uuid.uuid4())
        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,owner_id,module,kind,access_mode)
  VALUES ('{two_space_doc}','{self.a}','M01','diary','standard');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
  VALUES ('{uuid.uuid4()}','{two_space_doc}','{self.a}','{self.b}','{self.space}','editor');
INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
  VALUES ('{inv2}','{self.a}',repeat('2',64));
UPDATE account_platform.pairing_invitations
  SET state='awaiting_confirmation',accepted_by='{self.b}',accepted_at=clock_timestamp() WHERE id='{inv2}';
UPDATE account_platform.pairing_invitations
  SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='{inv2}';
INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('{space2}','{inv2}');
INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
  VALUES ('{space2}','{self.a}',1),('{space2}','{self.b}',2);
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
  VALUES ('{uuid.uuid4()}','{two_space_doc}','{self.a}','{self.b}','{space2}','viewer');
COMMIT;""")
        b_doc_two_spaces = self.inspect_eff(self.tok_b, two_space_doc)
        self.assertEqual(b_doc_two_spaces['space_state'], 'active')
        self.assertFalse(b_doc_two_spaces['is_frozen'])
        self.assertEqual(b_doc_two_spaces['role'], 'viewer')
        self.assertFalse(b_doc_two_spaces['can_edit'])

        # Inactive partner account masks recipient_name in grants_detailed & privacy overview.
        self.q(f"UPDATE account_platform.accounts SET state='deactivated' WHERE id='{self.b}';")
        grants_masked = self.rt_json(
            f"SELECT coalesce(json_agg(row_to_json(t)),'[]'::json) FROM app_internal.list_owned_resource_grants_detailed('{self.tok_a}','{diary}') t;"
        )
        self.assertIsNone(grants_masked[0]['recipient_name'])
        self.q(f"UPDATE account_platform.accounts SET state='active' WHERE id='{self.b}';")

        # Revoke grant -> B immediately receives 0 rows (no stale inspection).
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id='{diary}';")
        self.assertIsNone(self.inspect_eff(self.tok_b, diary))

        # Direct table access remains denied for ourspace_runtime.
        with self.assertRaises(subprocess.CalledProcessError):
            self.rt("SELECT * FROM account_platform.resource_grants;")
