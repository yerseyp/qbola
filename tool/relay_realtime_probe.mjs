// Diagnóstico TEMPORAL de Realtime (P2.2 · 3.5). Se elimina tras la prueba.
//
// Reproduce EXACTAMENTE el caso de la app: usuario anónimo (role authenticated)
// con fila en `devices`, suscrito a `postgres_changes` de `envelopes` con RLS,
// e inserta una fila en su PROPIO buzón (permitido por la política de INSERT).
//
// Si el evento no llega pese a que la suscripción está SUBSCRIBED, el problema
// es la evaluación de RLS por parte de Realtime (no la publicación).
//
// Uso: node tool/relay_realtime_probe.mjs

import { createClient } from '@supabase/supabase-js';
import nacl from 'tweetnacl';

const URL = process.env.SUPABASE_URL ?? 'https://fuwxnprnfwhwkewbffov.supabase.co';
const ANON =
  process.env.SUPABASE_ANON_KEY ??
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ1d3hucHJuZndod2tld2JmZm92Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTEyMzU4OTEsImV4cCI6MjEwNjgxMTg5MX0.bntoLDsG6xlpdBk99Azg43E4c1M-eteQBrIdd9UGs0w';

// Vector A (tool/generate_relay_t4_vectors.dart): su recipient_hint es estable.
const PUB_A = 'b49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b';
const SK_A =
  'a119d084101bc0acf7d7ee7481958f29f6e01b7770db38fc8c4822131f050e2db49f2f5a96568eb0d0a8aae515278f174b2198befae3efd9cf2b29e4153f034b';
const HINT_A = '135480b9ba468983de5fdd7bed22c885';

const CROCKFORD = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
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
  if (bits > 0) out += CROCKFORD[(value << (5 - bits)) & 0x1f];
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

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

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
  const a = createClient(URL, ANON);
  const { data: auth, error: authErr } = await a.auth.signInAnonymously();
  if (authErr) throw new Error(`anon signIn: ${authErr.message}`);
  const uid = auth.user.id;
  const token = auth.session.access_token;
  console.log(`sesion anonima uid=${uid}`);

  // T4: challenge + firma + commit (necesario para tener fila en devices).
  const deviceId = crockford32(crypto.getRandomValues(new Uint8Array(16)));
  const ch = await challenge(token, deviceId, PUB_A);
  if (!ch.ok) throw new Error(`challenge: ${JSON.stringify(ch.body)}`);
  const sig = nacl.sign.detached(
    canonical(hexToBytes(ch.body.nonce), deviceId, uid),
    hexToBytes(SK_A),
  );
  const { data: c1, error: e1 } = await a.rpc('relay_register_commit', {
    p_challenge_id: ch.body.challengeId,
    p_signature: pgBytea(bytesToHex(sig)),
  });
  console.log(`commit status=${c1?.status ?? JSON.stringify(e1)}`);

  // Realtime: suscripción a INSERT de envelopes (mismo patrón que la app).
  let received = null;
  let receivedSchema = null;
  const channel = a
    .channel(`probe-${deviceId}`)
    .on(
      'postgres_changes',
      { event: 'INSERT', schema: 'public', table: 'envelopes' },
      (payload) => {
        received = payload;
      },
    )
    .on(
      'postgres_changes',
      { event: 'INSERT', schema: 'public' },
      (payload) => {
        receivedSchema = payload;
      },
    );

  await new Promise((resolve) => {
    channel.subscribe((status, err) => {
      console.log(`realtime status=${status}${err ? ` err=${err}` : ''}`);
      if (status === 'SUBSCRIBED') resolve();
    });
    setTimeout(resolve, 8000);
  });

  // Ojo: supabase-js fija el JWT en el socket por la sesión; forzamos también.
  await a.realtime.setAuth(token);

  // INSERT en el PROPIO buzón (sender_hint = mi hint ⇒ permitido por RLS).
  const envelopeId = bytesToHex(crypto.getRandomValues(new Uint8Array(16)));
  const now = new Date();
  const expires = new Date(now.getTime() + 3600 * 1000);
  const payloadHex = bytesToHex(crypto.getRandomValues(new Uint8Array(256)));
  const { error: insErr } = await a.from('envelopes').insert({
    envelope_id: pgBytea(envelopeId),
    recipient_hint: pgBytea(HINT_A),
    sender_hint: pgBytea(HINT_A),
    payload: pgBytea(payloadHex),
    size_bytes: 256,
    created_at: now.toISOString(),
    expires_at: expires.toISOString(),
  });
  console.log(`insert propio buzon: ${insErr ? `ERROR ${insErr.message}` : 'OK'}`);

  // Espera del evento Realtime.
  for (let i = 0; i < 15 && received === null && receivedSchema === null; i++) {
    await sleep(1000);
  }
  console.log(`tabla=     ${received !== null ? 'OK' : 'sin evento'}`);
  console.log(`esquema=   ${receivedSchema !== null ? 'OK' : 'sin evento'}`);
  console.log(
    received !== null || receivedSchema !== null
      ? 'RESULT=RT_OK (evento Realtime recibido)'
      : 'RESULT=RT_FAIL (suscripto pero SIN evento)',
  );

  // Limpieza del sobre de prueba (delete del propio buzón).
  await a.from('envelopes').delete().eq('envelope_id', pgBytea(envelopeId));
  await a.removeChannel(channel);
  process.exit(received !== null ? 0 : 1);
}

main().catch((e) => {
  console.error('ERROR', e);
  process.exit(2);
});
