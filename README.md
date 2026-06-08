# Nourish Share Service

The **client-facing viewer** for shared meal plans. A single static page
(`index.html`) hosted on Vercel at **https://share.rachelkinzie.app**.

## How it fits together

```
Rachel's dashboard (local)                Supabase (project "Ecosystem")        This viewer (Vercel)
  Share → Create link  ──rpc create_share──▶  shares table (snapshot, settings)
                                               get_share / personalize_share ◀──  share.rachelkinzie.app/?t=<token>
  copies https://share.rachelkinzie.app/?t=<token>                                 renders the plan, swaps, portions
```

- Only plans Rachel explicitly shares leave her machine. Her recipe library and
  client data stay local.
- The page embeds the Supabase URL + **anon** key (public-safe). All DB access
  goes through secret-gated / token-scoped `SECURITY DEFINER` RPCs — see
  `supabase/schema.sql`.
- Plan data is always live: the page fetches the current snapshot (and the
  client's saved edits) on every load, so re-sharing an updated plan needs no
  redeploy.

## Files

- `index.html` — the entire viewer (UI + logic). Edit this to change the client
  experience.
- `vercel.json` — rewrite so `/s/<token>` also resolves (the dashboard uses
  `/?t=<token>`).
- `.vercelignore` — keeps the deploy to just the page.
- `supabase/schema.sql` — reference DDL for the `shares` feature (already applied
  to the live project).

## Deploying updates

This folder is the Vercel project **`share-service`** (team
*rachel-kinzie-s-projects*), domain **share.rachelkinzie.app**.

**Manual (works today):**
```
cd ShareService
npx vercel deploy --prod
```

**Continuous deployment (recommended):** connect the `share-service` project to
the `rkrd-git/ecosystem` repo with **Root Directory = `ShareService`**
(Vercel → project → Settings → Git). Then every push that changes this folder
auto-deploys, with preview deployments and one-click rollbacks. The domain stays
`share.rachelkinzie.app` across deploys.

## Config notes

- The page's `SUPABASE_URL` / anon key are near the top of the `<script>` in
  `index.html`.
- The dashboard side reads `SUPABASE_URL`, `SUPABASE_ANON_KEY`,
  `SHARE_CREATE_SECRET`, `SHARE_VIEWER_URL` from `Dashboard/.env.local`.
- The create-secret lives in Supabase `share_config.create_secret` and must match
  `SHARE_CREATE_SECRET` in the dashboard.
- **Coupling:** the snapshot shape here matches the dashboard's
  `build-plan-snapshot.ts`. If that shape changes in a breaking way, redeploy this
  viewer alongside the dashboard change.
