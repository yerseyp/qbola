-- 0036 · Diagnóstico TEMPORAL de la política de Storage (se revierte en 0037).
--
-- Escribe el resultado en una fila de `devices` claramente marcada para poder
-- leerla por REST y luego borrarla. No toca datos reales.

do $$
declare
  v_case  text;
  v_match boolean;
  v_hint  text;
begin
  -- 1) ¿Qué forma devuelve encode(...,'hex')? (minúsculas o mayúsculas)
  select encode('\x1f94c34213c46d0fcb90315c30e995e2'::bytea, 'hex')
    into v_case;

  -- 2) La expresión LITERAL de la política, evaluada como superusuario.
  select (string_to_array(o.name, '/'))[1] = (
           select encode(d.recipient_hint, 'hex')
             from public.devices d
            where d.auth_user_id = 'ccfe81b5-a71a-45a3-8722-d3b3a70d02c8'::uuid
         )
    into v_match
    from storage.objects o
   where o.bucket_id = 'qbola-files'
     and o.name = '1f94c34213c46d0fcb90315c30e995e2/4caa4d3b280d5c83d47ef422505cea8d';

  -- 3) ¿Qué hints tiene ese auth_user_id (por si hubiera más de una fila)?
  select coalesce(string_agg(encode(d.recipient_hint, 'hex'), ','), 'NINGUNO')
    into v_hint
    from public.devices d
   where d.auth_user_id = 'ccfe81b5-a71a-45a3-8722-d3b3a70d02c8'::uuid;

  insert into public.devices(
    device_id, recipient_hint, signing_pubkey, auth_user_id, push_token
  ) values (
    'QBOLADIAG00000000000000001',
    '\x00000000000000000000000000000000'::bytea,
    '\x0000000000000000000000000000000000000000000000000000000000000000'::bytea,
    '00000000-0000-4000-8000-0000000000d1'::uuid,
    'encode_hex=' || v_case
      || ' | policy_match=' || coalesce(v_match::text, 'NULL')
      || ' | hint_rows=' || v_hint
  )
  on conflict (device_id) do update set push_token = excluded.push_token;
end $$;
