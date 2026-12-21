// notify — sends an FCM push for each new notifications row (CI-05, SDS 2.5 / 3.3 FR-20 step 6).
// Trigger: Database Webhook on public.notifications INSERT -> POST this function with header
//   x-webhook-secret: <NOTIFY_WEBHOOK_SECRET>
// Secrets: NOTIFY_WEBHOOK_SECRET, FCM_SERVICE_ACCOUNT (the Firebase service-account JSON, as one line).
// The in-app list and Realtime still work if a push is lost, so failures are logged, not retried.
import { createClient } from 'npm:@supabase/supabase-js@2';

// Server key. Supabase retires the legacy service_role key in early 2027, so prefer a new secret key:
// VANQ_SECRET_KEY (a function secret you can set to an sb_secret_... key), then the platform's SUPABASE_SECRET_KEYS,
// then the legacy SUPABASE_SERVICE_ROLE_KEY. Never sent to the app.
function serverKey(): string {
  const own = Deno.env.get('VANQ_SECRET_KEY');
  if (own) return own;
  try {
    const keys = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}');
    if (typeof keys?.default === 'string' && keys.default) return keys.default;
  } catch {
    // not provided on this project
  }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
}

const admin = createClient(Deno.env.get('SUPABASE_URL')!, serverKey(), {
  auth: { persistSession: false },
});
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const b64url = (data: ArrayBuffer | string) =>
  btoa(typeof data === 'string' ? data : String.fromCharCode(...new Uint8Array(data)))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

let tokenCache: { token: string; exp: number } | null = null;
async function googleAccessToken(sa: { client_email: string; private_key: string }): Promise<string> {
  if (tokenCache && tokenCache.exp > Date.now() + 60_000) return tokenCache.token;
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64url(JSON.stringify({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claim}`));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${header}.${claim}.${b64url(sig)}`,
    }),
  });
  if (!res.ok) throw new Error(`token ${res.status}`);
  const data = await res.json();
  tokenCache = { token: data.access_token, exp: Date.now() + data.expires_in * 1000 };
  return data.access_token;
}

Deno.serve(async (req) => {
  const secret = Deno.env.get('NOTIFY_WEBHOOK_SECRET');
  if (!secret || req.headers.get('x-webhook-secret') !== secret) return json(401, { error: 'unauthorised' });

  const payload = await req.json().catch(() => null);
  const record = payload?.record;
  if (payload?.type !== 'INSERT' || payload?.table !== 'notifications' || !record?.user_id) {
    return json(200, { skipped: true });
  }

  const { data: profile } = await admin.from('profiles').select('fcm_token').eq('user_id', record.user_id).maybeSingle();
  if (!profile?.fcm_token) return json(200, { sent: false, reason: 'no_token' });

  const saJson = Deno.env.get('FCM_SERVICE_ACCOUNT');
  if (!saJson) {
    console.error('FCM_SERVICE_ACCOUNT is not set');
    return json(200, { sent: false, reason: 'not_configured' });
  }
  const sa = JSON.parse(saJson);
  try {
    const token = await googleAccessToken(sa);
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        message: {
          token: profile.fcm_token,
          // Title only: never IC or document data (PDPA, SDS 4.3).
          notification: { title: 'VanQ', body: record.title },
          data: { type: String(record.type), booking_id: String(record.booking_id ?? '') },
          android: { priority: 'high' },
        },
      }),
    });
    if (res.status === 404 || res.status === 400) {
      // Token no longer valid (app reinstalled): clear it so we stop trying.
      await admin.from('profiles').update({ fcm_token: null }).eq('user_id', record.user_id);
    }
    if (!res.ok) console.error('fcm send failed', res.status, (await res.text()).slice(0, 200));
    return json(200, { sent: res.ok });
  } catch (e) {
    console.error('notify failed', String(e));
    return json(200, { sent: false });
  }
});
