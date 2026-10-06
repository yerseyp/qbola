-- P2.2 Paso 3.3 · Verificación cruzada: la criptografía de pgsodium debe coincidir
-- EXACTAMENTE con los vectores del protocolo generados en Dart
-- (tool/generate_relay_t4_vectors.dart). Si esta migración aplica, la derivación
-- del buzón y la verificación Ed25519 son correctas.
do $$
declare
  pub_a bytea := decode('b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b', 'hex');
  pub_b bytea := decode('11693cad59d69e824ece30c101bca84b0ea7218fc418db10763af2544a5f0e1d', 'hex');
  hint_a bytea := decode('135480b9ba468983de5fdd7bed22c885', 'hex');
  hint_b bytea := decode('145ea0ed62b9f963d60cb6703d6693ca', 'hex');
  n1 bytea := decode(repeat('11', 32), 'hex');
  sig_a1 bytea := decode('c921b89850567a561448f57769a1f9049299b5aa8749f0afa707781cce5ada079e50c4a9be89a52244c8b7cad4778bece1826f5192cf01aa1c1a56f0b8e4aa03', 'hex');
  msg bytea;
begin
  if public.qbl_recipient_hint(pub_a) is distinct from hint_a then
    raise exception 'HINT_MISMATCH_A got=%',
      encode(public.qbl_recipient_hint(pub_a), 'hex');
  end if;
  if public.qbl_recipient_hint(pub_b) is distinct from hint_b then
    raise exception 'HINT_MISMATCH_B got=%',
      encode(public.qbl_recipient_hint(pub_b), 'hex');
  end if;

  msg := convert_to('qbl1-relay-reg|v1|', 'UTF8') || n1
         || convert_to('|M6GT38D1M6GT38D1M6GT38D1M4|11111111-1111-1111-1111-111111111111', 'UTF8');

  if not pgsodium.crypto_sign_verify_detached(sig_a1, msg, pub_a) then
    raise exception 'ED25519_VERIFY_FAILED';
  end if;
  -- Control negativo: una firma manipulada (mismo tamaño) NO debe verificar.
  if pgsodium.crypto_sign_verify_detached(
       set_byte(sig_a1, 0, get_byte(sig_a1, 0) # 1), msg, pub_a
     ) then
    raise exception 'ED25519_ACCEPTED_INVALID';
  end if;
end $$;
