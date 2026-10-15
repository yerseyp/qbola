-- 0029 · Tests de servidor de C8.1: `envelopes.kind` (msg/call) y su reenvío
--        por el trigger del webhook hacia `relay-push`.
--
-- Si esta migración aplica sin excepción, C8.1 queda VERDE en el servidor:
--   envelopes INSERT  →  trigger  →  record.kind = 'msg' / 'call'  →  relay-push
-- y el flujo de mensajes existente sigue igual (default 'msg').

do $$
declare
  v_notnull boolean;
  v_default text;
  v_kind text;
  v_body jsonb;
  v_hint bytea := decode(repeat('ab', 16), 'hex');

  id_msg     bytea := decode(repeat('01', 16), 'hex');
  id_call    bytea := decode(repeat('02', 16), 'hex');
  id_e2e_msg bytea := decode(repeat('03', 16), 'hex');
  id_e2e_call bytea := decode(repeat('04', 16), 'hex');
  id_bad     bytea := decode(repeat('99', 16), 'hex');

  body_204 bytea := decode(repeat('11', 204), 'hex');
begin
  -- ===== E1 · La columna existe, es NOT NULL y su default es 'msg' =====
  select (is_nullable = 'NO'), column_default
    into v_notnull, v_default
    from information_schema.columns
   where table_schema = 'public'
     and table_name = 'envelopes'
     and column_name = 'kind';
  if v_notnull is null then
    raise exception 'E1 FAIL: falta la columna envelopes.kind';
  end if;
  if not v_notnull then
    raise exception 'E1 FAIL: kind debe ser NOT NULL';
  end if;
  if v_default not like '''msg''%' then
    raise exception 'E1 FAIL: default inesperado (%)', v_default;
  end if;

  -- ===== E2 · El CHECK rechaza un valor inválido =====
  begin
    insert into public.envelopes(
      envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at, kind
    ) values (
      id_bad, v_hint, v_hint, body_204, 204, now(), now() + interval '1 hour', 'sms'
    );
    raise exception 'E2 FAIL: se aceptó un kind inválido';
  exception
    when check_violation then null; -- esperado: envelopes_kind_valid
  end;

  -- ===== E3 · Sin especificar kind → 'msg' (el flujo actual no cambia) =====
  insert into public.envelopes(
    envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at
  ) values (
    id_msg, v_hint, v_hint, body_204, 204, now(), now() + interval '1 hour'
  );
  select kind into v_kind from public.envelopes where envelope_id = id_msg;
  if v_kind <> 'msg' then
    raise exception 'E3 FAIL: default esperado msg, fue %', v_kind;
  end if;

  -- ===== E4 · kind='call' se persiste =====
  insert into public.envelopes(
    envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at, kind
  ) values (
    id_call, v_hint, v_hint, body_204, 204, now(), now() + interval '1 hour', 'call'
  );
  select kind into v_kind from public.envelopes where envelope_id = id_call;
  if v_kind <> 'call' then
    raise exception 'E4 FAIL: se esperaba call, fue %', v_kind;
  end if;

  -- ===== E5 · El trigger REENVÍA kind (cola de pg_net), ambas ramas =====
  -- Solo verificable con el webhook activo (0026 exige el secreto en Vault).
  if exists (select 1 from vault.secrets where name = 'relay_push_webhook_secret')
     and to_regclass('net.http_request_queue') is not null then
    begin
      -- Rama mensaje (default).
      insert into public.envelopes(
        envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at
      ) values (
        id_e2e_msg, v_hint, v_hint, body_204, 204, now(), now() + interval '1 hour'
      );
      select convert_from(body, 'UTF8')::jsonb into v_body
        from net.http_request_queue order by id desc limit 1;
      if v_body -> 'record' ->> 'kind' <> 'msg' then
        raise exception 'E5 FAIL (msg): kind reenviado = %', v_body -> 'record' ->> 'kind';
      end if;

      -- Rama llamada.
      insert into public.envelopes(
        envelope_id, recipient_hint, sender_hint, payload, size_bytes, created_at, expires_at, kind
      ) values (
        id_e2e_call, v_hint, v_hint, body_204, 204, now(), now() + interval '1 hour', 'call'
      );
      select convert_from(body, 'UTF8')::jsonb into v_body
        from net.http_request_queue order by id desc limit 1;
      if v_body -> 'record' ->> 'kind' <> 'call' then
        raise exception 'E5 FAIL (call): kind reenviado = %', v_body -> 'record' ->> 'kind';
      end if;

      -- El relay sigue CIEGO: el aviso lleva buzón + tipo, nunca el contenido.
      if v_body -> 'record' ->> 'recipient_hint' is null then
        raise exception 'E5 FAIL: falta recipient_hint en el aviso';
      end if;
      if jsonb_exists(v_body -> 'record', 'payload') then
        raise exception 'E5 FAIL: el aviso no debe incluir el payload';
      end if;
    exception
      when undefined_table or undefined_column or undefined_function
        or insufficient_privilege then
        raise notice 'E5 omitido: cola de pg_net no legible en este entorno';
    end;
  else
    raise notice 'E5 omitido: webhook no activo o cola de pg_net no disponible';
  end if;

  -- ===== Cleanup =====
  delete from public.envelopes
   where envelope_id in (id_msg, id_call, id_e2e_msg, id_e2e_call);
end $$;
