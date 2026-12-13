import { createClient } from "@supabase/supabase-js";

// Dedicated People & Safety Supabase project.
// The publishable key is safe for browser use when database RLS is correctly configured.
// Never place a Supabase secret/service-role key in this file.
const url = "https://gxxjdzlbeucuoqelkmwo.supabase.co";
const key = "sb_publishable_o_gT0M7apmSRyeL27dwi7Q_F6wJiavS";

// Report only successful writes (not ordinary reads) to the signed-in UI.
const writeRpcNames = new Set([
  "review_company_leave_request","accrue_employee_leave_hours",
  "create_company_invitation","company_set_member_role","company_remove_member","company_revoke_invitation",
  "platform_set_company_status","platform_set_member_role","platform_remove_member","platform_set_company_plan",
  "reserve_evidence_upload"
]);
const trackedFetch: typeof fetch = async (input, init) => {
  const response = await fetch(input, init);
  try {
    const requestUrl = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
    const method = (init?.method || (input instanceof Request ? input.method : "GET")).toUpperCase();
    const parsed = new URL(requestUrl, window.location.origin);
    const isTableWrite = parsed.pathname.startsWith("/rest/v1/") && !parsed.pathname.includes("/rpc/") && ["POST","PATCH","PUT","DELETE"].includes(method);
    const rpcName = parsed.pathname.match(/\/rest\/v1\/rpc\/([^/]+)/)?.[1];
    const isWriteRpc = Boolean(rpcName && writeRpcNames.has(decodeURIComponent(rpcName)) && method === "POST");
    const isEvidenceUpload = parsed.pathname.includes("/storage/v1/object/") && ["POST","PUT"].includes(method);
    if (isTableWrite || isWriteRpc || isEvidenceUpload) {
      window.dispatchEvent(new CustomEvent("admin-life-cloud-write", { detail: { status: response.ok ? "saved" : "failed" } }));
    }
  } catch { /* The save operation itself must never be affected by UI telemetry. */ }
  return response;
};

export const hasSupabaseConfig = Boolean(url && key);
export const supabase = createClient(url, key, {
  global: { fetch: trackedFetch },
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
});
