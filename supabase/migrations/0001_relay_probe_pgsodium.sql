-- P2.2 Paso 3.2 · Condición 1: sonda de disponibilidad de pgsodium (Ed25519).
-- NO crea objetos ni modifica datos. Solo informa de capacidades.
-- Criterio: si crypto_sign_verify_detached no está, se PARA T4 y se evalúa
-- una Edge Function (no se improvisa criptografía en SQL).

select
  to_regprocedure('pgsodium.crypto_sign_verify_detached(bytea,bytea,bytea)') is not null
    as ed25519_verify_available,
  to_regprocedure('pgsodium.crypto_generichash(bytea,bytea,integer)') is not null
    as generichash_available,
  (select extversion from pg_extension where extname = 'pgsodium')
    as pgsodium_version;
