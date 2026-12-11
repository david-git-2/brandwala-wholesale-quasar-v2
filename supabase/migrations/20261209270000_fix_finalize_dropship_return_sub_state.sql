-- Fix finalize_dropship_return: use valid return_sub_state 'return_requested' for partial returns.
DO $$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef('public.finalize_dropship_return(bigint,jsonb,numeric,boolean,text,text)'::regprocedure)
  INTO v_def;

  v_def := replace(v_def, '''partial_return''', '''return_requested''');

  EXECUTE v_def;
END $$;
