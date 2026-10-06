-- P2.2 Paso 3.2 · Esquema + RLS del relay (Supabase).
-- Solo ciphertext. Sin política UPDATE (inmutabilidad). ACK = DELETE.
-- El alta de devices NO se hace por INSERT de cliente (solo service_role,
-- vía la Edge Function de T4 en el Paso 3.3).

-- S1 · devices: un registro por DISPOSITIVO enrolado (identity_id ≠ device_id).
create table if not exists public.devices (
  device_id      text primary key,
  identity_id    text not null,
  recipient_hint bytea not null,
  signing_pubkey bytea not null,
  auth_user_id   uuid not null unique,
  registered_at  timestamptz not null default now(),
  constraint devices_hint_len check (octet_length(recipient_hint) = 16),
  constraint devices_pub_len  check (octet_length(signing_pubkey) = 32),
  constraint devices_identity_len check (length(identity_id) > 0)
);
create index if not exists devices_hint_idx on public.devices (recipient_hint);
create index if not exists devices_identity_idx on public.devices (identity_id);

-- S2/S3 · envelopes: buzón store-and-forward. payload = bytes opacos (Envelope v1).
create table if not exists public.envelopes (
  envelope_id    bytea primary key,
  recipient_hint bytea not null,
  sender_hint    bytea not null,
  payload        bytea not null,
  size_bytes     integer not null,
  created_at     timestamptz not null,
  expires_at     timestamptz not null,
  constraint env_id_len check (octet_length(envelope_id) = 16),
  constraint env_rh_len check (octet_length(recipient_hint) = 16),
  constraint env_sh_len check (octet_length(sender_hint) = 16),
  constraint env_size   check (size_bytes = octet_length(payload)
                               and size_bytes between 204 and 65740),
  constraint env_ttl    check (expires_at > created_at)
);
create index if not exists envelopes_mailbox_idx on public.envelopes (recipient_hint, created_at);
create index if not exists envelopes_expires_idx on public.envelopes (expires_at);

-- Privilegios: RLS filtra filas; los GRANT habilitan el acceso a la tabla.
revoke all on public.devices   from anon;
revoke all on public.envelopes from anon;
grant select on public.devices to authenticated;
grant select, insert, delete on public.envelopes to authenticated;

-- RLS
alter table public.devices   enable row level security;
alter table public.envelopes enable row level security;

-- S6 · devices: cada dispositivo ve solo SU fila. Sin política de INSERT:
--      únicamente escribe service_role (Edge Function T4).
drop policy if exists devices_select_own on public.devices;
create policy devices_select_own on public.devices
  for select to authenticated using (auth_user_id = auth.uid());

-- S7 · envelopes: depósito autenticado, atado al PROPIO buzón (sender_hint =
--      hint de mi identidad) y con límites anti-abuso.
drop policy if exists envelopes_insert_authenticated on public.envelopes;
create policy envelopes_insert_authenticated on public.envelopes
  for insert to authenticated with check (
    sender_hint = (
      select d.recipient_hint from public.devices d where d.auth_user_id = auth.uid()
    )
    and created_at <= now() + interval '5 minutes'
    and expires_at > now()
    and expires_at <= created_at + interval '7 days'
  );

-- S7b · lectura: solo el buzón propio (cualquiera de MIS dispositivos).
drop policy if exists envelopes_select_own_mailbox on public.envelopes;
create policy envelopes_select_own_mailbox on public.envelopes
  for select to authenticated using (
    recipient_hint in (
      select d.recipient_hint from public.devices d where d.auth_user_id = auth.uid()
    )
  );

-- S7c · ack (borrado): solo el buzón propio.
drop policy if exists envelopes_delete_own_mailbox on public.envelopes;
create policy envelopes_delete_own_mailbox on public.envelopes
  for delete to authenticated using (
    recipient_hint in (
      select d.recipient_hint from public.devices d where d.auth_user_id = auth.uid()
    )
  );

-- S8 · NO se crea política UPDATE: los envelopes son inmutables.
