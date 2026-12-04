import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
export const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });

export const admin = () =>
  createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

// A client that acts as the calling user, so row level security applies.
export const asUser = (req: Request) =>
  createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });

export const esc = (s: unknown) =>
  String(s ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));

export async function sendMail(to: string[], subject: string, html: string) {
  const key = Deno.env.get("RESEND_API_KEY");
  if (!key || to.length === 0) return;
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      from: Deno.env.get("MAIL_FROM") ?? "Rentals <onboarding@resend.dev>",
      to, subject, html,
    }),
  });
  if (!res.ok) console.error("mail failed", await res.text());
}

// deno-lint-ignore no-explicit-any
export function bookingHtml(b: any, headline: string, note = "") {
  return `<div style="font-family:system-ui,sans-serif;max-width:520px">
<h2>${esc(headline)}</h2>
<p><b>Reference:</b> ${esc(b.code)}</p>
<p>${esc(b.qty)} × ${esc(b.item_name)}<br>${esc(b.start_date)} to ${esc(b.end_date)}</p>
<p>Total ${esc(b.total)} · Deposit ${esc(b.deposit)} (${b.deposit_paid ? "paid" : "due"})<br>Status: ${esc(b.status)}</p>
${note ? `<p>${esc(note)}</p>` : ""}</div>`;
}
