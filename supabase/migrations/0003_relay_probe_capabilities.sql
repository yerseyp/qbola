-- P2.2 Paso 3.2 · Detalle de capacidades (la excepción transmite la salida).
do $$
begin
  raise exception 'PROBE ext=% gh=% ed=%',
    (select count(*) from pg_extension where extname = 'pgsodium'),
    (to_regprocedure('pgsodium.crypto_generichash(bytea,bytea,integer)') is not null),
    (to_regprocedure('pgsodium.crypto_sign_verify_detached(bytea,bytea,bytea)') is not null);
end $$;
