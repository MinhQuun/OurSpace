-- Allow the application runtime to resolve its security-definer service functions.
GRANT USAGE ON SCHEMA app_internal TO ourspace_runtime;

-- Grant only the authenticated session, request-budget, and media-picker calls used by the runtime.
GRANT EXECUTE ON FUNCTION app_internal.authenticate_session(text),
  app_internal.consume_pairing_request(text,text),
  app_internal.search_media_timeline_page(text,text,text,boolean,text,uuid,date,date,date,date,text,date,date,uuid,text,boolean,timestamp without time zone,timestamptz,uuid),
  app_internal.list_media_picker_variants(text,uuid[])
  TO ourspace_runtime;
