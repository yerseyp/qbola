// P2.2 Paso 3.3 (híbrido) · Edge Function: crear el challenge de alta de dispositivo.
//
// Por qué existe: la derivación del buzón necesita BLAKE2b-256, que NO es
// ejecutable en SQL (pgsodium restringe crypto_generichash a
// supabase_admin/pgsodium_keyiduser). Aquí se hace en JS.
//
// Reparto de responsabilidades (híbrido):
//   - ESTA función: deriva recipient_hint (blake2b) + genera nonce + inserta el
//     challenge (service_role). No verifica firmas ni toca mensajes.
//   - SQL `relay_register_commit`: verificación Ed25519 + single-use + expiración
//     + binding con auth.uid() + idempotencia/conflictos (probado en 0021).
//
// Despliegue: supabase functions deploy relay-register-challenge
// Verificación cruzada: con un deviceId/pubkey conocidos, el recipient_hint
// insertado debe ser 135480b9ba468983de5fdd7bed22c885 (vector de tool/generate_relay_t4_vectors.dart).

import { createClient } from 'npm:@supabase/supabase-js@2';
// blakejs es CommonJS: se importa por defecto para no depender de la detección
// de exports nombrados (validado byte-for-byte con blakejs@1.2.1).
import blakejs from 'npm:blakejs@1.2.1';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  });
}

function hexToBytes(hex: string): Uint8Array {
  if (!/^[0-9a-fA-F]*$/.test(hex) || hex.length % 2 !== 0) {
    throw new Error('hex');
  }
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function bytesToHex(bytes: Uint8Array): string {
  return Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
}

// PostgREST representa `bytea` como `\x` + hex.
function toPgBytea(bytes: Uint8Array): string {
  return `\\x${bytesToHex(bytes)}`;
}

function concat(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0);
  out.set(b, a.length);
  return out;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS });
  }
  if (req.method !== 'POST') {
    return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
  }

  try {
    // 1) Identidad de sesión (auth.uid()) desde el JWT, NUNCA del cuerpo.
    const authHeader = req.headers.get('Authorization') ?? '';
    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData?.user) {
      return json({ error: 'NO_SESSION' }, 401);
    }
    const authUserId = userData.user.id;

    // 2) Entrada no confiable: validar formato.
    const body = await req.json().catch(() => ({}));
    const deviceId = String(body?.deviceId ?? '');
    const pub = hexToBytes(String(body?.signingPubkey ?? ''));
    if (!/^[0-9A-HJKMNP-TV-Z]{26}$/.test(deviceId)) {
      return json({ error: 'INVALID_DEVICE_ID' }, 400);
    }
    if (pub.length !== 32) {
      return json({ error: 'INVALID_PUBKEY' }, 400);
    }

    // 3) Derivación del buzón EN EL SERVIDOR: blake2b256("qbl1-hint"‖pub)[0..16].
    const hint = blakejs.blake2b(
      concat(new TextEncoder().encode('qbl1-hint'), pub),
      undefined,
      32,
    ).slice(0, 16);

    // 4) Nonce CSPRNG de un solo uso (2 min de vida).
    const nonce = crypto.getRandomValues(new Uint8Array(32));
    const expiresAt = new Date(Date.now() + 2 * 60 * 1000).toISOString();

    // 5) Persistencia con service_role (relay_challenges no tiene políticas RLS).
    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY);
    const { data, error } = await admin
      .from('relay_challenges')
      .insert({
        auth_user_id: authUserId,
        device_id: deviceId,
        signing_pubkey: toPgBytea(pub),
        recipient_hint: toPgBytea(hint),
        nonce: toPgBytea(nonce),
        expires_at: expiresAt,
      })
      .select('challenge_id')
      .single();
    if (error) {
      console.error('relay-register-challenge storage error', error);
      return json({ error: 'STORAGE' }, 500);
    }

    // Solo se devuelve el nonce (público), nunca nada derivado de secretos.
    return json({
      challengeId: data.challenge_id,
      nonce: bytesToHex(nonce),
      expiresAt,
    });
  } catch (_) {
    return json({ error: 'BAD_REQUEST' }, 400);
  }
});
