-- P2.2 Paso 3.3 · Sonda: otorgar EXECUTE de las funciones pgsodium necesarias
-- al rol definer (postgres) y comprobar la salida real del hash.
grant execute on function pgsodium.crypto_generichash(bytea, bytea) to postgres;
grant execute on function pgsodium.crypto_sign_verify_detached(bytea, bytea, bytea) to postgres;

do $$
declare
  s text;
  h bytea;
begin
  h := pgsodium.crypto_generichash(
         convert_to('qbl1-hint', 'UTF8')
         || decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex')
       );
  s := 'len=' || octet_length(h)::text || ' first16=' || encode(substring(h, 1, 16), 'hex');
  raise exception 'PROBE:%', s;
end $$;
