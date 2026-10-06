-- P2.2 Paso 3.3 · Sonda: qué forma de pgsodium.crypto_generichash produce el
-- hint correcto (esperado a = 135480b9ba468983de5fdd7bed22c885).
do $$
declare
  pub_a bytea := decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex');
  msg bytea := convert_to('qbl1-hint', 'UTF8') || pub_a;
  s text := '';
begin
  begin
    s := s || ' | 2_null=' || encode(substring(pgsodium.crypto_generichash(msg, null::bytea), 1, 16), 'hex');
  exception when others then s := s || ' | 2_null=ERR'; end;
  begin
    s := s || ' | 2_len32_null=' || encode(substring(pgsodium.crypto_generichash(msg, 32::bigint, null::bytea), 1, 16), 'hex');
  exception when others then s := s || ' | 2_len32_null=ERR'; end;
  begin
    s := s || ' | 2_null_len32=' || encode(substring(pgsodium.crypto_generichash(msg, null::bytea, 32::bigint), 1, 16), 'hex');
  exception when others then s := s || ' | 2_null_len32=ERR'; end;
  raise exception 'PROBE generichash:%', s;
end $$;
