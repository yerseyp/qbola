-- P2.2 Paso 3.3 · Sonda: firmas reales de pgsodium (salida vía excepción).
-- La extensión se crea dentro de la transacción; al lanzar, se revierte, pero
-- obtenemos las firmas exactas para escribir la comprobación correcta.
create extension if not exists pgsodium;

do $$
declare s text;
begin
  select coalesce(string_agg(p.oid::regprocedure::text, ' | ' order by p.oid::regprocedure::text), '(ninguna)')
    into s
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'pgsodium'
     and p.proname in ('crypto_generichash', 'crypto_sign_verify_detached', 'crypto_sign_detached');
  raise exception 'PROBE pgsodium: %', s;
end $$;
