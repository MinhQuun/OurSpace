-- A historical grant from a closed Space must not be chosen as the current
-- write context. Frozen/disconnecting Spaces still enforce their write fence.
CREATE VIEW app_internal.media_open_space_grants AS
 SELECT g.resource_id,g.space_id,g.grantee_id,g.role,g.revoked_at,g.id,g.granted_by,g.can_download
 FROM account_platform.resource_grants g
 JOIN account_platform.couple_spaces s ON s.id=g.space_id
 WHERE s.state<>'closed';
REVOKE ALL ON app_internal.media_open_space_grants FROM PUBLIC;

-- Retain the command implementations and signatures, including their locks,
-- receipts, ACL rechecks and version fences. Only substitute read-side sources.
DO $scope$
DECLARE
 target text;
 definition text;
 revised text;
BEGIN
 FOREACH target IN ARRAY ARRAY[
   'list_album_library','list_editable_album_choices','read_album_detail','album_gallery_page',
   'trash_album','trash_media','add_media_to_album_decision','lock_album_edit','lock_media_edit',
   'media_metadata_edit_context','update_media_metadata','update_media_memory_date','update_media_tags'
 ] LOOP
   SELECT pg_catalog.pg_get_functiondef(p.oid) INTO STRICT definition
   FROM pg_catalog.pg_proc p WHERE p.pronamespace='app_internal'::regnamespace
     AND p.proname=target AND p.prosecdef AND p.prosrc LIKE '%account_platform.resource_grants%';
   revised := replace(replace(definition,
     'FROM account_platform.resource_grants','FROM app_internal.media_open_space_grants'),
     'JOIN account_platform.resource_grants','JOIN app_internal.media_open_space_grants');
   IF revised=definition OR strpos(revised,'account_platform.resource_grants')>0 THEN
     RAISE EXCEPTION 'Unexpected grant lookup in %',target;
   END IF;
   EXECUTE revised;
 END LOOP;
END;
$scope$;
