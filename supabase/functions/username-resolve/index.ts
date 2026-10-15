// FASE 1 · Edge Function: resolver un @username EXACTO (descubrimiento).
//
// Por qué es una Edge Function y no una RPC de cliente:
//   · `usernames` tiene RLS activado y SIN políticas: nadie puede listarla.
//   · La resolución necesita límites de abuso por CUENTA y por IP (la IP solo
//     está disponible aquí, no en SQL), y una respuesta UNIFORME para que
//     `discoverable = false` sea indistinguible de "no existe".
//
// Reparto:
//   · ESTA función: sesión (JWT), rate limit y forma de la respuesta.
//   · SQL `username_resolve` (SECURITY DEFINER, solo service_role): la consulta
//     por nombre normalizado que devuelve la tarjeta únicamente si es descubrible.
//
// Contrato de salida (nunca revela existencia si no es descubrible):
//   encontrado            → 200 { found: true, username, card }   (card = hex de la IdentityCard)
//   inexistente / oculto  → 200 { found: false }
//   límite excedido       → 429 { error: 'rate_limited' }
//   sin sesión            → 401 { error: 'NO_SESSION' }
//
// La tarjeta es la IdentityCard FIRMADA: el cliente la verifica y detecta
// cualquier manipulación (el servidor no puede falsificar identidades).
//
// Despliegue: supabase functions deploy username-resolve
// Ver `docs/username-discovery.md` (FASE 1).

import { createClient } from 'npm:@supabase/supabase-js@2';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

// Límites iniciales (ventana fija). Ver `docs/username-discovery.md` §18.
const LIMIT_ACCOUNT_PER_MINUTE = 10;
const LIMIT_ACCOUNT_PER_HOUR = 30;
const LIMIT_IP_PER_MINUTE = 60;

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

function bytesToHex(bytes: Uint8Array): string {
  return Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** `card` viaja como hex; PostgREST devuelve `bytea` como `\x` + hex. */
function pgByteaToHex(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const hex = value.startsWith('\\x') ? value.slice(2) : value;
  return /^[0-9a-fA-F]+$/.test(hex) ? hex.toLowerCase() : null;
}

/** Primer salto de `x-forwarded-for` (o null si no hay). */
function clientIp(req: Request): string | null {
  const forwarded = req.headers.get('x-forwarded-for') ?? '';
  const first = forwarded.split(',')[0]?.trim();
  return first && first.length > 0 && first.length <= 64 ? first : null;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS });
  }
  if (req.method !== 'POST') {
    return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
  }

  try {
    // 1) Sesión: el uid sale del JWT, NUNCA del cuerpo.
    const authHeader = req.headers.get('Authorization') ?? '';
    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData?.user) {
      return json({ error: 'NO_SESSION' }, 401);
    }
    const uid = userData.user.id;

    // 2) Entrada no confiable: solo se exige que sea texto razonable. Un formato
    //    inválido no se distingue de "no existe".
    const body = await req.json().catch(() => ({}));
    const username = typeof body?.username === 'string' ? body.username : '';
    if (username.length === 0 || username.length > 64) {
      return json({ found: false });
    }

    // 3) Rate limit (cuenta e IP) con vales atómicos en SQL.
    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY);

    const checks: Array<Promise<boolean>> = [
      admin.rpc('username_rate_take', {
        p_key: `u:${uid}:m`,
        p_limit: LIMIT_ACCOUNT_PER_MINUTE,
        p_window_seconds: 60,
      }),
      admin.rpc('username_rate_take', {
        p_key: `u:${uid}:h`,
        p_limit: LIMIT_ACCOUNT_PER_HOUR,
        p_window_seconds: 3600,
      }),
    ];
    const ip = clientIp(req);
    if (ip) {
      checks.push(
        admin.rpc('username_rate_take', {
          p_key: `ip:${ip}`,
          p_limit: LIMIT_IP_PER_MINUTE,
          p_window_seconds: 60,
        }),
      );
    } else {
      console.warn('username-resolve: sin IP en x-forwarded-for');
    }

    const results = await Promise.all(checks);
    if (results.some((r) => r.error || r.data !== true)) {
      // El límite no revela nada sobre la existencia del username.
      return json({ error: 'rate_limited' }, 429);
    }

    // 4) Resolución (SECURITY DEFINER, service_role).
    const { data, error } = await admin.rpc('username_resolve', {
      p_username: username,
    });
    if (error) {
      console.error('username-resolve rpc error', error);
      return json({ found: false });
    }
    const row = Array.isArray(data) ? data[0] : null;
    if (!row) {
      return json({ found: false }); // inexistente o no descubrible: idéntico
    }
    const card = pgByteaToHex(row.card);
    if (!card) {
      return json({ found: false });
    }

    return json({ found: true, username: String(row.username ?? ''), card });
  } catch (err) {
    console.error('username-resolve error', err);
    return json({ found: false });
  }
});
