// TEMPORAL: escucha el canal `qbola-mail` e informa cada poke recibido.
// Sirve para verificar, desde fuera de la app, que el EMISOR publica el poke
// tras depositar (prueba independiente del logcat).
// Uso: node tool/relay_realtime_watch.mjs

import { createClient } from '@supabase/supabase-js';

const URL = process.env.SUPABASE_URL ?? 'https://fuwxnprnfwhwkewbffov.supabase.co';
const ANON =
  process.env.SUPABASE_ANON_KEY ??
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ1d3hucHJuZndod2tld2JmZm92Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTEyMzU4OTEsImV4cCI6MjEwNjgxMTg5MX0.bntoLDsG6xlpdBk99Azg43E4c1M-eteQBrIdd9UGs0w';

const stamp = () => new Date().toISOString().substring(11, 19);

async function main() {
  const c = createClient(URL, ANON);
  await c.auth.signInAnonymously();
  const ch = c.channel('qbola-mail');
  ch.on('broadcast', { event: 'mail' }, () => {
    console.log(`${stamp()} POKE RECIBIDO en qbola-mail`);
  });
  await new Promise((resolve) => {
    ch.subscribe((status, err) => {
      console.log(`${stamp()} watcher status=${status}${err ? ` err=${err}` : ''}`);
      if (status === 'SUBSCRIBED') resolve();
    });
    setTimeout(resolve, 8000);
  });
  console.log(`${stamp()} escuchando... (Ctrl+C para salir)`);
}

main().catch((e) => {
  console.error('ERROR', e);
  process.exit(1);
});
