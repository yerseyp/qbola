-- 0039 · Diagnóstico TEMPORAL del 404 al firmar URLs de adjuntos.
--
-- Expone (solo para inspección manual) las filas de `storage.objects` del bucket
-- `qbola-files` con su `owner`, para cruzar el emisor real del objeto con la
-- política RLS `qbola_files_select`. Se elimina en la migración 0040.

create or replace function public._qbola_diag_objects(p_prefix text default null)
returns table (
  name text,
  owner uuid,
  bucket_id text,
  created_at timestamptz
)
language sql
security definer
set search_path = storage, public
as $$
  select o.name, o.owner, o.bucket_id, o.created_at
  from storage.objects o
  where o.bucket_id = 'qbola-files'
    and (p_prefix is null or o.name like p_prefix || '%')
  order by o.created_at desc
  limit 100;
$$;

revoke all on function public._qbola_diag_objects(text) from public, anon, authenticated;
grant execute on function public._qbola_diag_objects(text) to service_role;
