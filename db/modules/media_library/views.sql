-- Media Library / Views

CREATE VIEW app_internal.media_open_space_grants AS
    SELECT g.resource_id,
    g.space_id,
    g.grantee_id,
    g.role,
    g.revoked_at,
    g.id,
    g.granted_by,
    g.can_download,
    (s.state = 'active'::TEXT) AS is_active_space
    FROM (account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON ((s.id = g.space_id)))
    WHERE (s.state <> ALL (ARRAY['closed'::TEXT, 'archived'::TEXT]));
