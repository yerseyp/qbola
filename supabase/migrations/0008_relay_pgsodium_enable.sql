-- P2.2 Paso 3.3 · Intento de habilitar pgsodium para verificar Ed25519 en SQL.
-- Si esta migración aplica, T4 puede implementarse y TESTEARSE en SQL.
do $$
begin
  if not exists (select 1 from pg_available_extensions where name = 'pgsodium') then
    raise exception 'PGSODIUM_NOT_AVAILABLE';
  end if;
end $$;

create extension if not exists pgsodium;

do $$
begin
  if to_regprocedure('pgsodium.crypto_sign_verify_detached(bytea,bytea,bytea)') is null then
    raise exception 'PGSODIUM_SIGN_VERIFY_STILL_MISSING';
  end if;
  if to_regprocedure('pgsodium.crypto_generichash(bytea,bytea,integer)') is null then
    raise exception 'PGSODIUM_GENERICHASH_STILL_MISSING';
  end if;
end $$;
