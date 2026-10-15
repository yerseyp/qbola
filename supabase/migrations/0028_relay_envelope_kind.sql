-- 0028 · Tipo de sobre: mensaje (`msg`) vs llamada (`call`) — C8.1.
--
-- Por qué existe: hoy TODO sobre viaja por `envelopes` y el aviso push es
-- genérico ("Tenés un mensaje nuevo"). Para que la app pueda despertar y mostrar
-- una **llamada entrante** con la app cerrada (C8.3), el servidor necesita saber
-- si el sobre es un mensaje o señalización de llamada. Esta migración añade esa
-- etiqueta y hace que el trigger del webhook la reenvíe a `relay-push`.
--
-- Alcance C8.1 (deliberadamente mínimo):
--   * `envelopes.kind` con default `'msg'`: los sobres actuales y el flujo de
--     mensajes siguen **exactamente igual** (todo lo que no diga otra cosa es
--     `'msg'`);
--   * el trigger reenvía `kind` junto al buzón destino.
--
-- NO se toca el cliente: todavía nadie inserta `'call'` (eso llega en C8.2). El
-- relay sigue siendo **ciego**: `kind` es metadata de enrutamiento, no contenido
-- — el aviso nunca incluye el payload cifrado ni el remitente.

-- S1 · Columna de tipo. Default 'msg' para no cambiar el comportamiento actual.
alter table public.envelopes
  add column if not exists kind text not null default 'msg';

alter table public.envelopes
  drop constraint if exists envelopes_kind_valid;
alter table public.envelopes
  add constraint envelopes_kind_valid check (kind in ('msg', 'call'));

comment on column public.envelopes.kind is
  'Tipo de sobre: ''msg'' (mensaje) o ''call'' (señalización de llamada). Default ''msg''.';

-- S2 · Trigger del webhook: reenviar también el tipo (antes solo el buzón).
--      Mismo secreto y misma mecánica que 0026; solo cambia el `record`.
create or replace function public.relay_push_notify()
returns trigger
language plpgsql
security definer
set search_path = public, net
as $$
declare
  secret text;
begin
  select decrypted_secret
    into secret
    from vault.decrypted_secrets
   where name = 'relay_push_webhook_secret'
   limit 1;

  -- Sin secreto no se avisa; el sobre igual queda en el buzón (la app lo verá
  -- al abrirse). Nunca se rompe el INSERT por un problema de aviso.
  if secret is null then
    return new;
  end if;

  perform net.http_post(
    url := 'https://fuwxnprnfwhwkewbffov.supabase.co/functions/v1/relay-push',
    body := jsonb_build_object(
      'type', 'INSERT',
      'table', 'envelopes',
      'schema', 'public',
      -- Solo buzón destino + tipo: ni el contenido cifrado ni el remitente.
      'record', jsonb_build_object(
        'recipient_hint', to_jsonb(new) -> 'recipient_hint',
        'kind', to_jsonb(new) -> 'kind'
      )
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || secret
    ),
    timeout_milliseconds := 5000
  );

  return new;
end;
$$;

comment on function public.relay_push_notify() is
  'AFTER INSERT en public.envelopes: avisa a relay-push (buzón + kind). Push ciego.';
