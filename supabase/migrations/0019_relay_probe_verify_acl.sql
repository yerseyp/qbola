-- P2.2 Paso 3.3 · Sonda: ¿es ejecutable crypto_sign_verify_detached por postgres?
do $$
declare s text;
begin
  select 'owner=' || p.proowner::regrole::text
       || ' acl=' || coalesce(p.proacl::text, '(default)')
       || ' has=' || has_function_privilege(p.oid, 'EXECUTE')::text
    into s
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'pgsodium' and p.proname = 'crypto_sign_verify_detached';
  raise exception 'PROBE:%', s;
end $$;
