// Creates a Stripe Checkout page for the booking deposit. Deploy with JWT verification ON.
// Body: { booking_id }  ->  { url }
import Stripe from "https://esm.sh/stripe@14?target=denonext";
import { admin, asUser, cors, json } from "../_shared/mail.ts";

const stripe = new Stripe(Deno.env.get("STRIPE_SECRET_KEY")!, { httpClient: Stripe.createFetchHttpClient() });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const { booking_id } = await req.json();
    // Only returns the caller's own booking, because of row level security.
    const { data: b } = await asUser(req).from("bookings").select("*").eq("id", booking_id).maybeSingle();
    if (!b) return json({ error: "Not found" }, 404);
    if (b.deposit_paid) return json({ error: "Already paid" }, 400);
    if (b.status === "cancelled") return json({ error: "Booking is cancelled" }, 400);

    const { data: s } = await admin().from("settings").select("currency").eq("id", 1).single();
    const site = Deno.env.get("SITE_URL")!;   // fixed on the server, so no open redirect
    const session = await stripe.checkout.sessions.create({
      mode: "payment",
      line_items: [{
        quantity: 1,
        price_data: {
          currency: String(s?.currency ?? "usd").toLowerCase(),
          unit_amount: Math.round(Number(b.deposit) * 100),   // zero-decimal currencies need different math
          product_data: { name: `Deposit ${b.code}: ${b.qty} × ${b.item_name}` },
        },
      }],
      customer_email: b.email || undefined,
      metadata: { booking_id: b.id },
      success_url: `${site}/?paid=${b.code}`,
      cancel_url: `${site}/?cancelled=${b.code}`,
    });
    await admin().from("bookings").update({ stripe_session_id: session.id }).eq("id", b.id);
    return json({ url: session.url });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
