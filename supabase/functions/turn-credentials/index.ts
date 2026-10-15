// Fase 7.1 · Edge Function: emitir credenciales TURN **temporales**.
//
// Por qué existe: las credenciales TURN estáticas dentro del APK no se pueden
// rotar y cualquiera que extraiga la app puede usar el relay a costa del dueño.
// Aquí se emiten credenciales de vida corta (mecanismo "REST API" de coturn):
//
//   username   = "<expiración_unix>:<auth.uid()>"
//   credential = base64(HMAC-SHA1(TURN_AUTH_SECRET, username))
//
// coturn se configura con `use-auth-secret` + `static-auth-secret` (el mismo
// secreto) y valida cada credencial sin consultar a nadie. El secreto NUNCA
// viaja al cliente: solo lo conocen esta función y el servidor TURN.
//
// Solo se emiten credenciales a usuarios con un **dispositivo enrolado**
// (`devices`, alta firmada de T4): ser usuario real de Qbolá es el requisito.
//
// Despliegue:
//   supabase functions deploy turn-credentials
//   supabase secrets set TURN_URLS='turn:turn.example.org:3478?transport=udp,turns:turn.example.org:5349?transport=tcp'
//   supabase secrets set TURN_AUTH_SECRET='<mismo static-auth-secret de coturn>'
//   # opcional: supabase secrets set TURN_TTL_SECONDS=600

import { createClient } from 'npm:@supabase/supabase-js@2';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

/// URLs del TURN, separadas por comas (soporta udp/tcp/tls).
const TURN_URLS = Deno.env.get('TURN_URLS') ?? '';
/// Secreto compartido con coturn (`static-auth-secret`).
const TURN_AUTH_SECRET = Deno.env.get('TURN_AUTH_SECRET') ?? '';

/// Vida de las credenciales, en segundos (10 min por defecto; acotado).
const TTL_DEFAULT = 600;
const TTL_MIN = 60;
const TTL_MAX = 3600;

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

function ttlSeconds(): number {
  const raw = Number(Deno.env.get('TURN_TTL_SECONDS') ?? TTL_DEFAULT);
  if (!Number.isFinite(raw)) {
    return TTL_DEFAULT;
  }
  return Math.min(TTL_MAX, Math.max(TTL_MIN, Math.trunc(raw)));
}

/// `base64(HMAC-SHA1(secreto, mensaje))`, el formato que valida coturn.
async function hmacSha1Base64(secret: string, message: string): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-1' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign('HMAC', key, encoder.encode(message));
  return btoa(String.fromCharCode(...new Uint8Array(signature)));
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS });
  }
  if (req.method !== 'POST') {
    return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
  }
  // Sin configuración no hay TURN: la app sigue con STUN (peor NAT cubierto
  // solo en redes favorables). Se distingue de un error real.
  if (!TURN_URLS || !TURN_AUTH_SECRET) {
    return json({ error: 'NOT_CONFIGURED' }, 503);
  }

  try {
    // 1) Identidad de sesión desde el JWT, NUNCA del cuerpo.
    const authHeader = req.headers.get('Authorization') ?? '';
    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData?.user) {
      return json({ error: 'NO_SESSION' }, 401);
    }
    const authUserId = userData.user.id;

    // 2) Solo usuarios con dispositivo enrolado (alta firmada de T4).
    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY);
    const { data: device, error: deviceError } = await admin
      .from('devices')
      .select('device_id')
      .eq('auth_user_id', authUserId)
      .maybeSingle();
    if (deviceError) {
      console.error('turn-credentials: lectura de devices falló', deviceError);
      return json({ error: 'STORAGE' }, 500);
    }
    if (!device) {
      return json({ error: 'NOT_ENROLLED' }, 403);
    }

    // 3) Credencial temporal: expiración en el nombre + firma HMAC-SHA1.
    const ttl = ttlSeconds();
    const expiresAtUnix = Math.floor(Date.now() / 1000) + ttl;
    const username = `${expiresAtUnix}:${authUserId}`;
    const credential = await hmacSha1Base64(TURN_AUTH_SECRET, username);

    const urls = TURN_URLS.split(',')
      .map((url) => url.trim())
      .filter((url) => url.length > 0);

    return json({
      v: 1,
      urls,
      username,
      credential,
      ttl,
      expiresAt: new Date(expiresAtUnix * 1000).toISOString(),
    });
  } catch (error) {
    console.error('turn-credentials: error inesperado', error);
    return json({ error: 'BAD_REQUEST' }, 400);
  }
});
