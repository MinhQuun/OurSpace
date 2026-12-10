-- PB-12: Photobooks support explicit, object-scoped collaboration roles.
-- Publish authority remains a separate owner-managed capability.
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES
  ('M01','photobook','viewer'),
  ('M01','photobook','commenter'),
  ('M01','photobook','editor')
ON CONFLICT DO NOTHING;
