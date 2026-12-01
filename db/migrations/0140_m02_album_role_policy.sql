-- M02 BRD section10.1: whole-album viewer/editor roles.
-- Media keeps its own ACL; neither role delegates sharing or owner deletion.
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M02','album','viewer'),('M02','album','editor');
