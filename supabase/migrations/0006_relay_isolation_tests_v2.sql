-- P2.2 Paso 3.2 · Tests de aislamiento del relay (v2: sin colisión de nombres).
-- Se ejecutan como "atacante" usando RLS real (set local role + claims).
-- Si esta migración aplica, el aislamiento es VERDE. Limpia sus datos al final.

do $$
declare
  a_uuid   uuid  := '11111111-1111-1111-1111-111111111111';
  a2_uuid  uuid  := '11111111-1111-1111-1111-111111111112'; -- 2.º dispositivo de A
  b_uuid   uuid  := '22222222-2222-2222-2222-222222222222';
  a_hint   bytea := decode(repeat('aa', 16), 'hex');
  b_hint   bytea := decode(repeat('bb', 16), 'hex');
  env_a    bytea := decode(repeat('c1', 16), 'hex'); -- sobre en el buzón de A
  env_b    bytea := decode(repeat('c2', 16), 'hex'); -- sobre en el buzón de B
  env_ok   bytea := decode(repeat('c3', 16), 'hex'); -- sobre que A deposita a B
  env_bad  bytea := decode(repeat('c4', 16), 'hex'); -- intento de sender_hint ajeno
  v_payload bytea := decode(repeat('ab', 204), 'hex'); -- 204 B
  n         int;
  affected  int;
  got       bytea;
begin
  -- 0) Setup como propietario (bypassa RLS). Dos dispositivos de la MISMA
  --    identidad (A1 y A2) comparten recipient_hint.
  insert into public.devices(device_id, identity_id, recipient_hint, signing_pubkey, auth_user_id)
  values ('DEV-A1', 'qbl1:alice', a_hint, decode(repeat('01', 32), 'hex'), a_uuid),
         ('DEV-A2', 'qbl1:alice', a_hint, decode(repeat('01', 32), 'hex'), a2_uuid),
         ('DEV-B1', 'qbl1:bob',   b_hint, decode(repeat('02', 32), 'hex'), b_uuid);

  insert into public.envelopes(envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at)
  values (env_a, a_hint, b_hint, v_payload, octet_length(v_payload), now(), now() + interval '1 hour'),
         (env_b, b_hint, a_hint, v_payload, octet_length(v_payload), now(), now() + interval '1 hour');

  -- ===================================================== A (atacante)
  perform set_config('request.jwt.claims', json_build_object('sub', a_uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);

  -- A lee su propio buzón ✅
  select count(*) into n from public.envelopes where recipient_hint = a_hint;
  if n <> 1 then raise exception 'FAIL: A debería ver 1 sobre suyo, vio %', n; end if;

  -- A NO lee el buzón de B ❌
  select count(*) into n from public.envelopes where recipient_hint = b_hint;
  if n <> 0 then raise exception 'FAIL: A leyó el buzón de B'; end if;

  -- A NO lista dispositivos de B ❌
  select count(*) into n from public.devices where auth_user_id = b_uuid;
  if n <> 0 then raise exception 'FAIL: A vio dispositivos de B'; end if;

  -- A NO borra un envelope de B ❌
  delete from public.envelopes where envelope_id = env_b;
  get diagnostics affected = row_count;
  if affected <> 0 then raise exception 'FAIL: A borró un sobre de B'; end if;

  -- A NO modifica envelopes (sin política UPDATE) ❌
  update public.envelopes set payload = v_payload where envelope_id = env_a;
  get diagnostics affected = row_count;
  if affected <> 0 then raise exception 'FAIL: A modificó un envelope'; end if;

  -- A deposita un sobre válido a B (sender_hint = su propio buzón) ✅
  insert into public.envelopes(envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at)
  values (env_ok, b_hint, a_hint, v_payload, octet_length(v_payload), now(), now() + interval '1 hour');

  -- A NO puede insertar "como otro" (sender_hint = buzón de B) ❌
  begin
    insert into public.envelopes(envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at)
    values (env_bad, b_hint, b_hint, v_payload, octet_length(v_payload), now(), now() + interval '1 hour');
    raise exception 'FAIL: A insertó con sender_hint ajeno';
  exception
    when others then
      if sqlstate <> '42501' then raise; end if; -- 42501 = violación RLS
  end;

  execute 'reset role';

  -- ===================================================== A' (2.º dispositivo, misma identidad)
  perform set_config('request.jwt.claims', json_build_object('sub', a2_uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  select count(*) into n from public.envelopes where recipient_hint = a_hint;
  if n <> 1 then raise exception 'FAIL: el 2.º dispositivo de A no ve el buzón de A'; end if;
  select count(*) into n from public.devices where auth_user_id = a_uuid;
  if n <> 0 then raise exception 'FAIL: un dispositivo vio otros dispositivos'; end if;
  execute 'reset role';

  -- ===================================================== B
  perform set_config('request.jwt.claims', json_build_object('sub', b_uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  -- B recibe: su sobre del setup + el depositado por A ✅
  select count(*) into n from public.envelopes where recipient_hint = b_hint;
  if n <> 2 then raise exception 'FAIL: B debería ver 2 sobres, vio %', n; end if;
  -- B NO lee el buzón de A ❌
  select count(*) into n from public.envelopes where recipient_hint = a_hint;
  if n <> 0 then raise exception 'FAIL: B leyó el buzón de A'; end if;
  execute 'reset role';

  -- ===================================================== Relay ciego
  select e.payload into got from public.envelopes e where e.envelope_id = env_a;
  if got is distinct from v_payload then
    raise exception 'FAIL: el relay transformó el payload (no es byte a byte)';
  end if;
  select count(*) into n from pg_trigger
    where tgrelid = 'public.envelopes'::regclass and not tgisinternal;
  if n <> 0 then raise exception 'FAIL: hay triggers sobre envelopes'; end if;
  select count(*) into n from information_schema.columns
    where table_schema = 'public' and table_name = 'envelopes'
      and (column_name ilike '%body%' or column_name ilike '%content%'
           or column_name ilike '%text%' or column_name ilike '%plain%');
  if n <> 0 then raise exception 'FAIL: hay columnas de contenido en envelopes'; end if;

  -- ===================================================== Cleanup
  delete from public.envelopes where envelope_id in (env_a, env_b, env_ok, env_bad);
  delete from public.devices where auth_user_id in (a_uuid, a2_uuid, b_uuid);
end $$;
