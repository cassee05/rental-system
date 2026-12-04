// Stripe calls this after payment. Deploy with:  supabase functions deploy stripe-webhook --no-verify-jwt
import Stripe from "https://esm.sh/stripe@14?target=denonext";
import { admin, bookingHtml, sendMail } from "../_shared/mail.ts";

const stripe = new Stripe(Deno.env.get("STRIPE_SECRET_KEY")!, { httpClient: Stripe.createFetchHttpClient() });
const crypto = Stripe.createSubtleCryptoProvider();

Deno.serve(async (req) => {
  const sig = req.headers.get("stripe-signature");
  const body = await req.text();
  let event: Stripe.Event;
  try {
    event = await stripe.webhooks.constructEventAsync(body, sig!, Deno.env.get("STRIPE_WEBHOOK_SECRET")!, undefined, crypto);
  } catch {
    return new Response("Bad signature", { status: 400 });
  }

  if (event.type === "checkout.session.completed") {
    const session = event.data.object as Stripe.Checkout.Session;
    const id = session.metadata?.booking_id;
    if (id && session.payment_status === "paid") {
      const db = admin();
      const { data: b } = await db.from("bookings").select("*").eq("id", id).single();
      if (b && !b.deposit_paid && session.amount_total === Math.round(Number(b.deposit) * 100)) {
        const status = b.status === "pending" ? "confirmed" : b.status;   // a paid deposit confirms the booking
        const { data: nb } = await db.from("bookings").update({ deposit_paid: true, status }).eq("id", id).select().single();
        const { data: st } = await db.from("settings").select("currency").eq("id", 1).single();
        await db.from("receipts").insert({
          number: `R-${nb.code}`, booking_id: nb.id, user_id: nb.user_id, amount: nb.deposit,
          currency: st?.currency ?? "PHP", method: "card",
          stripe_payment_intent: typeof session.payment_intent === "string" ? session.payment_intent : null,
        });
        const owner = Deno.env.get("OWNER_EMAIL");
        await sendMail([nb.email].filter(Boolean), `Deposit received: ${nb.code}`, bookingHtml(nb, "Deposit received, thank you", `Your receipt number is R-${nb.code}. You can view it in your account.`));
        if (owner) await sendMail([owner], `Deposit paid ${nb.code}`, bookingHtml(nb, "Deposit paid"));
      }
    }
  }
  return new Response("ok", { status: 200 });
});
