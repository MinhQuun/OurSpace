-- Persist a stable, owner-controlled order for media within each album.
ALTER TABLE m02.media_album ADD COLUMN position integer;

WITH ranked AS (
  SELECT media_id,album_id,row_number() OVER (
    PARTITION BY album_id ORDER BY added_at,media_id
  )::integer AS position
  FROM m02.media_album
)
UPDATE m02.media_album ma
SET position=ranked.position
FROM ranked
WHERE ma.album_id=ranked.album_id AND ma.media_id=ranked.media_id;

ALTER TABLE m02.media_album ALTER COLUMN position SET NOT NULL;
ALTER TABLE m02.media_album ADD CONSTRAINT media_album_position_positive CHECK(position>0);
ALTER TABLE m02.media_album ADD CONSTRAINT media_album_position_key
  UNIQUE(album_id,position) DEFERRABLE INITIALLY IMMEDIATE;

CREATE TABLE m02.album_media_order_sequences (
  album_id uuid PRIMARY KEY REFERENCES m02.album(id) ON DELETE CASCADE,
  next_position integer NOT NULL CHECK(next_position>0)
);
INSERT INTO m02.album_media_order_sequences(album_id,next_position)
SELECT album_id,max(position) FROM m02.media_album GROUP BY album_id;
REVOKE ALL ON m02.album_media_order_sequences FROM PUBLIC;

CREATE OR REPLACE FUNCTION m02.assign_album_media_position()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  -- The UPSERT row lock serializes appends even when concurrent INSERTs share a snapshot.
  INSERT INTO m02.album_media_order_sequences(album_id,next_position)
  VALUES(NEW.album_id,1)
  ON CONFLICT(album_id) DO UPDATE
    SET next_position=m02.album_media_order_sequences.next_position+1
  RETURNING next_position INTO NEW.position;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER media_album_position_before_insert
BEFORE INSERT ON m02.media_album
FOR EACH ROW EXECUTE FUNCTION m02.assign_album_media_position();
REVOKE ALL ON FUNCTION m02.assign_album_media_position() FROM PUBLIC;

CREATE INDEX m02_media_album_order ON m02.media_album(album_id,position,media_id);

CREATE OR REPLACE FUNCTION app_internal.search_media_album_page(p_session_hash text,p_query text,p_tag text,p_favorites boolean,p_type text,p_uploader uuid,p_memory_from date,p_memory_to date,p_uploaded_from date,p_uploaded_to date,p_timezone text,p_album uuid,
 p_before_time timestamptz DEFAULT NULL,p_before_id uuid DEFAULT NULL)
RETURNS TABLE(id uuid,title text,mime_type text,created_at text,byte_size bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT m.id,m.title,m.mime_type,m.created_at::text,b.byte_size
 FROM m02.media m CROSS JOIN (SELECT name FROM pg_catalog.pg_timezone_names WHERE name=coalesce(p_timezone,'UTC')) z
 LEFT JOIN m02.media_copy_sources s ON s.copy_id=m.id
 JOIN app_internal.binary_objects b ON b.id=s.binary_id
   OR (s.copy_id IS NULL AND b.resource_id=m.id AND b.purpose='original')
 LEFT JOIN m02.media_album album_member ON p_album IS NOT NULL
   AND album_member.album_id=p_album AND album_member.media_id=m.id
 WHERE app_internal.can_read_resource(p_session_hash,m.id)
 AND (p_album IS NULL OR (app_internal.can_read_resource(p_session_hash,p_album) AND album_member.media_id IS NOT NULL))
 AND (p_uploaded_from IS NULL OR (p_uploaded_from BETWEEN DATE '0001-01-01' AND DATE '9999-12-31' AND (m.created_at AT TIME ZONE z.name)::date>=p_uploaded_from))
 AND (p_uploaded_to IS NULL OR (p_uploaded_to BETWEEN DATE '0001-01-01' AND DATE '9999-12-31' AND (m.created_at AT TIME ZONE z.name)::date<=p_uploaded_to))
 AND (p_uploaded_from IS NULL OR p_uploaded_to IS NULL OR p_uploaded_from<=p_uploaded_to)
 AND (p_memory_from IS NULL OR (p_memory_from BETWEEN DATE '0001-01-01' AND DATE '9999-12-31' AND m.memory_date>=p_memory_from))
 AND (p_memory_to IS NULL OR (p_memory_to BETWEEN DATE '0001-01-01' AND DATE '9999-12-31' AND m.memory_date<=p_memory_to))
 AND (p_memory_from IS NULL OR p_memory_to IS NULL OR p_memory_from<=p_memory_to)
 AND (p_uploader IS NULL OR m.uploaded_by=p_uploader)
 AND (p_type IS NULL OR (p_type='photo' AND m.mime_type LIKE 'image/%') OR (p_type='video' AND m.mime_type LIKE 'video/%'))
 AND (coalesce(p_query,'')='' OR strpos(lower(m.title),lower(p_query))>0
   OR strpos(lower(coalesce(m.description,'')),lower(p_query))>0
   OR EXISTS(SELECT 1 FROM m02.media_tags mt JOIN m02.tags t ON t.id=mt.tag_id
      WHERE mt.media_id=m.id AND strpos(lower(t.value),lower(p_query))>0))
 AND (p_tag IS NULL OR EXISTS(SELECT 1 FROM m02.media_tags mt JOIN m02.tags t ON t.id=mt.tag_id
      WHERE mt.media_id=m.id AND t.value=p_tag))
 AND (NOT coalesce(p_favorites,false) OR EXISTS(SELECT 1 FROM m02.media_favorites f
      WHERE f.media_id=m.id AND f.account_id=app_internal.session_actor(p_session_hash) AND f.favorited))
 AND ((p_album IS NULL AND ((p_before_time IS NULL AND p_before_id IS NULL)
       OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND (m.created_at,m.id)<(p_before_time,p_before_id))))
   OR (p_album IS NOT NULL AND ((p_before_time IS NULL AND p_before_id IS NULL)
       OR (p_before_time IS NOT NULL AND p_before_id IS NOT NULL AND EXISTS(
         SELECT 1 FROM m02.media_album cursor_member
         WHERE cursor_member.album_id=p_album AND cursor_member.media_id=p_before_id
           AND (album_member.position,m.id)<(cursor_member.position,p_before_id))))))
 ORDER BY CASE WHEN p_album IS NOT NULL THEN album_member.position END ASC NULLS LAST,
          CASE WHEN p_album IS NULL THEN m.created_at END DESC NULLS LAST,
          CASE WHEN p_album IS NOT NULL THEN m.id END ASC NULLS LAST,
          CASE WHEN p_album IS NULL THEN m.id END DESC NULLS LAST
 LIMIT 51;
$fn$;
REVOKE ALL ON FUNCTION app_internal.search_media_album_page(text,text,text,boolean,text,uuid,date,date,date,date,text,uuid,timestamptz,uuid) FROM PUBLIC;
