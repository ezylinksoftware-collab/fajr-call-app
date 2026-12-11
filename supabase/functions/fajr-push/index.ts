// Ezy Fajrcall push sender. Called every 30 s by pg_cron (see fajr_v13.sql).
// Finds friends whose turn has come (owner missed Fajr) and sends them a
// high-priority FCM data message, which rings a loud alarm on their phone
// even when the app is closed. Also sends "stop" once the owner wakes up.
//
// Secret needed (Supabase > Edge Functions > Secrets):
//   FCM_SERVICE_ACCOUNT = the whole JSON of the Firebase service account key.
import { createClient } from "jsr:@supabase/supabase-js@2";

type Item = {
  kind: "alert" | "stop" | "ack";
  buddy_code: string;
  token: string;
  owner_code: string;
  owner_name: string;
  owner_phone: string;
  day: number;
  rank: number;
};

// Day numbers: Fajr yyyymmdd, test 3xxxxxxx, Sahar 4xxxxxxx, Tahajjud 5xxxxxxx.
const forKind = (day: number) =>
  day >= 50000000 ? ["தஹஜ்ஜுத்துக்கு", "for Tahajjud"]
  : day >= 40000000 ? ["சஹருக்கு", "for Sahar"]
  : ["ஃபஜருக்கு", "for Fajr"];

const b64url = (data: ArrayBuffer | string) => {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

let cachedToken: { value: string; exp: number } | null = null;

async function googleAccessToken(sa: { client_email: string; private_key: string }) {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.exp > now + 60) return cachedToken.value;
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`));
  const jwt = `${header}.${claims}.${b64url(sig)}`;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${jwt}`,
  });
  const j = await res.json();
  if (!res.ok) throw new Error(`google token: ${JSON.stringify(j)}`);
  cachedToken = { value: j.access_token, exp: now + (j.expires_in ?? 3600) };
  return cachedToken.value;
}

Deno.serve(async () => {
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!raw) return new Response("FCM_SERVICE_ACCOUNT secret missing", { status: 500 });
  const sa = JSON.parse(raw);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  const { data, error } = await db.rpc("fajr_due_pushes");
  if (error) return new Response(`due: ${error.message}`, { status: 500 });
  const items = (data ?? []) as Item[];
  if (items.length === 0) return new Response("nothing due");

  const access = await googleAccessToken(sa);
  const sent: Item[] = [];
  for (const it of items) {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token: it.token,
          // Data only: the app itself rings a loud alarm (works when closed).
          // "ack" = another companion is calling: same as stop for the app.
          data: {
            kind: it.kind === "alert" ? "alert" : "stop",
            reason: it.kind === "ack" ? "ack" : it.kind === "stop" ? "awake" : "",
            code: it.owner_code,
            name: it.owner_name ?? "",
            phone: it.owner_phone ?? "",
            day: String(it.day),
            rank: String(it.rank),
          },
          android: it.kind === "alert"
            ? {
                priority: "HIGH",
                ttl: "900s",
                // Shown by Android itself (loud alarm channel) even if the app
                // cannot start; the app also rings its full-screen alarm.
                notification: {
                  channel_id: "buddy_alarm",
                  tag: `buddy-${it.owner_code}-${it.day}`,
                  title: `🚨 ${it.owner_name || it.owner_code} ${forKind(it.day)[0]} எழவில்லை! / has not woken up ${forKind(it.day)[1]}!`,
                  body: "இப்போதே கால் செய்து எழுப்புங்கள். Call now and wake them up.",
                  notification_priority: "PRIORITY_MAX",
                  visibility: "PUBLIC",
                  default_vibrate_timings: true,
                  default_sound: false,
                },
              }
            : { priority: "HIGH", ttl: "900s" },
        },
      }),
    });
    if (res.ok) {
      sent.push(it);
    } else {
      const body = await res.text();
      console.error("fcm", it.buddy_code, res.status, body);
      if (res.status === 404 || body.includes("UNREGISTERED")) {
        await db.rpc("fajr_clear_token", { p_token: it.token });
        sent.push(it); // do not retry a dead token forever
      }
    }
  }
  if (sent.length) {
    await db.rpc("fajr_mark_pushed", {
      p_items: sent.map(({ kind, buddy_code, owner_code, day }) => ({ kind, buddy_code, owner_code, day })),
    });
  }
  return new Response(`sent ${sent.length}/${items.length}`);
});
