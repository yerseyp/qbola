-- P2.2 Paso 3.3 · Sonda: rol actual y privilegios sobre pgsodium + intento DEFINER.
create or replace function public.__probe_gh(p_msg bytea)
returns text
language plpgsql
security definer
set search_path = public, pgsodium
as $$
declare s text := '';
begin
  begin
    s := s || ' | 1arg=' || encode(substring(pgsodium.crypto_generichash(p_msg), 1, 16), 'hex');
  exception when others then s := s || ' | 1arg=ERR:' || sqlerrm; end;
  begin
    s := s || ' | 2arg_null=' || encode(substring(pgsodium.crypto_generichash(p_msg, NULL::bytea), 1, 16), 'hex');
  exception when others then s := s || ' | 2arg_null=ERR:' || sqlerrm; end;
  return s;
end $$;

do $$
declare s text;
begin
  s := 'user=' || current_user || ' session=' || session_user
    || ' has2=' || has_function_privilege('pgsodium.crypto_generichash(bytea,bytea)', 'EXECUTE')::text
    || ' has3=' || has_function_privilege('pgsodium.crypto_generichash(bytea,bigint,bytea)', 'EXECUTE')::text
    || public.__probe_gh(
         convert_to('qbl1-hint', 'UTF8')
         || decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex')
       );
  raise exception 'PROBE:%', s;
end $$;

drop function public.__probe_gh(bytea);
