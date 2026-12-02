# Backend

The app's backend is self-hosted, in its own **private** repository:
[Onahi7/Ajadico-gas-backend](https://github.com/Onahi7/Ajadico-gas-backend).

## How the app reaches it

The app still uses the Supabase client library, unchanged. The backend speaks
the same protocol for what the app uses:

| App call | Served by |
|---|---|
| `client.from(...)`, `client.rpc(...)` | PostgREST, on the same schema and row-level security as before |
| `auth.signInWithPassword`, `refreshSession`, `signOut` | the backend's gateway |
| `functions.invoke('tablet-login')` (staff PIN) | the gateway |
| `storage.from(bucket)` uploads, signed links, deletes | the gateway; files on the server's disk |

So switching is a build setting, not a code change: build with the server's
address and public key in place of the Supabase ones.

```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://13-40-31-116.sslip.io \
  --dart-define=SUPABASE_ANON_KEY=<printed by the server's setup or import script>
```

In CI, set the same two values as the `SUPABASE_URL` and `SUPABASE_ANON_KEY`
secrets of the GitHub `production` environment (and in Codemagic). The names
stay the same; only the values change. The server's address must be `https://`.

## Sign-in

* **Management** (directors, managers): email and password only. Email codes
  were removed from the login screen and the tablet's management unlock, because
  the self-hosted backend sends no email. A director or manager without a
  password gets one from the server: `sudo bash deploy/set-password.sh EMAIL`.
* **Staff** (attendants, cashiers, managers on the tablet): PIN, unchanged.

## Schema changes

The schema stays in `supabase/` here (migrations, `schema.sql`,
`backend_bootstrap.sql`). The backend repository holds a copy in `db/schema`
with the order production applies them in; copy new migration files there when
they are added. See its README, "Changing the schema".

## Not carried over

Supabase Realtime, email, and Edge Functions other than `tablet-login`
(including push notifications) are not provided by the self-hosted backend.

## Deploying and switching

The backend repository's `deploy/README.md` walks through it: set up the
server, turn on HTTPS, import the data from Supabase once (stations, staff,
records, sign-in accounts and photos), set management passwords, then rebuild
and reinstall the app.
