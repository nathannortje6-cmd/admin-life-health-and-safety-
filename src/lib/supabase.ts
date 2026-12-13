import { createClient } from "@supabase/supabase-js";

// Dedicated People & Safety Supabase project.
// The publishable key is safe for browser use when database RLS is correctly configured.
// Never place a Supabase secret/service-role key in this file.
const url = "https://gxxjdzlbeucuoqelkmwo.supabase.co";
const key = "sb_publishable_o_gT0M7apmSRyeL27dwi7Q_F6wJiavS";

export const hasSupabaseConfig = Boolean(url && key);
export const supabase = createClient(url, key, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
});
