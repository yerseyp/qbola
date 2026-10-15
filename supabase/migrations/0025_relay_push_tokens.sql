-- 0025 · Push ciego (FCM) para avisar con la app cerrada.
--
-- El relay sigue siendo **ciego**: aquí solo se guarda el token de aviso del
-- dispositivo para poder decirle "tenés algo en el buzón" cuando entra un
-- sobre. Nunca se guarda ni se lee contenido, y el aviso es genérico.
--
-- Reparto:
--   - ESTA migración: columna del token + RPC con la que el propio dispositivo
--     lo registra (SECURITY DEFINER: `devices` es inmutable desde el cliente).
--   - Edge Function `relay-push`: la invoca un Database Webhook sobre INSERT en
--     `envelopes` y es quien habla con FCM (necesita la cuenta de servicio).

-- S1 · Token de aviso por dispositivo (por instalación, no por identidad).
alter table public.devices
  add column if not exists push_token text,
  add column if not exists push_token_at timestamptz;

comment on column public.devices.push_token is
  'Token de registro FCM del dispositivo; null = sin avisos push.';

-- S2 · Registro del token por el propio dispositivo.
--
-- Solo toca la fila del llamante (auth.uid()); no permite leer ni modificar
-- las de nadie más. Idempotente.
create or replace function public.relay_register_push_token(p_token text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_token is null or length(p_token) < 32 or length(p_token) > 4096 then
    raise exception 'token de aviso inválido';
  end if;
  update public.devices
     set push_token = p_token,
         push_token_at = now()
   where auth_user_id = auth.uid();
end;
$$;

-- El token es un dato sensible del dispositivo: solo el rol autenticado.
revoke all on function public.relay_register_push_token(text) from public;
revoke all on function public.relay_register_push_token(text) from anon;
grant execute on function public.relay_register_push_token(text) to authenticated;

-- S3 · Baja del token (al desactivar avisos o cerrar la sesión del relay).
create or replace function public.relay_forget_push_token()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.devices
     set push_token = null,
         push_token_at = null
   where auth_user_id = auth.uid();
end;
$$;

revoke all on function public.relay_forget_push_token() from public;
revoke all on function public.relay_forget_push_token() from anon;
grant execute on function public.relay_forget_push_token() to authenticated;
