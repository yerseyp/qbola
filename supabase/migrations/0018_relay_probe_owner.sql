-- P2.2 Paso 3.3 · Sonda final pgsodium: dueño y ACL de crypto_generichash.
do $$
declare s text;
begin
  select 'owner=' || p.proowner::regrole::text
       || ' acl=' || coalesce(p.proacl::text, '(default)')
    into s
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'pgsodium'
     and p.proname = 'crypto_generichash'
     and pg_get_function_arguments(p.oid) = 'message bytea, key bytea DEFAULT NULL::bytea';
  raise exception 'PROBE:%', s;
end $$;
