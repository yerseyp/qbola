-- 0050 · Presencia en lote (una sola consulta para todos mis contactos).
--
-- Objetivo: ahorrar **datos móviles** (Cuba). Antes, el cliente preguntaba la
-- presencia con una RPC `presence_of` **por contacto** en cada ciclo: con 20
-- contactos eran 20 peticiones HTTPS cada 45 s. Aquí se añade una consulta que
-- devuelve la presencia de **todos** los hints conocidos en **una** llamada.
--
-- No cambia ninguna garantía de la 0035:
--   · sigue siendo `security definer` y solo responde a sesiones enroladas;
--   · el llamante solo puede preguntar por hints que ya conoce (sus contactos),
--     así que el relay **no descubre** contactos nuevos;
--   · `nobody` sigue siendo indistinguible de "sin datos".
--
-- `presence_of` (una sola) se mantiene para no romper a ningún llamante.

create or replace function public.presence_of_many(p_hints bytea[])
returns table (hint bytea, shares boolean, seen_at timestamptz)
language sql
security definer
set search_path = public
as $$
  select
    d.recipient_hint as hint,
    (d.online_visibility <> 'nobody') as shares,
    case
      when d.online_visibility <> 'nobody' then d.last_seen_at
      else null
    end as seen_at
    from public.devices d
   where d.recipient_hint = any (p_hints)
     and exists (
       select 1 from public.devices me where me.auth_user_id = auth.uid()
     );
$$;

revoke all on function public.presence_of_many(bytea[]) from public;
revoke all on function public.presence_of_many(bytea[]) from anon;
grant execute on function public.presence_of_many(bytea[]) to authenticated;
