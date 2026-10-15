-- 0027 · Re-enrolamiento: re-vincular el dispositivo a la sesión anónima actual.
--
-- BUG (pre-existente, detectado al probar la recepción en emulador):
--   `relay_register_commit` (0011) devolvía `already_registered` cuando el mismo
--   `device_id` + `signing_pubkey` volvían a enrolarse, **sin actualizar
--   `auth_user_id`**.
--
--   El relay autentica el buzón por `auth.uid()` (RLS de `envelopes` y
--   `devices_select_own`). Si el dispositivo pierde su sesión anónima (p. ej. el
--   usuario anónimo se limpia o el JWT no se puede recuperar), el cliente crea
--   una sesión NUEVA con otro `auth.uid()` y re-enrola con el MISMO `device_id`.
--   La RPC respondía `already_registered` dejando la fila con el uid viejo: el
--   dispositivo quedaba **huérfano** y su buzón se volvía invisible para él.
--   Síntoma: no llegan mensajes ni señalización de llamadas.
--
-- FIX: si el dispositivo ya existe con la MISMA clave pública, la fila se
-- re-vincula a la sesión actual. Es seguro: la firma Ed25519 sobre el mensaje
-- canónico (que incluye el uid actual) ya prueba que quien re-enrola posee la
-- clave privada de la identidad. No se reemplaza ninguna clave.
--
-- Nota de unicidad: `auth_user_id` es UNIQUE, así que si la sesión actual ya
-- tiene OTRA fila de dispositivo distinta, no se re-vincula (se devuelve
-- `session_already_registered`), preservando la invariante.

create or replace function public.relay_register_commit(
  p_challenge_id uuid,
  p_signature    bytea
) returns jsonb
language plpgsql
security definer
set search_path = public, pgsodium
as $$
declare
  v_uid uuid := auth.uid();
  ch    public.relay_challenges;
  dev   public.devices;
  v_msg bytea;
begin
  if v_uid is null then
    raise exception 'NO_SESSION';
  end if;
  if p_signature is null or octet_length(p_signature) <> 64 then
    return jsonb_build_object('status', 'signature_invalid');
  end if;

  select * into ch from public.relay_challenges
   where challenge_id = p_challenge_id
   for update;
  if not found then
    return jsonb_build_object('status', 'challenge_invalid');
  end if;
  if ch.consumed_at is not null then
    return jsonb_build_object('status', 'challenge_reused');
  end if;
  if ch.auth_user_id <> v_uid then
    return jsonb_build_object('status', 'session_mismatch');
  end if;
  if ch.expires_at <= now() then
    update public.relay_challenges set consumed_at = now()
      where challenge_id = p_challenge_id;
    return jsonb_build_object('status', 'challenge_expired');
  end if;

  -- Mensaje canónico: "qbl1-relay-reg|v1|" ‖ nonce ‖ "|" ‖ deviceId ‖ "|" ‖ uid
  v_msg := convert_to('qbl1-relay-reg|v1|', 'UTF8') || ch.nonce
           || convert_to('|' || ch.device_id || '|' || ch.auth_user_id::text, 'UTF8');

  if not pgsodium.crypto_sign_verify_detached(
       p_signature, v_msg, ch.signing_pubkey
     ) then
    return jsonb_build_object('status', 'signature_invalid');
  end if;

  -- Idempotencia / conflictos (sin reemplazo silencioso de clave).
  select * into dev from public.devices where device_id = ch.device_id;
  if found then
    if dev.signing_pubkey <> ch.signing_pubkey then
      return jsonb_build_object('status', 'device_key_conflict');
    end if;
    -- Mismo dispositivo (misma clave): re-vincula a la sesión actual.
    if dev.auth_user_id <> v_uid then
      if exists (
        select 1 from public.devices
        where auth_user_id = v_uid and device_id <> ch.device_id
      ) then
        return jsonb_build_object('status', 'session_already_registered');
      end if;
      update public.devices
         set auth_user_id = v_uid
       where device_id = ch.device_id;
    end if;
    update public.relay_challenges set consumed_at = now()
      where challenge_id = p_challenge_id;
    return jsonb_build_object('status', 'already_registered');
  end if;

  if exists (select 1 from public.devices where auth_user_id = v_uid) then
    return jsonb_build_object('status', 'session_already_registered');
  end if;

  insert into public.devices(device_id, recipient_hint, signing_pubkey, auth_user_id)
  values (ch.device_id, ch.recipient_hint, ch.signing_pubkey, v_uid);

  update public.relay_challenges set consumed_at = now()
    where challenge_id = p_challenge_id;
  return jsonb_build_object('status', 'registered');
end $$;
