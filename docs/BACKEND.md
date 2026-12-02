# Backend

The server for this app is being rebuilt in Rust, in its own **private**
repository: [Onahi7/Ajadico-gas-backend](https://github.com/Onahi7/Ajadico-gas-backend).
It is separate on purpose: it holds the business rules and deployment setup,
deploys on its own schedule, and should not be readable by everyone.

## Where things stand

* **This app still talks to Supabase.** Nothing in `lib/` has changed to use the
  new server yet, and `supabase/` here remains the live backend's source until
  the switch-over is finished.
* **The new backend** already covers sign-in (tablet PIN and management),
  branch and role access, pump prices (managers for their own station,
  directors for any), tanks and the stock ledger, the dip-to-dip check, credit
  customers with the per-customer requisition slip rule, and staff creation.
  Shifts, cash handover, deliveries, expenses, salaries, reports and evidence
  storage are not built yet.

## How the two meet

The only contract is the API description the server publishes at
`/api/v1/openapi.json`. The plan is to generate the app's Dart client from it,
add an `ApiRepository` next to the existing Supabase repository, and move the
app over one screen at a time. Details and the migration path are in the
backend repository's `docs/adr/0001-rust-backend.md`.

## Deploying the server

On a fresh Ubuntu server: clone the backend repository and run
`sudo bash deploy/setup.sh`. Its `deploy/README.md` covers Lightsail specifics.
