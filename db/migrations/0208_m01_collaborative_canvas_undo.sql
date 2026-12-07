-- Add atomic absolute layer-order restoration to the existing versioned
-- transform command without rewriting already-applied migration history.
DO $migration$
DECLARE
  definition text;
  rewritten text;
BEGIN
  SELECT pg_get_functiondef(
    'app_internal.update_photobook_page_element_transform(text,uuid,uuid,uuid,bigint,uuid,numeric,text,boolean)'::regprocedure
  ) INTO definition;
  IF position('IN (''text'',''image'',''sticker'')' IN definition)=0
    OR position('p_layer_action NOT IN (''none'',''front'',''back'',''forward'',''backward'')' IN definition)=0 THEN
    RAISE EXCEPTION 'unexpected photobook element transform function definition';
  END IF;
  rewritten := definition;
  rewritten := replace(
    rewritten,
    'p_layer_action NOT IN (''none'',''front'',''back'',''forward'',''backward'')',
    '(p_layer_action NOT IN (''none'',''front'',''back'',''forward'',''backward'') AND p_layer_action !~ ''^set:[0-9]{1,5}$'')'
  );
  rewritten := replace(rewritten, '  old_ordinal integer;', '  old_ordinal integer;' || E'\n' || '  target_ordinal integer;');
  rewritten := replace(
    rewritten,
    '  SELECT coalesce(jsonb_agg(',
    '  IF p_layer_action ~ ''^set:[0-9]{1,5}$'' THEN' || E'\n' ||
    '    target_ordinal:=substring(p_layer_action from 5)::integer+1;' || E'\n' ||
    '    IF target_ordinal<1 OR target_ordinal>layer_count THEN' || E'\n' ||
    '      RAISE EXCEPTION ''invalid photobook element layer order'' USING ERRCODE=''22023'';' || E'\n' ||
    '    END IF;' || E'\n' ||
    '  END IF;' || E'\n' ||
    '  SELECT coalesce(jsonb_agg('
  );
  rewritten := replace(
    rewritten,
    'WHEN p_layer_action=''front'' THEN',
    'WHEN p_layer_action ~ ''^set:[0-9]{1,5}$'' THEN CASE' || E'\n' || '        WHEN item.ord=old_ordinal THEN target_ordinal' || E'\n' || '        WHEN old_ordinal<target_ordinal AND item.ord>old_ordinal AND item.ord<=target_ordinal THEN item.ord-1' || E'\n' || '        WHEN old_ordinal>target_ordinal AND item.ord>=target_ordinal AND item.ord<old_ordinal THEN item.ord+1' || E'\n' || '        ELSE item.ord END' || E'\n' || '      WHEN p_layer_action=''front'' THEN'
  );
  IF rewritten = definition OR position('target_ordinal' IN rewritten)=0
    OR position('sticker' IN rewritten)=0
    OR position('^set:[0-9]{1,5}$' IN rewritten)=0
    OR position('target_ordinal:=substring(p_layer_action from 5)::integer+1' IN rewritten)=0
    OR position('WHEN p_layer_action ~ ''^set:[0-9]{1,5}$'' THEN CASE' IN rewritten)=0 THEN
    RAISE EXCEPTION 'unexpected photobook element transform function definition';
  END IF;
  EXECUTE rewritten;
END
$migration$;
