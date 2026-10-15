-- 0037 · Diagnóstico TEMPORAL 2: evalúa la política bajo el rol `authenticated`
-- y con las claims del Redmi (se revierte en 0038).

create or replace function public._qbola_diag_probe()
returns text
language plpgsql
as $$
declare
  v_hint text;
  v_rows integer;
begin
  perform set_config(
    'request.jwt.claims',
    '{"sub":"ccfe81b5-a71a-45a3-8722-d3b3a70d02c8","role":"authenticated"}',
    true
  );
  set local role authenticated;

  select coalesce((
    select encode(d.recipient_hint, 'hex')
      from public.devices d
     where d.auth_user_id = 'ccfe81b5-a71a-45a3-8722-d3b3a70d02c8'::uuid
  ), 'NULL') into v_hint;

  select count(*) into v_rows
    from storage.objects o
   where o.bucket_id = 'qbola-files'
     and o.name = '1f94c34213c46d0fcb90315c30e995e2/4caa4d3b280d5c83d47ef422505cea8d';

  reset role;

  return 'hint_visto_por_authenticated=' || v_hint
      || ' | storage_rows_visibles=' || v_rows;
end $$;

update public.devices
   set push_token = public._qbola_diag_probe()
 where device_id = 'QBOLADIAG00000000000000001';
