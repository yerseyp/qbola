-- P2.2 Paso 3.3 · Limpieza: la derivación del buzón (BLAKE2b) no puede vivir en
-- SQL (pgsodium la restringe a supabase_admin/pgsodium_keyiduser). Se eliminan
-- las funciones que dependían de ella; se CONSERVA relay_register_commit, cuya
-- verificación Ed25519 sí es ejecutable y es la pieza con valor de seguridad.
drop function if exists public.relay_register_challenge(text, bytea);
drop function if exists public.qbl_recipient_hint(bytea);
