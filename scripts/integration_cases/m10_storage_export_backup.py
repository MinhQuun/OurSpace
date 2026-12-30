"""Stage 13.07 integration tests: Cross-module Storage Overview (ST-18), My/Shared Export
with live download ACL recheck (ST-19), and Automated Backup & Controlled Restore with
D31 dual-control approval & manifest integrity verification (ST-20)."""
import json
import subprocess
import unittest
import uuid

from local_db import compose, sql
from migrate_db import migrate
from provision_runtime import provision
from seed_local import seed


class M10StorageExportBackupTests(unittest.TestCase):
    def setUp(self):
        self.database = 'ourspace_m10_bak_' + uuid.uuid4().hex[:12]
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
        self.inv = str(uuid.uuid4())
        self.space = str(uuid.uuid4())
        sql(f"""BEGIN;
INSERT INTO account_platform.accounts(id,state) VALUES ('{self.c}','active');
UPDATE account_platform.accounts SET state='active';
INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
  VALUES ('{uuid.uuid4()}','{self.a}','{self.tok_a}',clock_timestamp()+interval '2 hours'),
         ('{uuid.uuid4()}','{self.b}','{self.tok_b}',clock_timestamp()+interval '2 hours'),
         ('{uuid.uuid4()}','{self.c}','{self.tok_c}',clock_timestamp()+interval '2 hours');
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

    def test_storage_overview_export_revoke_recheck_and_backup_dual_control(self):
        media_b_priv = str(uuid.uuid4())
        diary_priv_a = str(uuid.uuid4())
        diary_shared = str(uuid.uuid4())
        diary_grant = str(uuid.uuid4())
        capsule_secret = str(uuid.uuid4())
        expense_a = str(uuid.uuid4())
        exp_grant = str(uuid.uuid4())

        self.q(f"""BEGIN;
INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
  ('{media_b_priv}','M02','media','{self.b}','standard'),
  ('{diary_priv_a}','M01','diary_entry','{self.a}','standard'),
  ('{diary_shared}','M01','diary_entry','{self.a}','standard'),
  ('{capsule_secret}','M08','capsule','{self.a}','conditional'),
  ('{expense_a}','M07','expense','{self.a}','standard');
INSERT INTO media_library.media(id,uploaded_by,title,mime_type)
VALUES ('{media_b_priv}','{self.b}','Private B Photo','image/png');
INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at) VALUES
  ('{diary_priv_a}','{self.a}',current_date,'Private A Diary','hidden','published',clock_timestamp()),
  ('{diary_shared}','{self.a}',current_date,'Shared Diary','visible','published',clock_timestamp());
INSERT INTO special_moments.time_capsules(id,owner_id,recipient_id,space_id,title,content,unlock_at,timezone,sealed_at,state,reveal_mode)
VALUES ('{capsule_secret}','{self.a}','{self.b}','{self.space}','Secret Cap','top-secret',clock_timestamp()+interval '10 days','UTC',clock_timestamp(),'sealed','secret');
INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status)
VALUES ('{expense_a}','Shared Meal',120000,'VND',current_date,'{self.a}','confirmed');
INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES
  ('{diary_grant}','{diary_shared}','{self.a}','{self.b}','{self.space}','viewer'),
  ('{exp_grant}','{expense_a}','{self.a}','{self.b}','{self.space}','viewer');
COMMIT;""")

        # QA-25: A never sees B's Private media count/bytes; Secret capsule never counted
        st_a = self.rt_json(f"SELECT app_internal.read_storage_overview('{self.tok_a}');")
        self.assertEqual(st_a['media']['photoCount'], 0)
        self.assertEqual(st_a['moduleCounts']['M02'], 0)
        self.assertEqual(st_a['moduleCounts']['M08'], 0)
        self.assertEqual(st_a['moduleCounts']['M01'], 2)

        st_b = self.rt_json(f"SELECT app_internal.read_storage_overview('{self.tok_b}');")
        self.assertEqual(st_b['media']['photoCount'], 1)
        self.assertEqual(st_b['moduleCounts']['M01'], 1)
        self.assertEqual(st_b['moduleCounts']['M08'], 0)

        # QA-21: Shared export for B created while diary_grant is active
        exp_job = self.rt(f"SELECT app_internal.create_export_job('{self.tok_b}','{uuid.uuid4()}','shared');").strip()
        bundle_before = self.rt_json(f"SELECT app_internal.download_export_job('{self.tok_b}','{exp_job}');")
        self.assertEqual(bundle_before['manifest']['includedCounts']['diaryEntries'], 1)
        self.assertEqual(bundle_before['manifest']['includedCounts']['expenses'], 1)
        self.assertEqual(bundle_before['manifest']['revokedExcludedCount'], 0)
        raw_b = json.dumps(bundle_before)
        self.assertNotIn('Private A Diary', raw_b)
        self.assertNotIn('top-secret', raw_b)
        self.assertNotIn('Secret Cap', raw_b)

        # Revoke diary_grant BETWEEN creation and download -> live recheck excludes it silently!
        self.q(f"UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id='{diary_grant}';")
        bundle_after = self.rt_json(f"SELECT app_internal.download_export_job('{self.tok_b}','{exp_job}');")
        self.assertEqual(bundle_after['manifest']['includedCounts']['diaryEntries'], 0)
        self.assertEqual(bundle_after['manifest']['revokedExcludedCount'], 1)
        self.assertNotIn('Shared Diary', json.dumps(bundle_after))

        # A cannot download B's export job
        self.assertEqual(self.rt(f"SELECT app_internal.download_export_job('{self.tok_a}','{exp_job}') IS NULL;").strip(), 't')

        # ST-20 Backup & D31 dual-control Restore
        bak_personal = self.rt(f"SELECT app_internal.create_backup_job('{self.tok_a}','{uuid.uuid4()}','personal');").strip()
        # Partner B MUST NOT restore A's personal backup; scope mismatch MUST fail
        self.rt_fails(f"SELECT app_internal.create_restore_job('{self.tok_b}','{uuid.uuid4()}','personal','{bak_personal}');")
        self.rt_fails(f"SELECT app_internal.create_restore_job('{self.tok_a}','{uuid.uuid4()}','shared','{bak_personal}');")
        command = uuid.uuid4()
        request = f"SELECT app_internal.create_restore_job('{self.tok_a}','{command}','personal','{bak_personal}');"
        res_personal = self.rt(request).strip()
        self.assertEqual(self.rt(request).strip(), res_personal)
        self.assertEqual(
            self.q(f"""SELECT status, integrity_verified, completed_at IS NULL
                FROM account_platform.restore_jobs WHERE id='{res_personal}';""").strip(),
            'pending|t|t',
        )
        self.rt_fails(f"SELECT app_internal.approve_restore_job('{self.tok_b}','{uuid.uuid4()}','{res_personal}');")

        # Shared/full_system backup manifest contains NO sealed plaintext
        bak_shared = self.rt(f"SELECT app_internal.create_backup_job('{self.tok_a}','{uuid.uuid4()}','full_system');").strip()
        manifest_text = self.q(f"SELECT manifest::text FROM account_platform.backup_manifests WHERE job_id='{bak_shared}';")
        self.assertNotIn('top-secret', manifest_text)
        self.assertNotIn('Secret Cap', manifest_text)

        # Scope downgrade full_system -> personal MUST be rejected (cannot bypass dual-control)
        self.rt_fails(f"SELECT app_internal.create_restore_job('{self.tok_a}','{uuid.uuid4()}','personal','{bak_shared}');")

        # Shared/full_system restore enters pending_approval; A & outsider C CANNOT approve!
        res_shared = self.rt(f"SELECT app_internal.create_restore_job('{self.tok_a}','{uuid.uuid4()}','full_system','{bak_shared}');").strip()
        self.assertEqual(self.q(f"SELECT status FROM account_platform.restore_jobs WHERE id='{res_shared}';").strip(), 'pending_approval')
        self.rt_fails(f"SELECT app_internal.approve_restore_job('{self.tok_a}','{uuid.uuid4()}','{res_shared}');")
        self.rt_fails(f"SELECT app_internal.approve_restore_job('{self.tok_c}','{uuid.uuid4()}','{res_shared}');")

        # Partner B sees pending approval and approves -> transitions to 'approved'
        b_list = self.rt_json(f"SELECT json_agg(row_to_json(t)) FROM app_internal.list_restore_jobs_detailed('{self.tok_b}') t;")
        target = next(r for r in b_list if r['id'] == res_shared)
        self.assertTrue(target['can_approve'])
        self.rt(f"SELECT app_internal.approve_restore_job('{self.tok_b}','{uuid.uuid4()}','{res_shared}');")
        self.assertEqual(self.q(f"SELECT status FROM account_platform.restore_jobs WHERE id='{res_shared}';").strip(), 'approved')

        # Corrupted manifest MUST be rejected on both create and approve
        self.q(f"UPDATE account_platform.backup_manifests SET manifest=jsonb_set(manifest,'{{tampered}}','true'::jsonb) WHERE job_id='{bak_shared}';")
        self.rt_fails(f"SELECT app_internal.create_restore_job('{self.tok_a}','{uuid.uuid4()}','full_system','{bak_shared}');")
        # Tamper after a valid pending_approval job exists -> approve MUST reject
        bak_shared2 = self.rt(f"SELECT app_internal.create_backup_job('{self.tok_a}','{uuid.uuid4()}','shared');").strip()
        res_shared2 = self.rt(f"SELECT app_internal.create_restore_job('{self.tok_a}','{uuid.uuid4()}','shared','{bak_shared2}');").strip()
        self.q(f"UPDATE account_platform.backup_manifests SET manifest=jsonb_set(manifest,'{{tampered}}','true'::jsonb) WHERE job_id='{bak_shared2}';")
        self.rt_fails(f"SELECT app_internal.approve_restore_job('{self.tok_b}','{uuid.uuid4()}','{res_shared2}');")
