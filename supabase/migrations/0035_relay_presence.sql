-- 0035 · Presencia por relay (en línea / última vez).
--
-- Objetivo: que un contacto pueda saber si el otro está **en línea**, respetando
-- el ajuste «Estado en línea» (Todos / Solo mis contactos / Nadie).
--
-- Principios:
--   · El relay NO guarda contenido ni la lista de contactos: solo un **latido**
--     por dispositivo (`last_seen_at`) y la **visibilidad** declarada por su
--     dueño (`online_visibility`).
--   · La consulta es por `hint` (16 B). El llamante solo puede preguntar por
--     hints que ya conoce de antemano (los de sus contactos), así que el relay
--     **no descubre** contactos nuevos. Sí observa qué hint consulta cada
--     sesión: metadato asumido y documentado (ver `docs/presence.md`).
--   · `nobody` ⇒ no se publica latido ni se responde: indistinguible de
--     "sin datos".
--   · No se toca el protocolo E2E, el cifrado ni `envelopes`.

-- ---------------------------------------------------------------------------
-- S1 · Columnas de presencia en `devices`
-- ---------------------------------------------------------------------------

alter table public.devices
  add column if not exists last_seen_at timestamptz;

alter table public.devices
  add column if not exists online_visibility text not null default 'contacts';

alter table public.devices
  drop constraint if exists devices_online_visibility_chk;
alter table public.devices
  add constraint devices_online_visibility_chk
  check (online_visibility in ('everyone', 'contacts', 'nobody'));

comment on column public.devices.last_seen_at is
  'Último latido del dispositivo (presencia). NULL = nunca o no publicado.';
comment on column public.devices.online_visibility is
  'Quién puede ver mi presencia: everyone | contacts | nobody.';

-- ---------------------------------------------------------------------------
-- S2 · Latido: el propio dispositivo publica (o retira) su presencia
-- ---------------------------------------------------------------------------

create or replace function public.presence_ping(p_visibility text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_vis text;
begin
  if v_uid is null then
    return;
  end if;

  v_vis := case
             when p_visibility in ('everyone', 'contacts', 'nobody')
               then p_visibility
             else null
           end;

  update public.devices
     set last_seen_at = case when v_vis = 'nobody' then null else now() end,
         online_visibility = coalesce(v_vis, online_visibility)
   where auth_user_id = v_uid;
end $$;

revoke all on function public.presence_ping(text) from public;
revoke all on function public.presence_ping(text) from anon;
grant execute on function public.presence_ping(text) to authenticated;

-- ---------------------------------------------------------------------------
-- S3 · Consulta: presencia de un hint concreto (solo dispositivos enrolados)
-- ---------------------------------------------------------------------------

-- Devuelve, como mucho, una fila:
--   shares  = el dueño publica su presencia (visibilidad ≠ 'nobody')
--   seen_at = último latido, o `null` si no la publica
create or replace function public.presence_of(p_hint bytea)
returns table (shares boolean, seen_at timestamptz)
language sql
security definer
set search_path = public
as $$
  select
    (d.online_visibility <> 'nobody') as shares,
    case
      when d.online_visibility <> 'nobody' then d.last_seen_at
      else null
    end as seen_at
    from public.devices d
   where d.recipient_hint = p_hint
     and exists (
       select 1 from public.devices me where me.auth_user_id = auth.uid()
     )
   limit 1;
$$;

revoke all on function public.presence_of(bytea) from public;
revoke all on function public.presence_of(bytea) from anon;
grant execute on function public.presence_of(bytea) to authenticated;
