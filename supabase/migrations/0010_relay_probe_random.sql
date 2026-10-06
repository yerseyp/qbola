-- P2.2 Paso 3.3 · Sonda: generador aleatorio CSPRNG disponible (salida vía excepción).
create extension if not exists pgsodium;

do $$
declare s text;
begin
  select coalesce(string_agg(p.oid::regprocedure::text, ' | ' order by p.oid::regprocedure::text), '(ninguna)')
    into s
    from pg_proc p
   where p.proname in ('randombytes_buf', 'gen_random_bytes');
  raise exception 'PROBE rand: %', s;
end $$;
