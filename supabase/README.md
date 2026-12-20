# VanQ backend (Supabase)

Owner: Vickson (Support Manager, Backend & AI). Design: SDS sections 2.5, 3.3, 4, 6 and 7.3.

| Folder / file | What it is |
|---|---|
| `migrations/` | Schema (13 tables), RLS, SQL functions (FR-20, FR-30, AI limit), storage, retention jobs |
| `seed.sql` | 4 vans, 1 pricing rule, 14 destinations (8 popular = AI fallback). No customer data |
| `setup_staff.sql` | Makes the 3 staff accounts Admin / Driver after you create them in the dashboard |
| `functions/ai-proxy` | FR-AI-01 proxy to OpenCode Go (cache → daily limit → AI → validate) |
| `functions/notify` | FCM push for every new `notifications` row |
| `functions/cleanup` | Deletes IC/passport files 30 days after a trip and stale uploads (PDPA) |
| `tests/` | pgTAP tests: TC-20-01..03, TC-30-01..03, RLS, AI limit |

## One-time setup of the dev project (about 15 minutes)

1. **Create the project.** At supabase.com → New project. Name `vanq-dev`, region **Southeast Asia (Singapore)**,
   a strong database password (keep it in your password manager).
2. **Auth settings.** Authentication → Sign In / Providers → Email: turn **off** "Confirm email".
3. **CLI** (Windows): no install needed with Node: prefix every command with `npx supabase@latest` (or install with `scoop install supabase`). A global `npm i -g supabase` is not supported.
4. **Link and push the schema** from the repository root:
   ```
   supabase login
   supabase link --project-ref <your-project-ref>
   supabase db push
   ```
5. **Seed data.** Open SQL editor → paste `supabase/seed.sql` → Run.
6. **Staff accounts.** Authentication → Users → Add user (tick *Auto Confirm User*) for the Admin and the two
   drivers. Then edit the emails in `supabase/setup_staff.sql`, paste it into the SQL editor, Run.
7. **AI key and functions.**
   ```
   supabase secrets set OPENCODE_API_KEY=<key from opencode.ai>
   supabase functions deploy ai-proxy --no-verify-jwt
   supabase functions deploy notify --no-verify-jwt
   supabase functions deploy cleanup --no-verify-jwt
   ```
   The functions check the caller themselves (SDS 6.2), which is why the gateway JWT check is off.
8. **Push notifications (optional for the demo).** Firebase console → Project settings → Service accounts →
   Generate key. Then `supabase secrets set FCM_SERVICE_ACCOUNT="$(cat key.json)" NOTIFY_WEBHOOK_SECRET=<random>`
   and Database → Webhooks → Create: table `notifications`, event Insert, type Supabase Edge Function `notify`,
   header `x-webhook-secret: <same random value>`.
9. **Retention job (prod / before handover).** Database → Extensions: enable `pg_cron` and `pg_net`, store the
   project URL and service-role key in Vault (see the comment in `migrations/20261220000500_retention_jobs.sql`),
   then run that migration file again in the SQL editor. Store the **legacy `service_role` JWT** (Project settings →
   API keys → Legacy) as `service_role_key`: the `cleanup` function compares the caller with that value.
10. **App settings.** Copy `src/env/example.json` to `src/env/dev.json` and fill in the project URL and the
    **anon / publishable** key (Project settings → API). Run the app with
    `flutter run --dart-define-from-file=env/dev.json`. Without this file the app runs in demo mode.

Never commit `env/dev.json`, keys or the service-role key. The service-role key never goes into the app.

## Running the tests

* Database (needs Docker): `supabase start` then `supabase test db`.
* Without Docker, the same SQL tests run on PGlite (PostgreSQL in Node) with the small Supabase stand-in in
  `tests_local/` (kept outside `tests/` so `supabase test db` does not run it) — this is how the results in the STD were produced on 20/12/2026.
* AI proxy logic: `node --experimental-strip-types --test supabase/functions/ai-proxy/logic.test.ts`.
* Flutter: `cd src && flutter test`.
