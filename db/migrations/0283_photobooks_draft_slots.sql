-- PB-06. Return template metadata only to the authorized Draft editor.
-- Leave gaps for deleted or unreadable layers, without identifying them.
DO $migration$
DECLARE
  definition text:=pg_get_functiondef('app_internal.read_photobook_source(text,uuid,text)'::regprocedure);
  marker text:=$old$'canManage',snapshot.value->'canManage',
      'content',jsonb_build_object($old$;
  replacement text:=$new$'canManage',snapshot.value->'canManage',
      'content',CASE WHEN jsonb_typeof(snapshot.value#>'{content,templateSlotIds}')='array'
        AND jsonb_typeof(snapshot.value#>'{content,templateId}')='string'
        THEN jsonb_build_object(
          'templateId',snapshot.value#>'{content,templateId}',
          'templateSlotIds',(
            SELECT coalesce(jsonb_agg(CASE WHEN EXISTS (
              SELECT 1 FROM jsonb_array_elements(visible.elements) AS layer(item)
              WHERE layer.item->'id'=slot.item
            ) THEN slot.item END ORDER BY slot.ordinal),'[]'::jsonb)
            FROM jsonb_array_elements(snapshot.value#>'{content,templateSlotIds}')
              WITH ORDINALITY AS slot(item,ordinal)
          )
        ) ELSE '{}'::jsonb END || jsonb_build_object($new$;
BEGIN
  IF length(definition)-length(replace(definition,marker,''))<>length(marker) THEN
    RAISE EXCEPTION 'Unexpected Draft Page projection';
  END IF;
  EXECUTE replace(definition,marker,replacement);
END;
$migration$;
