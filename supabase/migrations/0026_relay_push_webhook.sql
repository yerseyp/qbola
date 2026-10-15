-- 0026 · Aviso push (FCM) al insertar un sobre: dispara la Edge Function
--        `relay-push` con `pg_net`.
--
-- Por qué existe: con la app cerrada no hay proceso consultando el buzón, así
-- que el mensaje se queda ahí sin que nadie se entere. Este trigger avisa al
-- relay para que envíe un push **ciego** al dispositivo. Reemplaza al
-- "Database Webhook" del Dashboard (que ya no se muestra en la UI actual) por la
-- misma mecánica: trigger + `pg_net`.
--
-- Seguridad: NO usa `service_role`. Lee un secreto propio
-- (`relay_push_webhook_secret`) de **Vault** y lo manda como
-- `Authorization: Bearer …`. La Edge Function `relay-push` valida ese mismo
-- secreto (que vive en sus secretos como `RELAY_PUSH_WEBHOOK_SECRET`). Si el
-- secreto se compromete, no expone una credencial administrativa de Supabase
-- (`SUPABASE_SERVICE_ROLE_KEY`, que `relay-push` sigue usando para leer
-- `devices`, queda intacto).
--
-- Requisitos: extensión `pg_net` habilitada y `supabase_vault` (por defecto).
-- El secreto debe **existir en Vault antes** de crear el trigger: si falta, esta
-- migración falla a propósito y no crea nada (no se deja el webhook a medias).

-- 1) Guarda: comprobar que el secreto existe (no se crea acá a propósito; su
--    valor se carga aparte y nunca se versiona).
do $$
begin
  if not exists (
    select 1 from vault.secrets where name = 'relay_push_webhook_secret'
  ) then
    raise exception
      'Falta el secreto relay_push_webhook_secret en Vault. Crearlo antes de aplicar esta migracion.';
  end if;
end
$$;

-- 2) Función de trigger: lee el secreto de Vault y hace el POST con pg_net.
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
      -- Solo el buzón destino: ni el contenido cifrado ni el remitente.
      'record', jsonb_build_object(
        'recipient_hint', to_jsonb(new) -> 'recipient_hint'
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
  'AFTER INSERT en public.envelopes: avisa a la Edge Function relay-push (push ciego FCM).';

-- 3) Trigger (idempotente al reaplicar).
drop trigger if exists relay_push_on_envelope on public.envelopes;
create trigger relay_push_on_envelope
  after insert on public.envelopes
  for each row
  execute function public.relay_push_notify();

-- 4) Privilegio de lectura para la Edge Function.
--    `relay-push` lee los tokens de `devices` con `service_role`; sin este GRANT
--    PostgREST responde `42501 permission denied for table devices`.
grant select on public.devices to service_role;
