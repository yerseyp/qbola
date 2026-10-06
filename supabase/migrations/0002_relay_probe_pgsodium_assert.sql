-- P2.2 Paso 3.2 · Condición 1 (sonda binaria): falla si pgsodium no puede
-- verificar Ed25519, para no diseñar T4 sobre una capacidad inexistente.
-- Éxito de esta migración == pgsodium Ed25519 DISPONIBLE.

do $$
begin
  if to_regprocedure('pgsodium.crypto_sign_verify_detached(bytea,bytea,bytea)') is null then
    raise exception 'PGSODIUM_ED25519_UNAVAILABLE';
  end if;
  if to_regprocedure('pgsodium.crypto_generichash(bytea,bytea,integer)') is null then
    raise exception 'PGSODIUM_GENERICHASH_UNAVAILABLE';
  end if;
  if not exists (select 1 from pg_extension where extname = 'pgsodium') then
    raise exception 'PGSODIUM_EXTENSION_MISSING';
  end if;
end $$;
