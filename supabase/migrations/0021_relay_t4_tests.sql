-- P2.2 Paso 3.3 · Tests de T4 (commit): verificación Ed25519 real de pgsodium +
-- single-use + expiración + binding de sesión + idempotencia + conflictos.
-- Usa los vectores firmados por Dart (tool/generate_relay_t4_vectors.dart).
-- Si esta migración aplica, el núcleo de seguridad de T4 es VERDE.

do $$
declare
  uid_a1 uuid := '11111111-1111-1111-1111-111111111111';
  uid_a2 uuid := '11111111-1111-1111-1111-111111111112';
  uid_b1 uuid := '22222222-2222-2222-2222-222222222222';

  pub_a  bytea := decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex');
  pub_b  bytea := decode('11693cad59d69e824ece30c101bca84b0ea7218fc418db10763af2544a5f0e1d', 'hex');
  hint_a bytea := decode('135480b9ba468983de5fdd7bed22c885', 'hex');
  hint_b bytea := decode('145ea0ed62b9f963d60cb6703d6693ca', 'hex');

  dev_a1 text := 'M6GT38D1M6GT38D1M6GT38D1M4';
  dev_a2 text := 'MAHA58N2MAHA58N2MAHA58N2M8';
  dev_a3 text := 'MEHT78X3MEHT78X3MEHT78X3MC';
  dev_b1 text := 'P6RV3CDHP6RV3CDHP6RV3CDHP4';

  sig_a1_ok   bytea := decode('c921b89850567a561448f57769a1f9049299b5aa8749f0afa707781cce5ada079e50c4a9be89a52244c8b7cad4778bece1826f5192cf01aa1c1a56f0b8e4aa03', 'hex');
  sig_a2_ok   bytea := decode('c8eb42ae9d4e4b96a5836fc4c5cdf713f07c0a6cf546785a6fb3e8b114fc754abaec256637d0315781af03374cfb2c71d5b74288183180229cbff159faa85605', 'hex');
  sig_b1_ok   bytea := decode('880c9505e8da9dcdf8f1e70595d9d297f84effaed7715e57a9b6295e40bff54572d5343a7555deced59de8f9327e46bc75a964a84b98ee573f62e8261caa8a04', 'hex');
  sig_a1_baduid bytea := decode('23ca263779d3048947948be0add7a32f7b375c0dd0b7f9e863155a578502748672301480425d43bd64ed9dd47aaf97252bc0c26fd0bd94250a1c2ca7a2f19806', 'hex');
  sig_b1_devconf bytea := decode('22ad6c94ec3773e37b5099b122f9b777e982025dae6a830ea6be4d121c2251a22ff2a443f45d36dfd93d9a11d72ff0d276b3b83ab5678fde4e9ded9fea1e3e0f', 'hex');
  sig_a1_idem bytea := decode('aa53998acc908cecade1b4fb6b354194f29b76482159222a378da285bb9c5cd401a5b10fa7becc2f01e51d23b4b9def8492e2fbab9b6481baac46dac83317a07', 'hex');
  sig_a3_sess bytea := decode('cd0f1d219c0e62de33d28e2e1a0d5da5660004511b2295c3b000827b18860e85c2991c19abd85a5ac2907f22b4c52345a1d84c3c57727f3f27b516d3962ba80b', 'hex');

  c_happy  uuid := gen_random_uuid();
  c_a2     uuid := gen_random_uuid();
  c_idem   uuid := gen_random_uuid();
  c_key    uuid := gen_random_uuid();
  c_sess   uuid := gen_random_uuid();
  c_mism   uuid := gen_random_uuid();
  c_wrong  uuid := gen_random_uuid();
  c_badsig uuid := gen_random_uuid();
  c_exp    uuid := gen_random_uuid();
  c_b      uuid := gen_random_uuid();
  res jsonb;
  n int;
begin
  insert into public.relay_challenges(
    challenge_id, auth_user_id, device_id, signing_pubkey, recipient_hint, nonce, expires_at
  ) values
    (c_happy, uid_a1, dev_a1, pub_a, hint_a, decode(repeat('11',32),'hex'), now() + interval '2 min'),
    (c_a2,    uid_a2, dev_a2, pub_a, hint_a, decode(repeat('22',32),'hex'), now() + interval '2 min'),
    (c_idem,  uid_a1, dev_a1, pub_a, hint_a, decode(repeat('55',32),'hex'), now() + interval '2 min'),
    (c_key,   uid_b1, dev_a1, pub_b, hint_b, decode(repeat('44',32),'hex'), now() + interval '2 min'),
    (c_sess,  uid_a1, dev_a3, pub_a, hint_a, decode(repeat('66',32),'hex'), now() + interval '2 min'),
    (c_mism,  uid_a1, dev_a1, pub_a, hint_a, decode(repeat('11',32),'hex'), now() + interval '2 min'),
    (c_wrong, uid_a1, dev_a1, pub_a, hint_a, decode(repeat('11',32),'hex'), now() + interval '2 min'),
    (c_badsig,uid_a1, dev_a1, pub_a, hint_a, decode(repeat('11',32),'hex'), now() + interval '2 min'),
    (c_exp,   uid_a1, dev_a1, pub_a, hint_a, decode(repeat('11',32),'hex'), now() - interval '1 min'),
    (c_b,     uid_b1, dev_b1, pub_b, hint_b, decode(repeat('33',32),'hex'), now() + interval '2 min');

  -- ===== S1: alta feliz (firma Ed25519 válida) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_happy, sig_a1_ok) into res;
  execute 'reset role';
  if res->>'status' <> 'registered' then raise exception 'S1 FAIL: %', res; end if;

  -- ===== S2: 2.º dispositivo de la MISMA identidad (misma clave/buzón) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a2)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_a2, sig_a2_ok) into res;
  execute 'reset role';
  if res->>'status' <> 'registered' then raise exception 'S2 FAIL: %', res; end if;
  select count(*) into n from public.devices where recipient_hint = hint_a;
  if n <> 2 then raise exception 'S2 FAIL: devices hint_a=%', n; end if;

  -- ===== S3: challenge reutilizado =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_happy, sig_a1_ok) into res;
  execute 'reset role';
  if res->>'status' <> 'challenge_reused' then raise exception 'S3 FAIL: %', res; end if;

  -- ===== S4: mismo device + misma clave (idempotente) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_idem, sig_a1_idem) into res;
  execute 'reset role';
  if res->>'status' <> 'already_registered' then raise exception 'S4 FAIL: %', res; end if;

  -- ===== S5: misma device con clave DISTINTA (sin reemplazo silencioso) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_key, sig_b1_devconf) into res;
  execute 'reset role';
  if res->>'status' <> 'device_key_conflict' then raise exception 'S5 FAIL: %', res; end if;
  select count(*) into n from public.devices where device_id = dev_a1 and signing_pubkey = pub_a;
  if n <> 1 then raise exception 'S5 FAIL: la clave de dev_a1 cambió'; end if;

  -- ===== S6: la sesión ya tiene un dispositivo =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_sess, sig_a3_sess) into res;
  execute 'reset role';
  if res->>'status' <> 'session_already_registered' then raise exception 'S6 FAIL: %', res; end if;

  -- ===== S7: firma de OTRA sesión (challenge de uid_a1, commit como uid_b1) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_mism, sig_a1_ok) into res;
  execute 'reset role';
  if res->>'status' <> 'session_mismatch' then raise exception 'S7 FAIL: %', res; end if;

  -- ===== S8: firma con auth.uid() distinto en el mensaje canónico =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_wrong, sig_a1_baduid) into res;
  execute 'reset role';
  if res->>'status' <> 'signature_invalid' then raise exception 'S8 FAIL: %', res; end if;

  -- ===== S9: firma inválida =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_badsig, decode(repeat('00',64),'hex')) into res;
  execute 'reset role';
  if res->>'status' <> 'signature_invalid' then raise exception 'S9 FAIL: %', res; end if;

  -- ===== S10: challenge expirado =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_exp, sig_a1_ok) into res;
  execute 'reset role';
  if res->>'status' <> 'challenge_expired' then raise exception 'S10 FAIL: %', res; end if;

  -- ===== S11: challenge inexistente =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(gen_random_uuid(), sig_a1_ok) into res;
  execute 'reset role';
  if res->>'status' <> 'challenge_invalid' then raise exception 'S11 FAIL: %', res; end if;

  -- ===== S12: alta de B (identidad distinta, buzón distinto) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.relay_register_commit(c_b, sig_b1_ok) into res;
  execute 'reset role';
  if res->>'status' <> 'registered' then raise exception 'S12 FAIL: %', res; end if;
  select count(*) into n from public.devices where recipient_hint = hint_b;
  if n <> 1 then raise exception 'S12 FAIL: devices hint_b=%', n; end if;

  -- ===== S13: devices sigue sin INSERT directo desde cliente =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  begin
    insert into public.devices(device_id, recipient_hint, signing_pubkey, auth_user_id)
    values (dev_a3, hint_a, pub_a, uid_a1);
    raise exception 'S13 FAIL: se permitió INSERT directo en devices';
  exception
    when insufficient_privilege then null; -- 42501 esperado
  end;
  execute 'reset role';

  -- ===== S14: ningún secreto privado en el esquema =====
  select count(*) into n from information_schema.columns
   where table_schema = 'public' and table_name in ('devices','relay_challenges')
     and (column_name ilike '%secret%' or column_name ilike '%private%'
          or column_name ilike '%seed%' or column_name ilike '%priv%');
  if n <> 0 then raise exception 'S14 FAIL: posible columna de secreto'; end if;

  -- ===== Cleanup =====
  delete from public.relay_challenges
   where challenge_id in (c_happy, c_a2, c_idem, c_key, c_sess, c_mism, c_wrong, c_badsig, c_exp, c_b);
  delete from public.devices where auth_user_id in (uid_a1, uid_a2, uid_b1);
end $$;
