-- ON CONFLICT DO NOTHING used by membership commands requires immediate arbiters.
ALTER TABLE m02.media_album DROP CONSTRAINT media_album_position_key;
ALTER TABLE m02.media_album ADD CONSTRAINT media_album_position_key UNIQUE(album_id,position);
DROP INDEX IF EXISTS public.m02_media_album_order;
