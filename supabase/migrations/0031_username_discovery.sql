-- 0031 · Descubrimiento por @username (identidad + privacidad).
--
-- Objetivo: permitir que alguien encuentre a otra persona por su @username
-- EXACTO para INICIAR CONTACTO, sin crear un directorio público ni tocar el
-- protocolo E2E. Ver `docs/username-discovery.md` (FASE 0/1).
--
-- Principios (congelados):
--   · El username se ancla a la **clave pública Ed25519** (`signing_pubkey`), no
--     a `auth_user_id` (la sesión anónima cambia) ni al alias (cambia).
--   · `usernames` tiene RLS activado y **SIN políticas**: `anon`/`authenticated`
--     NO pueden listar ni consultar. La resolución pasa solo por la Edge Function
--     `username-resolve` (service_role) con límites de abuso.
--   · Las escrituras exigen **firma Ed25519** (prueba de posesión) y que la
--     identidad esté enrolada en `devices`.
--   · El servidor guarda la **IdentityCard firmada** (auto-verificable): no puede
--     falsificar identidades; el cliente la verifica al recibirla.
--   · `discoverable` OFF ⇒ la resolución es **indistinguible** de inexistente.
--
-- No se modifica ninguna tabla, RLS ni RPC existente.

-- ---------------------------------------------------------------------------
-- S1 · Política de username (normalización + validez)
-- ---------------------------------------------------------------------------

-- Normaliza: quita '@' inicial, recorta espacios, NFKC y pasa a minúsculas.
-- Así `@Yersey`, `@yersey` y `@YERSEY` colisionan en el MISMO `yersey`.
create or replace function public.qbola_username_normalize(p_input text)
returns text
language sql
immutable
strict
as $$
  select lower(normalize(trim(ltrim(trim(p_input), '@')), NFKC));
$$;

-- Palabras reservadas (marcas/servicio) y bloqueadas (abuso). Extensible sin
-- migración: basta insertar filas.
create table if not exists public.username_reserved (
  word text primary key,
  kind text not null default 'reserved',
  constraint username_reserved_kind check (kind in ('reserved', 'blocked'))
);

comment on table public.username_reserved is
  'Palabras no asignables como @username (reservadas de servicio o bloqueadas).';

insert into public.username_reserved(word, kind) values
  ('qbola', 'reserved'), ('qbolá', 'reserved'), ('qb0la', 'reserved'),
  ('admin', 'reserved'), ('root', 'reserved'), ('system', 'reserved'),
  ('support', 'reserved'), ('soporte', 'reserved'), ('help', 'reserved'),
  ('ayuda', 'reserved'), ('staff', 'reserved'), ('mod', 'reserved'),
  ('moderador', 'reserved'), ('official', 'reserved'), ('oficial', 'reserved'),
  ('verified', 'reserved'), ('verificado', 'reserved'), ('settings', 'reserved'),
  ('ajustes', 'reserved'), ('security', 'reserved'), ('seguridad', 'reserved'),
  ('me', 'reserved'), ('you', 'reserved'), ('null', 'reserved'),
  ('undefined', 'reserved'), ('none', 'reserved'), ('true', 'reserved'),
  ('false', 'reserved'), ('qbl', 'reserved'), ('qbl1', 'reserved'),
  ('scam', 'blocked'), ('phishing', 'blocked'), ('estafa', 'blocked'),
  ('porno', 'blocked'), ('xxx', 'blocked'), ('nazi', 'blocked'),
  ('hitler', 'blocked'), ('cocaina', 'blocked'), ('droga', 'blocked')
on conflict (word) do nothing;

-- Validez de un username YA normalizado (formato + lista). STABLE porque lee
-- `username_reserved`.
create or replace function public.qbola_username_valid(p_normalized text)
returns boolean
language sql
stable
as $$
  select p_normalized is not null
     and char_length(p_normalized) between 3 and 32
     and p_normalized ~ '^[a-z0-9]([a-z0-9_]*[a-z0-9])?$'
     and p_normalized !~ '__'
     and p_normalized ~ '[a-z_]'                 -- no puede ser solo dígitos
     and not exists (
       select 1 from public.username_reserved r where r.word = p_normalized
     );
$$;

-- Internas: no se exponen a los clientes (la normalización vive también en Dart).
revoke all on function public.qbola_username_normalize(text) from public;
revoke all on function public.qbola_username_normalize(text) from anon;
revoke all on function public.qbola_username_normalize(text) from authenticated;
revoke all on function public.qbola_username_valid(text) from public;
revoke all on function public.qbola_username_valid(text) from anon;
revoke all on function public.qbola_username_valid(text) from authenticated;

-- ---------------------------------------------------------------------------
-- S2 · Tablas
-- ---------------------------------------------------------------------------

-- Un @username por identidad (`signing_pubkey` único) y una identidad por
-- username (`username_normalized` único).
create table if not exists public.usernames (
  id                  uuid primary key default gen_random_uuid(),
  username            text not null,
  username_normalized text not null,
  signing_pubkey      bytea not null,
  card                bytea not null,
  discoverable        boolean not null default false,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint usernames_norm_len check (
    char_length(username_normalized) between 3 and 32
  ),
  constraint usernames_norm_fmt check (
    username_normalized ~ '^[a-z0-9]([a-z0-9_]*[a-z0-9])?$'
  ),
  constraint usernames_pub_len check (octet_length(signing_pubkey) = 32),
  constraint usernames_card_len check (octet_length(card) between 48 and 512)
);

create unique index if not exists usernames_normalized_uidx
  on public.usernames (username_normalized);
create unique index if not exists usernames_pubkey_uidx
  on public.usernames (signing_pubkey);

comment on table public.usernames is
  'Directorio PRIVADO de @username (RLS sin políticas). Nunca se lista; solo se '
  'resuelve por nombre exacto vía la Edge Function username-resolve.';
comment on column public.usernames.card is
  'IdentityCard (FV1) firmada por el usuario: el servidor no puede falsificarla.';
comment on column public.usernames.discoverable is
  'false (por defecto) ⇒ la resolución responde igual que si no existiera.';

-- Cooldown de nombres liberados (cambio/eliminación) + registro de cambios por
-- identidad (para limitar el número de cambios).
create table if not exists public.username_releases (
  username_normalized text primary key,
  signing_pubkey      bytea not null,
  released_at         timestamptz not null default now(),
  expires_at          timestamptz not null,
  constraint username_releases_pub_len check (octet_length(signing_pubkey) = 32),
  constraint username_releases_ttl check (expires_at > released_at)
);

create index if not exists username_releases_pub_idx
  on public.username_releases (signing_pubkey, released_at);

comment on table public.username_releases is
  'Nombres liberados: no reasignables hasta `expires_at` (cooldown 90 días).';

-- Límite de resolución (anti-enumeración). La clave es `u:<uid>` o `ip:<ip>`.
create table if not exists public.username_lookup_rate (
  key               text primary key,
  window_started_at timestamptz not null default now(),
  count             integer not null default 0,
  constraint username_lookup_rate_count check (count >= 0)
);

comment on table public.username_lookup_rate is
  'Contadores de ventana para el rate limit de username-resolve (cuenta e IP).';

-- RLS: activado y SIN políticas → invisibles para anon/authenticated.
alter table public.usernames            enable row level security;
alter table public.username_releases    enable row level security;
alter table public.username_lookup_rate enable row level security;
alter table public.username_reserved    enable row level security;

revoke all on table public.usernames            from anon, authenticated;
revoke all on table public.username_releases    from anon, authenticated;
revoke all on table public.username_lookup_rate from anon, authenticated;
revoke all on table public.username_reserved    from anon, authenticated;

-- ---------------------------------------------------------------------------
-- S3 · Rate limit (lo usa la Edge Function con service_role)
-- ---------------------------------------------------------------------------

-- Toma un "vale" del cubo [p_key]. Devuelve `true` si está dentro del límite.
-- Ventana fija de [p_window_seconds]; atómico (upsert).
create or replace function public.username_rate_take(
  p_key            text,
  p_limit          integer,
  p_window_seconds integer
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  if p_key is null or p_limit is null or p_window_seconds is null
     or p_limit <= 0 or p_window_seconds <= 0 then
    return false;
  end if;

  insert into public.username_lookup_rate(key, window_started_at, count)
  values (p_key, now(), 1)
  on conflict (key) do update
     set count = case
           when public.username_lookup_rate.window_started_at
                < now() - make_interval(secs => p_window_seconds)
             then 1
           else public.username_lookup_rate.count + 1
         end,
         window_started_at = case
           when public.username_lookup_rate.window_started_at
                < now() - make_interval(secs => p_window_seconds)
             then now()
           else public.username_lookup_rate.window_started_at
         end
  returning count into v_count;

  return v_count <= p_limit;
end $$;

revoke all on function public.username_rate_take(text, integer, integer) from public;
revoke all on function public.username_rate_take(text, integer, integer) from anon;
revoke all on function public.username_rate_take(text, integer, integer) from authenticated;
grant execute on function public.username_rate_take(text, integer, integer) to service_role;

-- ---------------------------------------------------------------------------
-- S4 · Publicar (crear / cambiar / actualizar tarjeta / descubribilidad)
-- ---------------------------------------------------------------------------

-- Firma esperada (Ed25519, 64 B):
--   "qbl1-username|v1|" ‖ normalized ‖ "|" ‖ hex(signing_pubkey) ‖ "|" ‖ uid
create or replace function public.username_publish(
  p_username     text,
  p_card         bytea,
  p_discoverable boolean,
  p_signature    bytea
) returns jsonb
language plpgsql
security definer
set search_path = public, pgsodium
as $$
declare
  v_uid      uuid := auth.uid();
  v_norm     text;
  v_pub      bytea;
  v_card_pub bytea;
  v_msg      bytea;
  v_current  public.usernames;
  v_changes  integer;
  v_disc     boolean := coalesce(p_discoverable, false);
begin
  if v_uid is null then
    return jsonb_build_object('status', 'no_session');
  end if;

  -- Ancla: la identidad del dispositivo enrolado de ESTA sesión.
  select d.signing_pubkey into v_pub
    from public.devices d
   where d.auth_user_id = v_uid;
  if v_pub is null then
    return jsonb_build_object('status', 'device_not_enrolled');
  end if;

  v_norm := public.qbola_username_normalize(p_username);
  if not public.qbola_username_valid(v_norm) then
    return jsonb_build_object('status', 'username_invalid');
  end if;

  -- Tarjeta: versión 1 y misma clave que la identidad del llamante.
  if p_card is null or octet_length(p_card) < 48 or octet_length(p_card) > 512 then
    return jsonb_build_object('status', 'card_invalid');
  end if;
  if get_byte(p_card, 0) <> 1 then
    return jsonb_build_object('status', 'card_invalid');
  end if;
  v_card_pub := substring(p_card from 2 for 32);
  if v_card_pub <> v_pub then
    return jsonb_build_object('status', 'key_mismatch');
  end if;

  -- Prueba de posesión de la clave privada.
  v_msg := convert_to(
    'qbl1-username|v1|' || v_norm || '|' || encode(v_pub, 'hex')
    || '|' || v_uid::text,
    'UTF8'
  );
  if p_signature is null or octet_length(p_signature) <> 64
     or not pgsodium.crypto_sign_verify_detached(p_signature, v_msg, v_pub) then
    return jsonb_build_object('status', 'signature_invalid');
  end if;

  select * into v_current from public.usernames where signing_pubkey = v_pub;

  -- Cambio de username: límite de cambios y cooldown del anterior.
  if v_current.id is not null
     and v_current.username_normalized <> v_norm then
    select count(*) into v_changes
      from public.username_releases
     where signing_pubkey = v_pub
       and released_at > now() - interval '30 days';
    if v_changes >= 2 then
      return jsonb_build_object('status', 'too_many_changes');
    end if;

    insert into public.username_releases(
      username_normalized, signing_pubkey, released_at, expires_at
    ) values (
      v_current.username_normalized, v_pub, now(), now() + interval '90 days'
    )
    on conflict (username_normalized) do update
       set signing_pubkey = excluded.signing_pubkey,
           released_at = now(),
           expires_at = excluded.expires_at;

    delete from public.usernames where id = v_current.id;
    v_current := null;
  end if;

  if v_current.id is null then
    -- Nombre nuevo: ni en cooldown ni en manos de otra identidad.
    if exists (
      select 1 from public.username_releases r
       where r.username_normalized = v_norm and r.expires_at > now()
    ) then
      return jsonb_build_object('status', 'username_unavailable');
    end if;
    if exists (
      select 1 from public.usernames u
       where u.username_normalized = v_norm and u.signing_pubkey <> v_pub
    ) then
      return jsonb_build_object('status', 'username_taken');
    end if;

    insert into public.usernames(
      username, username_normalized, signing_pubkey, card, discoverable
    ) values (
      v_norm, v_norm, v_pub, p_card, v_disc
    );
  else
    update public.usernames
       set username     = v_norm,
           card         = p_card,
           discoverable = v_disc,
           updated_at   = now()
     where id = v_current.id;
  end if;

  return jsonb_build_object(
    'status', 'ok', 'username', v_norm, 'discoverable', v_disc
  );
end $$;

revoke all on function public.username_publish(text, bytea, boolean, bytea) from public;
revoke all on function public.username_publish(text, bytea, boolean, bytea) from anon;
grant execute on function public.username_publish(text, bytea, boolean, bytea)
  to authenticated;

-- ---------------------------------------------------------------------------
-- S5 · Liberar (eliminar) el username propio
-- ---------------------------------------------------------------------------

-- Firma esperada: "qbl1-username-release|v1|" ‖ normalized ‖ "|" ‖ hex(pub) ‖ "|" ‖ uid
create or replace function public.username_release(
  p_username  text,
  p_signature bytea
) returns jsonb
language plpgsql
security definer
set search_path = public, pgsodium
as $$
declare
  v_uid  uuid := auth.uid();
  v_norm text;
  v_pub  bytea;
  v_msg  bytea;
begin
  if v_uid is null then
    return jsonb_build_object('status', 'no_session');
  end if;

  select d.signing_pubkey into v_pub
    from public.devices d
   where d.auth_user_id = v_uid;
  if v_pub is null then
    return jsonb_build_object('status', 'device_not_enrolled');
  end if;

  v_norm := public.qbola_username_normalize(p_username);
  v_msg := convert_to(
    'qbl1-username-release|v1|' || v_norm || '|' || encode(v_pub, 'hex')
    || '|' || v_uid::text,
    'UTF8'
  );
  if p_signature is null or octet_length(p_signature) <> 64
     or not pgsodium.crypto_sign_verify_detached(p_signature, v_msg, v_pub) then
    return jsonb_build_object('status', 'signature_invalid');
  end if;

  delete from public.usernames
   where signing_pubkey = v_pub and username_normalized = v_norm;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  insert into public.username_releases(
    username_normalized, signing_pubkey, released_at, expires_at
  ) values (v_norm, v_pub, now(), now() + interval '90 days')
  on conflict (username_normalized) do update
     set signing_pubkey = excluded.signing_pubkey,
         released_at = now(),
         expires_at = excluded.expires_at;

  return jsonb_build_object('status', 'ok');
end $$;

revoke all on function public.username_release(text, bytea) from public;
revoke all on function public.username_release(text, bytea) from anon;
grant execute on function public.username_release(text, bytea) to authenticated;

-- ---------------------------------------------------------------------------
-- S6 · Resolver (solo la Edge Function, con service_role)
-- ---------------------------------------------------------------------------

-- Devuelve la tarjeta SOLO si existe Y es descubrible. Si no: **cero filas**
-- (indistinguible de "no existe"). No hay política RLS que permita listar.
create or replace function public.username_resolve(p_username text)
returns table (username text, card bytea)
language sql
security definer
set search_path = public
as $$
  select u.username, u.card
    from public.usernames u
   where u.username_normalized = public.qbola_username_normalize(p_username)
     and u.discoverable;
$$;

revoke all on function public.username_resolve(text) from public;
revoke all on function public.username_resolve(text) from anon;
revoke all on function public.username_resolve(text) from authenticated;
grant execute on function public.username_resolve(text) to service_role;
