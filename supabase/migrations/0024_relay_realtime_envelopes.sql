-- P2.2 Paso 3.5 · Realtime del relay.
--
-- Publica `public.envelopes` en la publicación Realtime de Supabase para que el
-- receptor reciba un aviso en cuanto se deposita un sobre (latencia casi
-- inmediata en lugar del polling de 3 s).
--
-- El relay sigue siendo CIEGO: Realtime solo transporta la fila tal cual
-- (`payload` = bytes opacos del `Envelope v1`), ya filtrada por RLS
-- (`envelopes_select_own_mailbox`). La fuente de verdad de la recepción sigue
-- siendo `fetch()` por PostgREST; Realtime es únicamente un disparador.
--
-- Idempotente: si la tabla ya está publicada, no hace nada.

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'envelopes'
  ) then
    alter publication supabase_realtime add table public.envelopes;
  end if;
end
$$;
