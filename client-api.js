/* Browser adapter: replaces the demo's localStorage calls with the real backend.
   Add before your app script:
   <script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.min.js"></script>
   <script src="client-api.js"></script>
   The anon key is safe to ship: row level security does the protecting. Never ship the service role key. */
const SB_URL = "https://ptiyivnwlojhpmrfvdtp.supabase.co";
const SB_ANON = "sb_publishable_jJKrZuaKND0oWL-Z0vN-vg_six-ojAL";
const sb = supabase.createClient(SB_URL, SB_ANON, {
  db: { schema: "rentals" },
});

const ok = ({ data, error }) => { if (error) throw new Error(error.message); return data; };

const API = {
  /* accounts */
  signUp: (email, password, full_name, phone) => sb.auth.signUp({ email, password, options: { data: { full_name, phone } } }).then(ok),
  signInGoogle: () => sb.auth.signInWithOAuth({ provider: "google", options: { redirectTo: location.origin } }),   // Gmail login
  signIn: (email, password) => sb.auth.signInWithPassword({ email, password }).then(ok),
  signOut: () => sb.auth.signOut(),
  async me() {
    const { data: { user } } = await sb.auth.getUser();
    if (!user) return null;
    const p = ok(await sb.from("profiles").select("*").eq("id", user.id).single());
    return { id: user.id, email: user.email, name: p.full_name, phone: p.phone, role: p.role };   // role: "customer" | "owner"
  },

  /* shop data (public read) */
  async shop() {
    const [settings, items, extras, ratings, reviews] = await Promise.all([
      sb.from("settings").select("*").eq("id", 1).single().then(ok),
      sb.from("items").select("*").eq("active", true).order("created_at").then(ok),
      sb.from("extras").select("*").eq("active", true).then(ok),
      sb.from("item_ratings").select("*").then(ok),
      sb.from("reviews").select("*").order("created_at", { ascending: false }).limit(6).then(ok),
    ]);
    return { settings, items, extras, ratings, reviews };
  },
  availability: (item, from, to) => sb.rpc("availability", { p_item: item, p_from: from, p_to: to }).then(ok),

  /* bookings (RLS: customers get their own, owners get all) */
  bookings: () => sb.from("bookings").select("*").order("start_date").then(ok),
  async book(b) {
    const row = ok(await sb.rpc("create_booking", {
      p_item: b.item, p_qty: b.qty, p_from: b.from, p_to: b.to, p_name: b.name, p_phone: b.phone,
      p_email: b.email, p_notes: b.notes, p_extras: b.extras || [], p_promo: b.promo || "",
    }));
    sb.functions.invoke("notify", { body: { booking_id: row.id, event: "created" } });
    return row;
  },
  cancel: (id) => sb.rpc("cancel_booking", { p_id: id }).then(ok),
  async setStatus(id, status) {                       // owner only (RLS)
    ok(await sb.from("bookings").update({ status }).eq("id", id));
    sb.functions.invoke("notify", { body: { booking_id: id, event: "status" } });
  },
  markPaid: (id, method) => sb.rpc("mark_paid", { p_booking: id, p_method: method }).then(ok),   // owner: records cash/bank/e-wallet and issues the receipt
  receipts: () => sb.from("receipts").select("*").order("paid_at", { ascending: false }).then(ok),   // customer: own receipts, owner: all
  async payDeposit(id) {                              // sends the customer to Stripe
    const { data, error } = await sb.functions.invoke("checkout", { body: { booking_id: id } });
    if (error) throw new Error(error.message);
    location.href = data.url;
  },
  review: (booking, stars, body) => sb.rpc("add_review", { p_booking: booking, p_stars: stars, p_body: body }).then(ok),

  /* owner tools (RLS blocks everyone else) */
  saveSettings: (patch) => sb.from("settings").update(patch).eq("id", 1).then(ok),
  saveItem: (it) => sb.from("items").upsert(it).then(ok),
  saveExtra: (x) => sb.from("extras").upsert(x).then(ok),
  users: () => sb.from("profiles").select("*").then(ok),
  setRole: (user, role) => sb.rpc("set_role", { p_user: user, p_role: role }).then(ok),
  async uploadImage(file) {
    const path = `${crypto.randomUUID()}-${file.name.replace(/[^\w.-]/g, "_")}`;
    ok(await sb.storage.from("item-images").upload(path, file, { contentType: file.type }));
    return sb.storage.from("item-images").getPublicUrl(path).data.publicUrl;
  },
};
