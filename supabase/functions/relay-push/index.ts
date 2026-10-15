// 0025 · Edge Function: aviso push ciego (FCM) cuando entra un sobre.
//
// Por qué existe: con la app cerrada no hay proceso que consulte el relay, así
// que el mensaje se queda en el buzón sin que nadie se entere. Esta función es
// la que avisa al dispositivo.
//
// Qué hace y qué NO hace:
//   - Lee el sobre recién insertado (payload del trigger) y busca los tokens FCM
//     de los dispositivos de ese buzón (`recipient_hint`).
//   - Envía un aviso **genérico** según el tipo de sobre (`kind`, C8.1):
//     mensaje ("Tenés un mensaje nuevo") o llamada ("Llamada entrante"). El
//     relay es ciego: no conoce el contenido ni el remitente; `kind` es solo
//     etiqueta de enrutamiento.
//   - NO descifra nada, NO guarda contenido, NO lee el payload del sobre.
//
// Despliegue:
//   supabase functions deploy relay-push --no-verify-jwt
//   supabase secrets set FCM_SERVICE_ACCOUNT='<json de la cuenta de servicio>'
//   supabase secrets set RELAY_PUSH_WEBHOOK_SECRET='<secreto propio>'
//
// Disparo: trigger `relay_push_on_envelope` (AFTER INSERT en `public.envelopes`)
// → `net.http_post` (pg_net) → POST a esta función con la cabecera
//   Authorization: Bearer <RELAY_PUSH_WEBHOOK_SECRET>
// El secreto vive en Vault (`relay_push_webhook_secret`) y en los secretos de
// esta función. Al no ser un JWT, la función se despliega con `--no-verify-jwt`
// y valida ella misma el secreto.

import { createClient } from 'npm:@supabase/supabase-js@2';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

/// Secreto **propio** del webhook: lo manda el trigger (`relay_push_notify`) y
/// lo valida esta función. No es el `service_role`, para no exponer una
/// credencial administrativa. La función se despliega con `--no-verify-jwt`.
const WEBHOOK_SECRET = Deno.env.get('RELAY_PUSH_WEBHOOK_SECRET');

const FCM_SERVICE_ACCOUNT = Deno.env.get('FCM_SERVICE_ACCOUNT');

/// Canal Android del aviso en segundo plano: con sonido, para que se note.
const PUSH_CHANNEL_ID = 'qbola_push';

/// Canal Android de **llamada entrante** (C8.3a): la app lo crea con el tono
/// propio de Qbolá y vibración, así la llamada **suena como llamada** y no como
/// un aviso cualquiera. Debe coincidir con `AppNotifications.incomingCallChannelId`.
const CALL_CHANNEL_ID = 'qbola_incoming_call';

/// Tipo de sobre (C8.1): `msg` = mensaje, `call` = señalización de llamada.
/// Ausente o desconocido se trata como `msg` para no cambiar el flujo actual.
const ENVELOPE_KIND_MESSAGE = 'msg';
const ENVELOPE_KIND_CALL = 'call';

/// Contenido del aviso según el tipo de sobre. El relay sigue **ciego**: aquí
/// no hay contenido ni remitente, solo la etiqueta de enrutamiento `kind`.
interface PushContent {
  title: string;
  body: string;
  type: string;
  tag: string;
  channelId: string;
}

function pushContentFor(kind: string): PushContent {
  if (kind === ENVELOPE_KIND_CALL) {
    return {
      title: 'Qbolá',
      body: 'Llamada entrante',
      type: 'call',
      tag: 'qbola-call',
      channelId: CALL_CHANNEL_ID,
    };
  }
  return {
    title: 'Qbolá',
    body: 'Tenés un mensaje nuevo',
    type: 'message',
    tag: 'qbola-message',
    channelId: PUSH_CHANNEL_ID,
  };
}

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

// PostgREST representa `bytea` como `\x` + hex. El trigger lo entrega igual.
function normalizeBytea(value: unknown): string | null {
  if (typeof value !== 'string') {
    return null;
  }
  const hex = value.startsWith('\\x') ? value.slice(2) : value;
  if (!/^[0-9a-fA-F]{32}$/.test(hex)) {
    return null;
  }
  return `\\x${hex.toLowerCase()}`;
}

// --- JWT RS256 con WebCrypto (sin dependencias npm) -------------------------
//
// FCM HTTP v1 exige un OAuth2 token firmado con la cuenta de servicio. Se firma
// el JWT con `crypto.subtle`, que ya trae Deno, y se canjea por el access token.
// (Antes se usaba `google-auth-library`; se quitó para no depender de npm.)

function base64Url(bytes: Uint8Array): string {
  let bin = '';
  for (let i = 0; i < bytes.length; i++) {
    bin += String.fromCharCode(bytes[i]);
  }
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/** Convierte una clave PEM PKCS#8 (`-----BEGIN PRIVATE KEY-----`) a bytes. */
function pemToPkcs8(pem: string): Uint8Array {
  const body = pem
    .replace('-----BEGIN PRIVATE KEY-----', '')
    .replace('-----END PRIVATE KEY-----', '')
    .replace(/\s+/g, '');
  const raw = atob(body);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) {
    out[i] = raw.charCodeAt(i);
  }
  return out;
}

// Token de acceso para la API HTTP v1 de FCM, con la cuenta de servicio.
async function fcmAccessToken(): Promise<string> {
  const sa = JSON.parse(FCM_SERVICE_ACCOUNT!);
  const enc = new TextEncoder();
  const now = Math.floor(Date.now() / 1000);
  const unsigned =
    base64Url(enc.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))) +
    '.' +
    base64Url(
      enc.encode(
        JSON.stringify({
          iss: sa.client_email,
          scope: 'https://www.googleapis.com/auth/firebase.messaging',
          aud: 'https://oauth2.googleapis.com/token',
          iat: now,
          exp: now + 3600,
        }),
      ),
    );

  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToPkcs8(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    enc.encode(unsigned),
  );
  const assertion = `${unsigned}.${base64Url(new Uint8Array(signature))}`;

  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }).toString(),
  });
  if (!response.ok) {
    throw new Error(`token FCM ${response.status}: ${await response.text()}`);
  }
  const data = await response.json();
  if (!data.access_token) {
    throw new Error('sin access_token');
  }
  return data.access_token as string;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS });
  }
  if (req.method !== 'POST') {
    return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
  }

  // Solo el trigger de la base (`relay_push_notify`) puede invocar esta función:
  // valida el secreto propio del webhook (no el `service_role`).
  const auth = req.headers.get('Authorization') ?? '';
  if (!WEBHOOK_SECRET || auth !== `Bearer ${WEBHOOK_SECRET}`) {
    return json({ error: 'FORBIDDEN' }, 403);
  }
  if (!FCM_SERVICE_ACCOUNT) {
    return json({ error: 'NOT_CONFIGURED' }, 503);
  }

  try {
    const body = await req.json().catch(() => ({}));
    const recipientHint = normalizeBytea(body?.record?.recipient_hint);
    if (!recipientHint) {
      return json({ skipped: 'NO_RECIPIENT' }, 200);
    }

    // C8.1 · El sobre puede ser un mensaje (`msg`) o una llamada (`call`). Un
    // valor ausente o desconocido se trata como mensaje (compatibilidad).
    const kind = typeof body?.record?.kind === 'string'
      ? body.record.kind
      : ENVELOPE_KIND_MESSAGE;
    const content = pushContentFor(kind);

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY);

    // Dispositivos de ese buzón con token de aviso.
    const { data: devices, error } = await admin
      .from('devices')
      .select('push_token')
      .eq('recipient_hint', recipientHint)
      .not('push_token', 'is', null);
    if (error) {
      console.error('relay-push: lectura de devices falló', error);
      return json({ error: 'STORAGE' }, 500);
    }

    const tokens = (devices ?? [])
      .map((row) => row.push_token as string | null)
      .filter((token): token is string => !!token);
    if (tokens.length === 0) {
      return json({ sent: 0, reason: 'NO_TOKENS' }, 200);
    }

    const accessToken = await fcmAccessToken();
    const projectId = JSON.parse(FCM_SERVICE_ACCOUNT!).project_id;

    // C8.3b · Una **llamada** se envía *data-only*: Android NO pinta nada por su
    // cuenta; despierta a la app en segundo plano, que arma la notificación de
    // llamada (pantalla completa + Aceptar/Rechazar, con el tono de Qbolá). Un
    // `notification` normal solo mostraría un aviso silencioso e inaceptable.
    // Un **mensaje** sigue como `notification` (aviso genérico del sistema).
    const isCall = kind === ENVELOPE_KIND_CALL;

    let sent = 0;
    for (const token of tokens) {
      const message = isCall
        ? {
            token,
            data: { type: content.type },
            android: { priority: 'high', ttl: '60s' },
            // iOS: un data-only con la app cerrada no es fiable; allí se pide
            // un aviso visible normal.
            apns: {
              payload: {
                aps: {
                  alert: { title: content.title, body: content.body },
                  sound: 'default',
                  badge: 1,
                },
              },
            },
          }
        : {
            token,
            notification: {
              title: content.title,
              body: content.body,
            },
            data: { type: content.type },
            android: {
              priority: 'high',
              notification: {
                channel_id: content.channelId,
                tag: content.tag,
              },
            },
            apns: {
              payload: { aps: { badge: 1, sound: 'default' } },
            },
          };

      const response = await fetch(
        `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${accessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ message }),
        },
      );
      if (response.ok) {
        sent += 1;
        continue;
      }
      // Token muerto (app desinstalada, reinstalada…): se limpia.
      const detail = await response.text().catch(() => '');
      if (detail.includes('UNREGISTERED') || detail.includes('NOT_FOUND')) {
        await admin
          .from('devices')
          .update({ push_token: null, push_token_at: null })
          .eq('push_token', token);
      } else {
        console.error('relay-push: FCM rechazó el envío', response.status, detail);
      }
    }

    return json({ sent, total: tokens.length }, 200);
  } catch (error) {
    console.error('relay-push: error inesperado', error);
    return json({ error: 'UNEXPECTED' }, 500);
  }
});
