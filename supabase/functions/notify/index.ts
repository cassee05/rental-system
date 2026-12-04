// Sends booking emails. Deploy with JWT verification ON (default).
// Body: { booking_id, event: "created" | "status" }
import { admin, asUser, bookingHtml, cors, json, sendMail } from "../_shared/mail.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const { booking_id, event } = await req.json();
    const db = asUser(req);
    const { data: auth } = await db.auth.getUser();
    const uid = auth.user?.id;
    if (!uid) return json({ error: "Not logged in" }, 401);

    // Row level security means this only returns the caller's booking (or any booking for owners).
    const { data: b } = await db.from("bookings").select("*").eq("id", booking_id).maybeSingle();
    if (!b) return json({ error: "Not found" }, 404);

    const { data: s } = await admin().from("settings").select("pay_text").eq("id", 1).single();
    const owner = Deno.env.get("OWNER_EMAIL");

    if (event === "created") {
      if (Date.now() - new Date(b.created_at).getTime() > 10 * 60 * 1000) return json({ error: "Too late" }, 400);
      await sendMail([b.email].filter(Boolean), `Booking received: ${b.code}`, bookingHtml(b, "Booking received", s?.pay_text));
      if (owner) await sendMail([owner], `New booking ${b.code}`, bookingHtml(b, "New booking"));
    } else if (event === "status") {
      const { data: me } = await db.from("profiles").select("role").eq("id", uid).single();
      if (me?.role !== "owner") return json({ error: "Owner only" }, 403);
      await sendMail([b.email].filter(Boolean), `Booking ${b.code} is ${b.status}`, bookingHtml(b, `Your booking is ${b.status}`));
    } else {
      return json({ error: "Unknown event" }, 400);
    }
    return json({ ok: true });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
