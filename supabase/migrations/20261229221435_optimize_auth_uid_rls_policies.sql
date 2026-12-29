DO $$
DECLARE
  pol record;
  using_expr text;
  check_expr text;
  stmt text;
BEGIN
  FOR pol IN
    SELECT
      n.nspname AS schema_name,
      c.relname AS table_name,
      p.polname AS policy_name,
      pg_get_expr(p.polqual, p.polrelid) AS using_expr,
      pg_get_expr(p.polwithcheck, p.polrelid) AS check_expr
    FROM pg_policy p
    JOIN pg_class c ON c.oid = p.polrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND (
        coalesce(pg_get_expr(p.polqual, p.polrelid), '') LIKE '%auth.uid()%'
        OR coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '') LIKE '%auth.uid()%'
      )
  LOOP
    using_expr := CASE
      WHEN pol.using_expr IS NULL THEN NULL
      ELSE replace(pol.using_expr, 'auth.uid()', '(select auth.uid())')
    END;
    check_expr := CASE
      WHEN pol.check_expr IS NULL THEN NULL
      ELSE replace(pol.check_expr, 'auth.uid()', '(select auth.uid())')
    END;
    stmt := format('ALTER POLICY %I ON %I.%I', pol.policy_name, pol.schema_name, pol.table_name);
    IF using_expr IS NOT NULL THEN
      stmt := stmt || format(' USING (%s)', using_expr);
    END IF;
    IF check_expr IS NOT NULL THEN
      stmt := stmt || format(' WITH CHECK (%s)', check_expr);
    END IF;
    EXECUTE stmt;
  END LOOP;
END $$;
