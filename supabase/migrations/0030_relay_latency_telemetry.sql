-- 0030 · Telemetría de latencia de mensajes (C8.6 · medición desde Cuba).
--
-- Objetivo: poder descomponer, por sobre, los tres saltos de un mensaje sin
-- tocar ninguna app:
--   · salir del emisor  : relay_received_at − sender_created_at
--   · bajar al receptor : acked_at − relay_received_at
--   · total             : acked_at − sender_created_at
--
-- Cómo: sellar los tiempos en el SERVIDOR con dos triggers sobre `envelopes`
-- (depósito y ack), que son justo los dos momentos que ya ocurren ahí. Así
-- ningún reloj de dispositivo influye, salvo el `created_at` que compone el
-- emisor y que ya viajaba en el sobre.
--
-- Es puramente aditivo: no cambia el protocolo ni el comportamiento del relay.

-- 1) Marca de llegada al relay. `created_at` lo pone el cliente (hora de
--    composición del emisor); `received_at` es del servidor y hasta ahora no
--    existía. Se rellena solo, así que las filas nuevas no requieren cambios en
--    el INSERT del cliente.
alter table public.envelopes
  add column if not exists received_at timestamptz not null default now();

-- 2) Registro de telemetría. Una fila por sobre depositado; se completa al ack.
--    Sin acceso de cliente: la escriben los triggers (security definer) y la
--    lee `service_role` para el análisis.
create table if not exists public.relay_telemetry (
  envelope_id       bytea primary key,
  recipient_hint    bytea not null,
  sender_hint       bytea not null,
  sender_created_at timestamptz not null,
  relay_received_at timestamptz not null,
  acked_at          timestamptz,
  constraint rt_env_len check (octet_length(envelope_id) = 16),
  constraint rt_rh_len  check (octet_length(recipient_hint) = 16),
  constraint rt_sh_len  check (octet_length(sender_hint) = 16)
);
create index if not exists relay_telemetry_received_idx
  on public.relay_telemetry (relay_received_at);
create index if not exists relay_telemetry_hints_idx
  on public.relay_telemetry (recipient_hint, sender_hint);

comment on table public.relay_telemetry is
  'Sellos de tiempo por sobre para medir latencia (depósito y ack). Solo lectura service_role.';

alter table public.relay_telemetry enable row level security;
revoke all on public.relay_telemetry from anon, authenticated;
grant select on public.relay_telemetry to service_role;

-- 3) Al depositar: registra el sobre y sella su llegada al relay.
create or replace function public.relay_telemetry_on_deposit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.relay_telemetry (
    envelope_id, recipient_hint, sender_hint, sender_created_at, relay_received_at
  ) values (
    new.envelope_id, new.recipient_hint, new.sender_hint, new.created_at, new.received_at
  )
  on conflict (envelope_id) do nothing;
  return new;
end;
$$;

comment on function public.relay_telemetry_on_deposit() is
  'AFTER INSERT en public.envelopes: sella la llegada del sobre al relay.';

drop trigger if exists relay_telemetry_on_deposit_trigger on public.envelopes;
create trigger relay_telemetry_on_deposit_trigger
  after insert on public.envelopes
  for each row
  execute function public.relay_telemetry_on_deposit();

-- 4) Al acusar recibo (ACK = DELETE): sella cuándo lo recogió el destinatario.
create or replace function public.relay_telemetry_on_ack()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.relay_telemetry
     set acked_at = now()
   where envelope_id = old.envelope_id
     and acked_at is null;
  return old;
end;
$$;

comment on function public.relay_telemetry_on_ack() is
  'BEFORE DELETE en public.envelopes: sella el ack (recogida por el destinatario).';

drop trigger if exists relay_telemetry_on_ack_trigger on public.envelopes;
create trigger relay_telemetry_on_ack_trigger
  before delete on public.envelopes
  for each row
  execute function public.relay_telemetry_on_ack();
