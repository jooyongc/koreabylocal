// 새 secret 키(sb_secret_) 우선, 없으면 기존 service_role 키. 기존 키는 Supabase 에서 곧 종료됨.
export function serviceKey(): string {
  try {
    const k = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}")?.default;
    if (typeof k === "string" && k.startsWith("sb_secret_")) return k;
  } catch { /* fall back */ }
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!legacy) throw new Error("no service key");
  return legacy;
}
