// switche-pas: the one endpoint the site talks to.
//   GET                        -> the upcoming outings (counts only)
//   POST {op:"go", ...}        -> put someone on the list
//   POST {op:"mine", jeton}    -> that person's own state
//   POST {op:"cancel", jeton}  -> take them off and delete their row
//   POST {op:"invite", code}   -> is this link real, and is its sender learning?
//   POST {op:"suivi"}          -> counts now and on the last few mornings
//   POST {op:"admin", action, data} + x-op-key -> operator page
import { createClient } from "jsr:@supabase/supabase-js@2";

const cors: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "content-type, x-op-key",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const text = (v: unknown, max: number) => (typeof v === "string" ? v.slice(0, max) : "");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
  const call = async (fn: string, args?: Record<string, unknown>) => {
    const { data, error } = await db.rpc(fn, args);
    if (error) {
      console.error(fn, error.code);
      return json({ ok: false, raison: "serveur" }, 500);
    }
    return json(data);
  };

  if (req.method === "GET") return await call("sp_next");
  if (req.method !== "POST") return json({ ok: false, raison: "methode" }, 405);

  let b: Record<string, unknown>;
  try {
    b = await req.json();
    if (!b || typeof b !== "object") throw 0;
  } catch {
    return json({ ok: false, raison: "json" }, 400);
  }

  switch (b.op) {
    case "go": {
      // A filled honeypot gets a plausible answer and no row.
      if (text(b.site, 200)) return json({ ok: false, raison: "doucement" });
      const outing = text(b.sortie, 40);
      if (!UUID.test(outing)) return json({ ok: false, raison: "ferme" });
      return await call("sp_go", {
        p_outing: outing,
        p_cote: text(b.cote, 10),
        p_prenom: text(b.prenom, 60),
        p_courriel: text(b.courriel, 300),
        p_adulte: b.adulte === true,
        p_avec: text(b.avec, 20),
      });
    }
    case "mine":
    case "cancel": {
      const jeton = text(b.jeton, 40);
      if (!UUID.test(jeton)) return json({ ok: false, raison: "inconnu" });
      return await call(b.op === "mine" ? "sp_mine" : "sp_cancel", { p_jeton: jeton });
    }
    case "invite":
      return await call("sp_invite", { p_code: text(b.code, 20) });
    case "suivi":
      return await call("sp_suivi");
    case "admin": {
      const key = req.headers.get("x-op-key") ?? "";
      if (!key) return json({ ok: false, raison: "cle" }, 401);
      return await call("sp_admin", {
        p_key: key,
        p_action: text(b.action, 20),
        p: b.data && typeof b.data === "object" ? b.data : {},
      });
    }
  }
  return json({ ok: false, raison: "op" }, 400);
});
