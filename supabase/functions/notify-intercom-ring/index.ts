import "jsr:@supabase/functions-js/edge-runtime.d.ts";

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === "string"
    ? new TextEncoder().encode(input)
    : input;
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const cleaned = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const binary = atob(cleaned);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

async function getGoogleAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64UrlEncode(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const signingInput = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(sa.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(signingInput),
  );
  const jwt = `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;

  const tokenResp = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!tokenResp.ok) {
    throw new Error(`OAuth token error ${tokenResp.status}`);
  }
  const tokenJson = await tokenResp.json();
  return tokenJson.access_token as string;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      },
    });
  }

  try {
    const body = await req.json();
    const deviceId = String(body.device_id ?? "").trim().toUpperCase();
    const deviceName = String(body.device_name ?? deviceId).trim();
    const eventType = String(body.event_type ?? "ring").trim();
    const imageUrl = typeof body.image_url === "string" ? body.image_url.trim() : "";

    if (!deviceId) {
      return new Response(JSON.stringify({ ok: false, error: "device_id required" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }

    const saRaw = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
    if (!saRaw || saRaw.trim().length < 20) {
      return new Response(JSON.stringify({ ok: true, sent: 0, skipped: "fcm_not_configured" }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const tokensResp = await fetch(
      `${supabaseUrl}/rest/v1/device_push_tokens?select=fcm_token&device_id=eq.${encodeURIComponent(deviceId)}`,
      {
        headers: {
          apikey: serviceKey,
          Authorization: `Bearer ${serviceKey}`,
        },
      },
    );
    if (!tokensResp.ok) {
      throw new Error(`Token query failed ${tokensResp.status}`);
    }

    const rows = (await tokensResp.json()) as Array<{ fcm_token: string }>;
    if (!rows || rows.length === 0) {
      return new Response(JSON.stringify({ ok: true, sent: 0, skipped: "no_tokens" }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    const sa = JSON.parse(saRaw) as ServiceAccount;
    const accessToken = await getGoogleAccessToken(sa);
    const fcmEndpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

    const title = eventType === "ring"
      ? `${deviceName} - ktoś dzwoni!`
      : `${deviceName} - nowe zdjęcie`;
    const textBody = eventType === "ring"
      ? "Kliknij, aby otworzyć podgląd na żywo z domofonu."
      : "Zapisano nowe ujęcie z kamery.";

    let sent = 0;
    const invalidTokens: string[] = [];

    for (const row of rows) {
      const token = row.fcm_token;
      const notification: Record<string, string> = { title, body: textBody };
      if (imageUrl) {
        notification.image = imageUrl;
      }

      const payload = {
        message: {
          token,
          notification,
          data: {
            device_id: deviceId,
            device_type: "intercom_cam",
            event_type: eventType,
            image_url: imageUrl,
          },
          android: {
            priority: "high",
            notification: {
              channel_id: "swgt_intercom_ring",
              sound: "default",
            },
          },
        },
      };

      const pushResp = await fetch(fcmEndpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
      });

      if (pushResp.ok) {
        sent++;
      } else {
        const errText = await pushResp.text();
        if (errText.includes("UNREGISTERED") || pushResp.status === 404) {
          invalidTokens.push(token);
        }
      }
    }

    for (const bad of invalidTokens) {
      await fetch(
        `${supabaseUrl}/rest/v1/device_push_tokens?device_id=eq.${encodeURIComponent(deviceId)}&fcm_token=eq.${encodeURIComponent(bad)}`,
        {
          method: "DELETE",
          headers: {
            apikey: serviceKey,
            Authorization: `Bearer ${serviceKey}`,
          },
        },
      );
    }

    return new Response(JSON.stringify({ ok: true, sent, pruned: invalidTokens.length }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(JSON.stringify({ ok: false, error: String(err) }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
