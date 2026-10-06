-- P2.2 Paso 3.3 · Sonda: argumentos reales de crypto_generichash / sign_verify.
do $$
declare s text;
begin
  select string_agg(
           p.oid::regprocedure::text || ' :: ' || pg_get_function_arguments(p.oid),
           ' || ' order by p.oid::regprocedure::text)
    into s
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'pgsodium'
     and p.proname in ('crypto_generichash', 'crypto_sign_verify_detached');
  raise exception 'PROBE args: %', s;
end $$;
