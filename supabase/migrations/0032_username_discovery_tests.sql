-- 0032 · Tests de servidor de 0031 (descubrimiento por @username).
--
-- Cubre: normalización, unicidad, política (reservados/longitud/solo dígitos),
-- firma Ed25519, tarjeta/identidad, descubribilidad ON/OFF, cooldown, límite de
-- cambios, RLS (authenticated/anon) y rate limit.
--
-- Usa los vectores firmados por Dart (`tool/generate_username_vectors.dart`,
-- mismas identidades de prueba que T4). Si esta migración aplica sin excepción,
-- la FASE 1 queda VERDE en el servidor. Limpia sus datos al final.

do $$
declare
  -- Identidades de prueba (semillas 1 = alice, 100 = bob; iguales que T4).
  uid_a1 uuid := '11111111-1111-1111-1111-111111111111';
  uid_b1 uuid := '22222222-2222-2222-2222-222222222222';
  uid_x  uuid := '33333333-3333-3333-3333-333333333333'; -- sin dispositivo

  pub_a  bytea := decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex');
  pub_b  bytea := decode('11693cad59d69e824ece30c101bca84b0ea7218fc418db10763af2544a5f0e1d', 'hex');
  hint_a bytea := decode('135480b9ba468983de5fdd7bed22c885', 'hex');
  hint_b bytea := decode('145ea0ed62b9f963d60cb6703d6693ca', 'hex');

  card_a bytea := decode('01b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b6967f12dcd8f7f5b5f9eb47138bb33581b2f01730a90191b6495be4da3a35e4605616c69636541557066bd209ed12459851b3c396e79e2f8e5f64802d5a51f631c123be0c9424ed51e7e436630932ec3927a728ed846eb1c48db5aed18a71649b32a81646c0c', 'hex');
  card_b bytea := decode('0111693cad59d69e824ece30c101bca84b0ea7218fc418db10763af2544a5f0e1d7a99e27485caa4e9c2914c6a6cdf8d7c4f33c157bd64158324f48096954e454103626f628e8d70452cb45dad4c91de08df9b17054beb51fa8f5c1d1ad1c0d318b1acdbf1aad34f20210c8bf17a884000ae8ac7b16173cad8f6fc022e018ad7cf3c35d501', 'hex');

  dev_a1 text := 'M6GT38D1M6GT38D1M6GT38D1M4';
  dev_b1 text := 'P6RV3CDHP6RV3CDHP6RV3CDHP4';

  sig_a_yersey    bytea := decode('3e93a574f4345c909d6afdb1b8a8f25ea9808db580480af87475fe56d89eba18a31740fb171ff8c308eb6158643fabed38f4a133b7103f3a17ba58c3f1e20008', 'hex');
  sig_b_yersey    bytea := decode('b766924eace103ab0993caeff0ad6a153bdff3267ee19ea9347ca7cc4f8c15b1f4c39d409ea90e4423156733d5e3fa9a9890835b4e098ec98e9908f13b94590b', 'hex');
  sig_a_admin     bytea := decode('2058e6764a354c2c996531c072490ecf620947e9b67696bd2d868cfaa3d9bac50507694ada8efac29ca3d14c2132517ea7d1b5c5324560b9ff7940eeb6215004', 'hex');
  sig_a_ab        bytea := decode('24aa81439035b1f63c51109f518665de6e3a97df0762663d7a5cf1781d2d94285ad804beb03a61230cf49d575fd93bb69857c2bcd27b25b268589c179d43ca03', 'hex');
  sig_a_12345     bytea := decode('219c46e7124cb602446c9fd097cec1afd45f1c8eae26b7c16fda985dac3d9ce3f60da13977956000fa9378fb6b816dd869be4aef535da87928fc73ee33d28a0d', 'hex');
  sig_b_bobito    bytea := decode('b147224b8f88e88b8a9692779c2ec9aab66dfa79de8a402db813bd820726ac1fd4908d2daccdc16d2dbdd0383bbd9887c0e43d8dac3843db48ce08a97c389603', 'hex');
  sig_b_bobby     bytea := decode('84a0de219bf2197b65b4a21816059ac6888c881204d78fed2f06ab0ab5cdea311e02480fcee064ec6def16d5518ad33ebdaebb95a1eb5c24a9032bfd19aa2803', 'hex');
  sig_b_bobby2    bytea := decode('d3fd93621a1d6ea44343736584724e808aaaf4f001b640583522ba98a02969a0975f2bda5423cd31584efa6887394020446d0e12f5c465f013b5c4b23c4fa900', 'hex');
  sig_b_bobby3    bytea := decode('b883803a494cb698855b179fb7c4228c17b059dd29a9dac4c63d9c549338f034da7a13b1466dafc4593b78ecb6344c13fe1a25f88bbd1b011d327d867261d503', 'hex');
  sig_b_rel_bobby2 bytea := decode('9aeff4db61fce1153baaf033444b750fc098423c010836be494f1b22c52cac95390ed86a4804b675faec41888bc2a841cb7b93344af43407ad2284577576b20a', 'hex');
  sig_a_wrong     bytea := decode('ec625765139cffc3f988e4721b864d91d0eca155c802a6f4fa304f3d830fd635f6114ca5018327e0d3c9ef1844ecbb663f54a72ec9d1e07e6ad1d35ec69e9504', 'hex');

  res    jsonb;
  n      int;
  v_card bytea;
  v_txt  text;
  v_ok   boolean;
begin
  -- ===== Preparación (el owner bypassa RLS) =====
  delete from public.devices where auth_user_id in (uid_a1, uid_b1)
     or device_id in (dev_a1, dev_b1);
  insert into public.devices(device_id, recipient_hint, signing_pubkey, auth_user_id)
  values (dev_a1, hint_a, pub_a, uid_a1),
         (dev_b1, hint_b, pub_b, uid_b1);

  -- ===== T1 · Publicar (discoverable OFF por defecto) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('yersey', card_a, false, sig_a_yersey) into res;
  execute 'reset role';
  if res->>'status' <> 'ok' then
    raise exception 'T1 FAIL: status %', res;
  end if;
  select count(*) into n from public.usernames
   where username_normalized = 'yersey' and signing_pubkey = pub_a
     and discoverable = false;
  if n <> 1 then
    raise exception 'T1 FAIL: fila no creada (n=%)', n;
  end if;

  -- ===== T2 · discoverable = false ⇒ no se resuelve =====
  select count(*) into n from public.username_resolve('yersey');
  if n <> 0 then
    raise exception 'T2 FAIL: se resolvió con discoverable=false';
  end if;

  -- ===== T3 · Normalización (@YERSEY ≡ yersey) + activar descubribilidad =====
  -- La firma es la MISMA que T1: el mensaje canónico usa el valor normalizado.
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('@YERSEY', card_a, true, sig_a_yersey) into res;
  execute 'reset role';
  if res->>'status' <> 'ok' or (res->>'discoverable')::boolean is not true then
    raise exception 'T3 FAIL: status %', res;
  end if;
  select count(*) into n from public.usernames where signing_pubkey = pub_a;
  if n <> 1 then
    raise exception 'T3 FAIL: debe haber UNA fila por identidad (n=%)', n;
  end if;

  -- ===== T4 · Resolver con ON (normaliza la consulta) y devuelve la tarjeta =====
  select count(*) into n from public.username_resolve('@YERSEY');
  if n <> 1 then
    raise exception 'T4 FAIL: no se resolvió con discoverable=true (n=%)', n;
  end if;
  select card into v_card from public.username_resolve('@YERSEY');
  if v_card <> card_a then
    raise exception 'T4 FAIL: tarjeta inesperada';
  end if;

  -- ===== T5 · Unicidad global (Bob intenta el nombre de Alice) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('yersey', card_b, true, sig_b_yersey) into res;
  execute 'reset role';
  if res->>'status' <> 'username_taken' then
    raise exception 'T5 FAIL: status %', res;
  end if;

  -- ===== T6/T7/T8 · Política (reservado / corto / solo dígitos) =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('admin', card_a, true, sig_a_admin) into res;
  if res->>'status' <> 'username_invalid' then
    raise exception 'T6 FAIL: reservado aceptado (%)', res;
  end if;
  select public.username_publish('ab', card_a, true, sig_a_ab) into res;
  if res->>'status' <> 'username_invalid' then
    raise exception 'T7 FAIL: longitud inválida aceptada (%)', res;
  end if;
  select public.username_publish('12345', card_a, true, sig_a_12345) into res;
  if res->>'status' <> 'username_invalid' then
    raise exception 'T8 FAIL: solo dígitos aceptado (%)', res;
  end if;

  -- ===== T9 · Firma inválida (firmado para otro mensaje) =====
  select public.username_publish('yersey', card_a, true, sig_a_wrong) into res;
  if res->>'status' <> 'signature_invalid' then
    raise exception 'T9 FAIL: status %', res;
  end if;

  -- ===== T10 · Tarjeta de OTRA identidad ⇒ key_mismatch =====
  select public.username_publish('yersey', card_b, true, sig_a_yersey) into res;
  if res->>'status' <> 'key_mismatch' then
    raise exception 'T10 FAIL: status %', res;
  end if;
  execute 'reset role';

  -- ===== T11 · Sesión sin dispositivo enrolado =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_x)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('otracosa', card_a, true, sig_a_yersey) into res;
  execute 'reset role';
  if res->>'status' <> 'device_not_enrolled' then
    raise exception 'T11 FAIL: status %', res;
  end if;

  -- ===== T12 · Bob publica 'bobito' =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('bobito', card_b, true, sig_b_bobito) into res;
  if res->>'status' <> 'ok' then
    raise exception 'T12 FAIL: status %', res;
  end if;

  -- ===== T13 · Cambio de username (libera el anterior) =====
  select public.username_publish('bobby', card_b, true, sig_b_bobby) into res;
  if res->>'status' <> 'ok' then
    raise exception 'T13 FAIL: status %', res;
  end if;
  execute 'reset role';
  select count(*) into n from public.usernames where signing_pubkey = pub_b;
  if n <> 1 then
    raise exception 'T13 FAIL: debe quedar un solo username (n=%)', n;
  end if;

  -- ===== T14 · El nombre liberado ya no se resuelve =====
  select count(*) into n from public.username_resolve('bobito');
  if n <> 0 then
    raise exception 'T14 FAIL: el nombre liberado aún resuelve';
  end if;

  -- ===== T15 · Cooldown: nadie puede reclamar el nombre liberado =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('bobito', card_b, true, sig_b_bobito) into res;
  execute 'reset role';
  if res->>'status' <> 'username_unavailable' then
    raise exception 'T15 FAIL: cooldown no aplicado (%)', res;
  end if;

  -- ===== T16 · Segundo cambio permitido =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  perform set_config('role', 'authenticated', true);
  select public.username_publish('bobby2', card_b, true, sig_b_bobby2) into res;
  if res->>'status' <> 'ok' then
    raise exception 'T16 FAIL: status %', res;
  end if;

  -- ===== T17 · Tercer cambio bloqueado (límite 2 / 30 días) =====
  select public.username_publish('bobby3', card_b, true, sig_b_bobby3) into res;
  if res->>'status' <> 'too_many_changes' then
    raise exception 'T17 FAIL: status %', res;
  end if;

  -- ===== T18 · Liberar el username =====
  select public.username_release('bobby2', sig_b_rel_bobby2) into res;
  execute 'reset role';
  if res->>'status' <> 'ok' then
    raise exception 'T18 FAIL: status %', res;
  end if;
  select count(*) into n from public.usernames where signing_pubkey = pub_b;
  if n <> 0 then
    raise exception 'T18 FAIL: la identidad sigue con username';
  end if;

  -- ===== T19 · RLS: `authenticated` NO puede listar `usernames` =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  begin
    execute 'select count(*) from public.usernames';
    raise exception 'T19 FAIL: authenticated pudo leer usernames';
  exception
    when insufficient_privilege then null; -- esperado
  end;

  -- ===== T20 · `anon` NO puede ejecutar las RPC =====
  perform set_config('role', 'anon', true);
  begin
    perform public.username_publish('otro', card_a, true, sig_a_yersey);
    raise exception 'T20 FAIL: anon pudo ejecutar username_publish';
  exception
    when insufficient_privilege then null; -- esperado
  end;
  execute 'reset role';

  -- ===== T21 · Rate limit (ventana fija) =====
  select public.username_rate_take('u:qbola-test', 2, 3600) into v_ok;
  if not v_ok then
    raise exception 'T21 FAIL: el primer intento debe pasar';
  end if;
  select public.username_rate_take('u:qbola-test', 2, 3600) into v_ok;
  if not v_ok then
    raise exception 'T21 FAIL: el segundo intento debe pasar';
  end if;
  select public.username_rate_take('u:qbola-test', 2, 3600) into v_ok;
  if v_ok then
    raise exception 'T21 FAIL: el tercer intento debe bloquearse';
  end if;

  -- ===== Normalización (unitario de la función) =====
  v_txt := public.qbola_username_normalize('  @YerSey  ');
  if v_txt <> 'yersey' then
    raise exception 'NORM FAIL: %', v_txt;
  end if;

  -- ===== Limpieza de los datos de prueba =====
  delete from public.usernames where signing_pubkey in (pub_a, pub_b);
  delete from public.username_releases where signing_pubkey in (pub_a, pub_b);
  delete from public.username_lookup_rate where key = 'u:qbola-test';
  delete from public.devices where device_id in (dev_a1, dev_b1);
end $$;
