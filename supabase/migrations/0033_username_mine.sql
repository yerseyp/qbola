-- 0033 · `username_mine()`: que cada identidad pueda leer SU propio @username.
--
-- La tabla `usernames` tiene RLS y NO tiene políticas: nadie puede listarla ni
-- consultarla directamente. Sin esta RPC, tras reinstalar la app el usuario no
-- podría saber cuál es su propio @username (la identidad sobrevive, el dato
-- local no).
--
-- Devuelve **solo la fila propia**, localizada por la identidad enrolada de la
-- sesión (`devices.signing_pubkey`). No permite ver la de nadie más.

create or replace function public.username_mine()
returns table (
  username     text,
  discoverable boolean,
  created_at   timestamptz,
  updated_at   timestamptz
)
language sql
security definer
set search_path = public
as $$
  select u.username, u.discoverable, u.created_at, u.updated_at
    from public.usernames u
    join public.devices d on d.signing_pubkey = u.signing_pubkey
   where d.auth_user_id = auth.uid();
$$;

comment on function public.username_mine() is
  'Devuelve el @username de la identidad enrolada de la sesión (nunca el de otro).';

revoke all on function public.username_mine() from public;
revoke all on function public.username_mine() from anon;
grant execute on function public.username_mine() to authenticated;
