-- P2.2 Paso 3.3 · T4: alta de dispositivo con challenge + firma Ed25519.
-- Autorización DENTRO de la función (RPC SECURITY DEFINER). Sin service_role,
-- sin Edge Function (pgsodium habilitado). El cliente NO aporta valores de
-- confianza: recipient_hint se DERIVA de la clave; identity_id se elimina.

create extension if not exists pgsodium;

-- 1) devices: se elimina identity_id (no derivable sin un codec Base32 en SQL y
--    no necesario: la identidad queda anclada por signing_pubkey + recipient_hint).
alter table public.devices drop column if exists identity_id;

-- 2) relay_challenges: nonces de un solo uso. RLS sin políticas → solo el owner
--    (las RPC SECURITY DEFINER); ningún cliente la toca.
create table if not exists public.relay_challenges (
  challenge_id   uuid primary key default gen_random_uuid(),
  auth_user_id   uuid not null,
  device_id      text not null,
  signing_pubkey bytea not null,
  recipient_hint bytea not null,
  nonce          bytea not null,
  created_at     timestamptz not null default now(),
  expires_at     timestamptz not null,
  consumed_at    timestamptz,
  constraint ch_nonce_len check (octet_length(nonce) = 32),
  constraint ch_pub_len   check (octet_length(signing_pubkey) = 32)
);
create index if not exists relay_challenges_expires_idx on public.relay_challenges (expires_at);
alter table public.relay_challenges enable row level security;
revoke all on public.relay_challenges from anon, authenticated;

-- 3) Derivación del buzón desde la clave pública (BLAKE2b-256, dominio "qbl1-hint").
create or replace function public.qbl_recipient_hint(p_signing_pubkey bytea)
returns bytea
language sql
immutable
as $$
  select substring(
    pgsodium.crypto_generichash(
      convert_to('qbl1-hint', 'UTF8') || p_signing_pubkey, 32, null::bytea
    ),
    1, 16
  );
$$;
revoke all on function public.qbl_recipient_hint(bytea) from public, anon, authenticated;

-- 4) Alta, fase 1: crea el challenge ligado a auth.uid() y deriva el buzón.
create or replace function public.relay_register_challenge(
  p_device_id    text,
  p_signing_pubkey bytea
) returns jsonb
language plpgsql
security definer
set search_path = public, pgsodium
as $$
declare
  v_uid        uuid := auth.uid();
  v_nonce      bytea;
  v_id         uuid;
  v_expires    timestamptz := now() + interval '2 minutes';
begin
  if v_uid is null then
    raise exception 'NO_SESSION';
  end if;
  if p_signing_pubkey is null or octet_length(p_signing_pubkey) <> 32 then
    raise exception 'INVALID_PUBKEY';
  end if;
  if p_device_id is null or p_device_id !~ '^[0-9A-HJKMNP-TV-Z]{26}$' then
    raise exception 'INVALID_DEVICE_ID';
  end if;

  v_nonce := pgsodium.randombytes_buf(32);
  insert into public.relay_challenges(
    auth_user_id, device_id, signing_pubkey, recipient_hint, nonce, expires_at
  ) values (
    v_uid, p_device_id, p_signing_pubkey,
    public.qbl_recipient_hint(p_signing_pubkey), v_nonce, v_expires
  ) returning challenge_id into v_id;

  return jsonb_build_object(
    'challengeId', v_id,
    'nonce', encode(v_nonce, 'hex'),
    'expiresAt', v_expires
  );
end $$;

-- 5) Alta, fase 2: verifica Ed25519 y persiste (single-use, sin reemplazo silencioso).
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
    if dev.signing_pubkey = ch.signing_pubkey then
      update public.relay_challenges set consumed_at = now()
        where challenge_id = p_challenge_id;
      return jsonb_build_object('status', 'already_registered');
    end if;
    return jsonb_build_object('status', 'device_key_conflict');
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

-- Permisos: las RPC solo las llama un dispositivo autenticado.
revoke all on function public.relay_register_challenge(text, bytea) from public, anon;
revoke all on function public.relay_register_commit(uuid, bytea) from public, anon;
grant execute on function public.relay_register_challenge(text, bytea) to authenticated;
grant execute on function public.relay_register_commit(uuid, bytea) to authenticated;
