# Deploy guide: start here

## What is in this zip
| Folder or file | What it is |
|---|---|
| `site/` | The finished website. Upload this folder as is. It is also an installable phone app (manifest, icons, offline copy). |
| `supabase/` + `client-api.js` | The real backend: shared database, Google and email accounts, owner and customer permissions, deposits, receipts, emails. |
| `README.md` | Step-by-step backend setup, the owner and customer flow, tests, costs. |
| `.env.example` | The secrets you will need. |

## Be clear about what works today
- **`site/` on its own works right away as a demo.** Accounts, bookings and receipts are saved inside each visitor's own browser. Two phones will NOT see each other's bookings. Use it to show clients and to try the screens.
- **The shared, real version needs the backend connected.** The backend files are written but not yet run, and the website is not yet wired to them. That connection is the one job left before real customers can book from their own phones. Do it in a test project first.
- Google (Gmail) sign-in, card payments and emails only work after the backend is set up.

## Deploy in 3 stages

**Stage 1: put the demo online (15 minutes)**
1. Create a free account on Netlify (or Cloudflare Pages, or Vercel).
2. Drag the `site/` folder onto the Netlify "Deploy" box.
3. Open the link on your phone and choose "Add to Home Screen" to install it as an app.
4. Optional: connect your own domain name.

**Stage 2: backend in a test project (an afternoon)**
Follow `README.md`: create the Supabase project, run `supabase/schema.sql`, deploy the three functions, set up Stripe in test mode and a Resend sender, and turn on Google sign-in. Make yourself the owner with the SQL line at the bottom of `schema.sql`.

**Stage 3: connect the site and go live**
Replace the demo's saved-in-browser data with the calls in `client-api.js` (the table in `README.md` lists each one). Test with the checklist in `README.md`, then switch Stripe to live mode and point your real domain at the site.

## My suggestions
1. **Choose one niche first.** For example, scooter and bike rental for tourists, or party equipment. Set it up with the matching template and sell that, not "a booking system for everything".
2. **Find one pilot business.** Offer them a free or discounted setup for honest feedback and a testimonial. Real use will show gaps no preview can.
3. **Keep one project per client.** One Supabase project and one site copy each. It keeps data separate and is simple to run.
4. **Pick the payment provider for your country.** Stripe covers many countries. Where it does not cover your local e-wallets, use a local provider (in the Philippines, PayMongo for GCash, Maya and cards). The code follows the same pattern.
5. **Add the legal pages before taking real money:** terms, privacy policy and refund policy. Never store card details yourself, the payment provider's page does that.
6. **Price it simply.** A one-time setup fee plus a small monthly fee for hosting and support is easiest to explain.
7. **Back up and watch it.** Turn on Supabase backups and keep your test project for trying changes before they reach a client.

I can do the Stage 3 connection for you once you have a Supabase project: send me the project URL and the public (anon) key. Do not send the service role key or any secret keys.
