# NJOOMI – Freemium and Google Play payments

## The plans

| | Free (forever) | Premium (whole family) |
|---|---|---|
| Parents | 1 | 2 (owner + co-parent) |
| Children | up to 2 | unlimited |
| Tasks, prayers, stars, basic rewards store | ✓ | ✓ |
| Reward photos and dream goals (e.g. the UAE trip) | – | ✓ |
| Reports | today | weekly, 30 days, monthly |
| Badges | 4 (Star of the day, Week hero, Little reader, First reward) | all |
| Seasonal packs (Ramadan, Eid) | – | ✓ |
| Ali theme in the kids' app | – | ✓ |

**Founding families:** every family created while `billing_config.founding_open = true` gets Premium free for
`founding_days` (90) days. Families that already existed when migration 12 ran got 90 days from that day.
To end the founding offer for new sign-ups, run in the Supabase SQL editor:

```sql
update billing_config set founding_open = false;
```

Limits are enforced in the database (migration `20261209000012_freemium.sql`), so an old app version cannot bypass them.
Going back to Free never deletes anything: the family keeps its children, photos and goals, it just cannot add more.

## How people pay

Google Play requires its own billing system for digital subscriptions, so NJOOMI uses **Google Play Billing**.
In Google Play's checkout the parent can pay with **Google Pay**, a card, carrier billing or Play balance. Google pays
you by bank transfer each month. A direct Google Pay integration (without Play Billing) is not allowed for this kind
of app and would get the app removed.

## One-time setup in Play Console

1. **Payments profile:** Play Console → Settings → Payments profile. Add your Qatar bank account for payouts.
2. **Upload this version** (1.1.0, version code 2) to Internal testing first: products can only be created once a
   build that includes Google Play Billing has been uploaded.
3. **Create the products** (Monetize → Products), using exactly these ids:
   * Subscription `njoomi_premium_monthly` – base plan, auto-renewing, 1 month.
   * Subscription `njoomi_premium_yearly` – base plan, auto-renewing, 1 year.
     Add an **offer** with the tag `founding` (developer-determined eligibility), e.g. 30% off the first year.
     The app shows this offer only to founding families.
   * One-time product `njoomi_premium_lifetime` (optional).
   * Suggested starting prices to test: QAR 15–19 a month, QAR 99–149 a year. Change them in Play Console at any
     time; the app shows whatever Play returns.
4. **Small business programme:** Play Console → Settings → Developer account → enrol in the 15% service fee tier.
5. **License testers:** Settings → License testing → add your Gmail so test purchases are free.

## Let the server verify purchases

1. Google Cloud Console (the project linked to Play Console) → enable **Google Play Android Developer API**.
2. Create a **service account**, then a JSON key for it.
3. Play Console → Users and permissions → invite the service account e-mail with **View financial data** and
   **Manage orders and subscriptions**.
4. Supabase → Project settings → Edge Functions → Secrets:
   * `GOOGLE_PLAY_SERVICE_ACCOUNT` = the whole JSON key
   * `PLAY_RTDN_SECRET` = any long random text
5. Deploy:
   ```
   supabase db push
   supabase functions deploy verify-purchase
   supabase functions deploy play-notifications --no-verify-jwt
   ```
6. **Renewals and cancellations:** Google Cloud → Pub/Sub → create topic `njoomi-play`, grant
   `google-play-developer-notifications@system.gserviceaccount.com` the *Pub/Sub Publisher* role on it, add a push
   subscription to `https://iialqbyoxhbrrggquimy.supabase.co/functions/v1/play-notifications?secret=<PLAY_RTDN_SECRET>`.
   Then Play Console → Monetization setup → Real-time developer notifications → topic `projects/<project>/topics/njoomi-play`.

## Getting-started guide

New families no longer get every activity and reward installed at once. After *Family → Children*, a guide with Ali
walks the parent through: 1) first activities (prayers + 2 habits pre-ticked, untick freely), 2) first rewards,
3) linking a child's device. "Skip" is on every step and "Skip guide" is always visible. Reopen it any time from
Settings → Getting started guide.
