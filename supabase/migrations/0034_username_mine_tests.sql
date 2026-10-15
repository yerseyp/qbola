-- 0034 · Tests de `username_mine()` (0033): cada identidad ve SOLO la suya.
--
-- Usa los mismos vectores que 0032 (identidades de prueba de T4). Limpia al final.

do $$
declare
  uid_a1 uuid := '11111111-1111-1111-1111-111111111111';
  uid_b1 uuid := '22222222-2222-2222-2222-222222222222';
  uid_x  uuid := '33333333-3333-3333-3333-333333333333'; -- sin dispositivo

  pub_a  bytea := decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex');
  pub_b  bytea := decode('11693cad59d69e824ece30c101bca84b0ea7218fc418db10763af2544a5f0e1d', 'hex');
  hint_a bytea := decode('135480b9ba468983de5fdd7bed22c885', 'hex');
  hint_b bytea := decode('145ea0ed62b9f963d60cb6703d6693ca', 'hex');

  card_a bytea := decode('01b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b6967f12dcd8f7f5b5f9eb47138bb33581b2f01730a90191b6495be4da3a35e4605616c69636541557066bd209ed12459851b3c396e79e2f8e5f64802d5a51f631c123be0c9424ed51e7e436630932ec3927a728ed846eb1c48db5aed18a71649b32a81646c0c', 'hex');

  dev_a1 text := 'M6GT38D1M6GT38D1M6GT38D1M4';
  dev_b1 text := 'P6RV3CDHP6RV3CDHP6RV3CDHP4';

  sig_a_yersey     bytea := decode('3e93a574f4345c909d6afdb1b8a8f25ea9808db580480af87475fe56d89eba18a31740fb171ff8c308eb6158643fabed38f4a133b7103f3a17ba58c3f1e20008', 'hex');
  sig_a_rel_yersey bytea := decode('94303f450eccad95b763fee369c24a2a547a83fc31c6fcb91ff81da81109d007b96724efa54f5ae757ae42522b87ee16e76183e1f32bda50968e84b1b9f3fe01', 'hex');

  res        jsonb;
  n          int;
  v_username text;
  v_disc     boolean;
begin
  -- ===== Preparación =====
  delete from public.devices where auth_user_id in (uid_a1, uid_b1)
     or device_id in (dev_a1, dev_b1);
  insert into public.devices(device_id, recipient_hint, signing_pubkey, auth_user_id)
  values (dev_a1, hint_a, pub_a, uid_a1),
         (dev_b1, hint_b, pub_b, uid_b1);

  -- ===== M1 · Sin username ⇒ cero filas =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  perform set_config('role', 'authenticated', true);
  select count(*) into n from public.username_mine();
  if n <> 0 then
    raise exception 'M1 FAIL: sin username no debe haber filas (n=%)', n;
  end if;

  -- ===== M2 · Tras publicar, `username_mine` devuelve SOLO la propia =====
  select public.username_publish('yersey', card_a, true, sig_a_yersey) into res;
  if res->>'status' <> 'ok' then
    raise exception 'M2 FAIL: publish %', res;
  end if;
  select count(*), max(username), bool_or(discoverable)
    into n, v_username, v_disc
    from public.username_mine();
  if n <> 1 or v_username <> 'yersey' or v_disc is not true then
    raise exception 'M2 FAIL: n=% user=% disc=%', n, v_username, v_disc;
  end if;

  -- ===== M3 · Otra identidad (con dispositivo y sin username) no ve nada =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_b1)::text, true);
  select count(*) into n from public.username_mine();
  if n <> 0 then
    raise exception 'M3 FAIL: otra identidad vio % fila(s)', n;
  end if;

  -- ===== M4 · Sesión sin dispositivo enrolado ⇒ cero filas =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_x)::text, true);
  select count(*) into n from public.username_mine();
  if n <> 0 then
    raise exception 'M4 FAIL: sesión sin dispositivo vio % fila(s)', n;
  end if;

  -- ===== M5 · Tras liberar, ya no hay fila propia =====
  perform set_config('request.jwt.claims', json_build_object('sub', uid_a1)::text, true);
  select public.username_release('yersey', sig_a_rel_yersey) into res;
  if res->>'status' <> 'ok' then
    raise exception 'M5 FAIL: release %', res;
  end if;
  select count(*) into n from public.username_mine();
  if n <> 0 then
    raise exception 'M5 FAIL: tras liberar quedan % fila(s)', n;
  end if;

  -- ===== M6 · `anon` no puede ejecutar la RPC =====
  perform set_config('role', 'anon', true);
  begin
    perform public.username_mine();
    raise exception 'M6 FAIL: anon pudo ejecutar username_mine';
  exception
    when insufficient_privilege then null; -- esperado
  end;
  execute 'reset role';

  -- ===== Limpieza =====
  delete from public.usernames where signing_pubkey in (pub_a, pub_b);
  delete from public.username_releases where signing_pubkey in (pub_a, pub_b);
  delete from public.devices where device_id in (dev_a1, dev_b1);
end $$;
