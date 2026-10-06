-- P2.2 Paso 3.3 · Sonda: salida real de crypto_generichash (esperado a=135480b9ba468983de5fdd7bed22c885).
do $$
declare
  pub_a bytea := decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex');
  msg bytea := convert_to('qbl1-hint', 'UTF8') || pub_a;
  s text := '';
begin
  begin
    s := s || ' | 1arg=' || encode(substring(pgsodium.crypto_generichash(msg), 1, 16), 'hex');
  exception when others then s := s || ' | 1arg=ERR:' || sqlerrm; end;
  begin
    s := s || ' | 2arg_null=' || encode(substring(pgsodium.crypto_generichash(msg, NULL::bytea), 1, 16), 'hex');
  exception when others then s := s || ' | 2arg_null=ERR:' || sqlerrm; end;
  raise exception 'PROBE:%', s;
end $$;
