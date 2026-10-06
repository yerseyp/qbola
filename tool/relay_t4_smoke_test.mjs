// P2.2 Paso 3.3 · Smoke test REAL de T4 (requiere la Edge Function desplegada y
// "Anonymous sign-ins" habilitado en Supabase).
//
// Flujo: sesión anónima → challenge (Edge Function) → firma Ed25519 → commit
// (RPC relay_register_commit) → devices → validación byte-for-byte del buzón.
//
// Uso:
//   npm i @supabase/supabase-js tweetnacl
//   node tool/relay_t4_smoke_test.mjs
// Variables (opcionales; por defecto usa el proyecto de Qbola):
//   SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY (limpieza)
//
// ignore_for_file: avoid_print

import { createClient } from '@supabase/supabase-js';
import nacl from 'tweetnacl';

const URL = process.env.SUPABASE_URL ?? 'https://fuwxnprnfwhwkewbffov.supabase.co';
const ANON =
  process.env.SUPABASE_ANON_KEY ??
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ1d3hucHJuZndod2tld2JmZm92Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTEyMzU4OTEsImV4cCI6MjEwNjgxMTg5MX0.bntoLDsG6xlpdBk99Azg43E4c1M-eteQBrIdd9UGs0w';
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY ?? '';

// Vectores de tool/generate_relay_t4_vectors.dart
const PUB_A = 'b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b';
const SK_A =
  'a119d084101bc0acf7d7ee7481958f29f6e01b7770db38fc8c4822131f050e2db49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b';
const DEV_A1_VECTOR = 'M6GT38D1M6GT38D1M6GT38D1M4';
const EXPECTED_HINT_A = '135480b9ba468983de5fdd7bed22c885';
const SIG_A1_OK =
  'c921b89850567a561448f57769a1f9049299b5aa8749f0afa707781cce5ada079e50c4a9be89a52244c8b7cad4778bece1826f5192cf01aa1c1a56f0b8e4aa03';

const CROCKFORD = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

// Crockford Base32 de 16 bytes → 26 chars (mismo deviceId que en Dart).
function crockford32(bytes) {
  let bits = 0;
  let value = 0;
  let out = '';
  for (const b of bytes) {
    value = ((value << 8) | b) & 0x1fff;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      out += CROCKFORD[(value >> bits) & 0x1f];
    }
    value &= (1 << bits) - 1;
  }
  if (bits > 0) {
    out += CROCKFORD[(value << (5 - bits)) & 0x1f];
  }
  return out;
}

const enc = new TextEncoder();
const hexToBytes = (h) => Uint8Array.from(Buffer.from(h, 'hex'));
const bytesToHex = (b) => Buffer.from(b).toString('hex');
const pgBytea = (hex) => '\\x' + hex;

function canonical(nonce, deviceId, uid) {
  return Uint8Array.from([
    ...enc.encode('qbl1-relay-reg|v1|'),
    ...nonce,
    ...enc.encode('|'),
    ...enc.encode(deviceId),
    ...enc.encode('|'),
    ...enc.encode(uid),
  ]);
}

let failures = 0;
function check(cond, label, extra = '') {
  if (cond) {
    console.log(`OK   ${label}`);
  } else {
    failures++;
    console.error(`FAIL ${label} ${extra}`);
  }
}

async function challenge(token, deviceId, pubHex) {
  const res = await fetch(`${URL}/functions/v1/relay-register-challenge`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      apikey: ANON,
      Authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({ deviceId, signingPubkey: pubHex }),
  });
  return { ok: res.ok, body: await res.json().catch(() => ({})) };
}

async function main() {
  // 0) Autocomprobación: la firma local (tweetnacl) coincide con el vector Dart.
  const skA = hexToBytes(SK_A);
  const selfMsg = canonical(new Uint8Array(32).fill(0x11), DEV_A1_VECTOR, '11111111-1111-1111-1111-111111111111');
  check(bytesToHex(nacl.sign.detached(selfMsg, skA)) === SIG_A1_OK, 'Ed25519 local == vector Dart');

  // 1) Sesión anónima A.
  const a = createClient(URL, ANON);
  const { data: auth, error: authErr } = await a.auth.signInAnonymously();
  check(!authErr && !!auth?.user, 'sesión anónima A', authErr?.message ?? '');
  if (authErr) return;
  const uidA = auth.user.id;
  const tokenA = auth.session.access_token;
  // deviceId único por corrida → el smoke test es repetible sin residuos colisionando.
  const devA1 = crockford32(crypto.getRandomValues(new Uint8Array(16)));

  // 2) Challenge (Edge Function: deriva recipient_hint con blake2b).
  const ch1 = await challenge(tokenA, devA1, PUB_A);
  check(ch1.ok && !!ch1.body.challengeId && !!ch1.body.nonce, 'challenge A', JSON.stringify(ch1.body));
  if (!ch1.ok) return;

  // 3) Firma + commit (RPC con verificación Ed25519 real).
  const sig1 = nacl.sign.detached(canonical(hexToBytes(ch1.body.nonce), devA1, uidA), skA);
  const { data: c1, error: e1 } = await a.rpc('relay_register_commit', {
    p_challenge_id: ch1.body.challengeId,
    p_signature: pgBytea(bytesToHex(sig1)),
  });
  check(!e1 && c1?.status === 'registered', 'commit registered', JSON.stringify(c1 ?? e1));

  // 4) El buzón derivado por la Edge Function coincide byte-for-byte.
  const { data: devs } = await a
    .from('devices')
    .select('device_id, recipient_hint')
    .eq('auth_user_id', uidA);
  check(devs?.length === 1, 'devices contiene el dispositivo de A');
  const gotHint = String(devs?.[0]?.recipient_hint ?? '').replace(/^\\x/, '');
  check(gotHint === EXPECTED_HINT_A, 'recipient_hint byte-for-byte', `got=${gotHint}`);

  // 5) Reutilizar el challenge → rechazo.
  const { data: c2 } = await a.rpc('relay_register_commit', {
    p_challenge_id: ch1.body.challengeId,
    p_signature: pgBytea(bytesToHex(sig1)),
  });
  check(c2?.status === 'challenge_reused', 'challenge reutilizado rechazado', JSON.stringify(c2));

  // 6) Misma device_id con clave DISTINTA → rechazo (sin reemplazo silencioso).
  const fresh = nacl.sign.keyPair();
  const ch2 = await challenge(tokenA, devA1, bytesToHex(fresh.publicKey));
  if (ch2.ok) {
    const sig2 = nacl.sign.detached(canonical(hexToBytes(ch2.body.nonce), devA1, uidA), fresh.secretKey);
    const { data: c3 } = await a.rpc('relay_register_commit', {
      p_challenge_id: ch2.body.challengeId,
      p_signature: pgBytea(bytesToHex(sig2)),
    });
    check(c3?.status === 'device_key_conflict', 'clave distinta para device existente rechazada', JSON.stringify(c3));
  } else {
    check(false, 'challenge para conflicto de clave', JSON.stringify(ch2.body));
  }

  // 7) Limpieza opcional (service_role).
  if (SERVICE) {
    const admin = createClient(URL, SERVICE);
    await admin.from('devices').delete().eq('auth_user_id', uidA);
    await admin.from('relay_challenges').delete().eq('auth_user_id', uidA);
    console.log('OK   limpieza de filas de prueba');
  } else {
    console.log('NOTA: sin SUPABASE_SERVICE_ROLE_KEY no se limpian las filas de prueba.');
  }

  console.log(failures === 0 ? 'RESULT=SMOKE_OK' : `RESULT=SMOKE_FAILED (${failures})`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((e) => {
  console.error('ERROR', e);
  process.exit(1);
});
