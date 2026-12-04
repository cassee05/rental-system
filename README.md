# Rental booking system: backend starter

A real backend for the booking site: shared database, accounts, owner and customer permissions, card payments for deposits, and confirmation emails.

**Status: written but not yet run.** It was prepared without access to a live Supabase, Stripe or Resend account, so test everything in a fresh project in test mode before charging anyone.

## What is in the package

| Path | What it does |
|---|---|
| `supabase/schema.sql` | Tables, the roles and permissions (row level security), the booking rules and server-side pricing |
| `supabase/functions/checkout` | Creates the Stripe payment page for a deposit |
| `supabase/functions/stripe-webhook` | Marks the deposit paid and confirms the booking after Stripe confirms payment |
| `supabase/functions/notify` | Sends booking emails to the customer and owner |
| `client-api.js` | Browser adapter that replaces the demo's saved-in-browser data |
| `site/index.html` | The current demo site (data saved in each browser only) |
| `.env.example` | The secrets you need |

One shop per project: each client you sell to gets their own Supabase project and their own copy of the site. This keeps their data fully separate and is the simplest thing to run.

## Setup (about 1 to 2 hours the first time)

1. **Supabase:** create a project at supabase.com. Open the SQL editor, paste `supabase/schema.sql`, run it.
2. **Auth:** Authentication, Providers: keep Email on and turn on "Confirm email". Under URL Configuration, set the Site URL to your website address.
3. **Stripe:** create an account, stay in test mode, copy the secret key. (Check which payment methods Stripe offers in your country. In the Philippines many shops use PayMongo for GCash, Maya and cards instead. The same pattern works: create a payment link, receive a webhook, mark the booking paid.)
4. **Resend:** create an account, verify your sending domain, copy the API key.
5. **Functions:** install the Supabase CLI, then:
   ```
   supabase login
   supabase link --project-ref YOUR_REF
   cp .env.example .env      # fill in the values
   supabase secrets set --env-file .env
   supabase functions deploy checkout
   supabase functions deploy notify
   supabase functions deploy stripe-webhook --no-verify-jwt
   ```
6. **Stripe webhook:** in Stripe, Developers, Webhooks, add `https://YOUR_REF.supabase.co/functions/v1/stripe-webhook`, event `checkout.session.completed`. Copy its signing secret into `STRIPE_WEBHOOK_SECRET` and run `supabase secrets set` again.
7. **Website:** put `site/index.html` and `client-api.js` on Netlify, Cloudflare Pages or Vercel with your domain. Fill in `SB_URL` and `SB_ANON` in `client-api.js` (Supabase, Project Settings, API). The anon key is meant to be public. Never put the service role key in the website.
8. **First owner:** sign up on your site, then run the SQL at the bottom of `schema.sql` with your email.

## Connecting the site to the backend

The demo page keeps everything in the browser. Replace these pieces with `API` calls from `client-api.js`:

| Demo code | Replace with |
|---|---|
| `load()` / `save()` | `API.shop()` on load; owner edits call `saveSettings`, `saveItem`, `saveExtra` |
| Login, signup, password hashing, PIN | `API.signUp`, `API.signIn`, `API.signOut`, `API.me()`. Remove the hashing code. |
| `free()` availability | `API.availability(item, from, to)` |
| Booking confirm button | `API.book(...)`, then `API.payDeposit(id)` to send the customer to Stripe |
| Bookings list, cancel | `API.bookings()` (the database already filters by role) and `API.cancel(id)` |
| Status and "mark paid" | `API.setStatus`, `API.setPaid` |
| Reviews | `API.review(bookingId, stars, text)` |
| Users tab | `API.users()` and `API.setRole()` |
| Item photos | `API.uploadImage(file)`, store the returned URL in `image_url` |

Totals shown in the booking window are only a preview. The database recalculates the price, checks availability and enforces your rules, so a customer cannot change prices from the browser.

## How the permissions work

- **Not logged in:** can browse items, prices, reviews and availability.
- **Customer:** can book, see only their own bookings, cancel their own before pick-up, review after the owner marks the rental returned.
- **Owner:** can see and change everything, including statuses, payments, items, settings, photos and roles.

These rules live in the database, so they hold even if someone edits the website code.

## Accounts and the flow

**Owner**
1. Sign up on your site (email, or Google).
2. In Supabase, run the one line at the bottom of `schema.sql` with your email. This makes you the owner. Nobody can make themselves an owner from the website.
3. Log in and manage everything: items, prices, photos, settings, all bookings, payments and customers' roles.
4. Share your website link with customers.

**Customer**
1. Opens your link and browses items and live availability without an account.
2. To book, taps **Continue with Google** (Gmail), or **Create account** with full name, email, mobile number and password.
3. The account saves their profile, bookings and payment receipts. They can log in again on any phone and see only their own data.
4. After the deposit is paid (card through Stripe, or recorded by the owner for cash, bank or e-wallet), a numbered receipt is created and appears in their account.

### Turn on Google (Gmail) sign-in
1. In Google Cloud Console, create an OAuth client (type: Web application).
2. Add this authorized redirect URI: `https://YOUR_REF.supabase.co/auth/v1/callback`.
3. In Supabase, Authentication, Providers, Google: switch it on and paste the Client ID and Client secret.
4. In Authentication, URL Configuration, add your website address to the redirect URLs.
5. In the site, the Google button calls `API.signInGoogle()`.

### Receipts
- Card payments: the `stripe-webhook` function creates the receipt automatically and emails the receipt number.
- Cash, bank or e-wallet: the owner presses "Mark paid", which calls `API.markPaid(id, "GCash")` and issues the receipt.
- Customers load their own receipts with `API.receipts()`. The database only returns their own.

## Test before launch

- Two customers try to book the last unit at the same moment: only one succeeds.
- A customer opens the browser tools and tries to read another customer's booking, change a price, or promote themselves: all refused.
- Pay a deposit with Stripe's test card `4242 4242 4242 4242`: the booking turns paid and confirmed, and the emails arrive.
- Cancel after the pick-up date as a customer: refused.

## Costs

All three services have free tiers that are enough to start. Expect paid plans once you have real traffic, plus a domain name each year and the payment provider's fee on each deposit. Check current pricing on each site, as it changes.

## Selling it

- Charge a one-time setup fee per business and a monthly fee for hosting and support, or take a small commission on deposits.
- Use the Templates tab to prepare demos for bikes, cars, rooms, tools and events.
- Before taking real bookings: add a terms page, a privacy policy and a refund policy, check the data protection and tax rules where you and your client operate, and set up backups. This is not legal advice.
