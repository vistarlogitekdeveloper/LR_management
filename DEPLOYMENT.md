# Deployment — Cloudflare Pages

The Flutter web build is deployed to **Cloudflare Pages**, project
**`vistar-transport-management-system`** — which keeps the
`lr-management.pages.dev` domain from before it was renamed, so the domain and
the project name deliberately do not match. Confirm the name with
`npx wrangler pages project list` before pointing anything at it; naming it
`lr-management` targets a project that does not exist.

Production is deployed by **Cloudflare Pages' own Git integration**. GitHub
Actions runs the checks but does **not** deploy.

---

## How a push reaches production

Pushing to `main` triggers the Pages Git integration, which:

1. clones the repo,
2. runs the project's **Build command**, `bash cloudflare-build.sh` — that
   script installs the pinned Flutter SDK (Cloudflare's build image has Node
   and git but no Flutter) and runs `flutter build web --release --base-href "/"`,
3. publishes `build/web`, the **Build output directory** set in the dashboard.

`build/` is gitignored and must never be committed — Cloudflare builds it.

### There is deliberately NO wrangler.toml in this repo

Do not add one back. A Wrangler configuration file makes Pages treat that file
as the source of truth and **stop loading the dashboard's build environment
variables** — and build variables cannot be expressed in the file, so they
simply vanish. The build log says so in one easily-missed line:

```
Found wrangler.toml file. Reading build configuration...
Build environment variables: (none found)
```

That is what silently stripped `GOOGLE_MAPS_BROWSER_KEY` out of every
production build on 2026-09-16, shipping an OpenStreetMap picker while the key
sat correctly configured in the dashboard. The file was buying nothing the
dashboard did not already have: the build command and output directory are
dashboard settings, and the manual deploy below passes `--project-name`
explicitly.

See <https://github.com/cloudflare/cloudflare-docs/issues/24125>.

### The settings that do not live in this repo

Both come from the Pages dashboard, and neither can be committed:

- **Build command** — `bash cloudflare-build.sh`
- **Build environment variables** — `GOOGLE_MAPS_BROWSER_KEY`, under
  *Settings → Build → Variables and secrets*. Note the near-identical runtime
  list on the project page is a different thing that builds cannot see.
  `cloudflare-build.sh` fails the production build if the key is missing rather
  than quietly publishing the wrong map.
- **The server** needs no setting: `main` is built for production, every other
  branch for UAT. The build variable `API_BASE_URL` overrides both. A release
  build without an address stops.
- **Usage analytics (optional)** — `ET_APP_ID` (`lr_app`) and `ET_WRITE_KEY`
  (encrypted), in the same *build* list. `cloudflare-build.sh` passes them to
  `flutter build web` only when both are set and logs
  `Usage analytics on, as lr_app` / `off`; unset, the app sends nothing. See
  "Usage analytics" in [README.md](README.md).

If the build command is ever cleared, every deploy fails with:

```
No build command specified. Skipping build step.
Error: Output directory "build/web" not found.
```

That reads like a missing build output, but it is really a missing build
command — nothing ever ran. Restore it at Pages → the project →
Settings → Builds & deployments:

| Setting | Value |
|---|---|
| Build command | `bash cloudflare-build.sh` |
| Build output directory | `build/web` |

### CI — runs the checks, does not gate the deploy

[.github/workflows/deploy-cloudflare.yml](.github/workflows/deploy-cloudflare.yml)
runs `flutter analyze --no-fatal-infos`, `flutter test`, and a release web build
on every push and PR. It has **no publish step**: publishing from both places
would race two deploys for the same commit.

Because it does not gate Cloudflare, a red run means *"a broken commit is
deploying right now"*, not *"the deploy was stopped"*. Fix forward promptly.

---

## Manual deploy from your machine

For an ad-hoc deploy that bypasses the Git integration:

```bash
# The build emits a self-unregistering cleanup service worker that removes any
# caching worker an older build installed (see "Stale UI" below).
flutter build web --release --dart-define=API_BASE_URL=https://api.vistarlogitek.com/api/v1/lr-management --base-href "/"

npm install -g wrangler   # if you don't have it
wrangler login            # browser-based, one-time

wrangler pages deploy build/web \
  --project-name=vistar-transport-management-system --branch=main
```

`--branch=main` is what makes it a **production** deploy: Pages compares the
branch name against the project's `production_branch` (`main`); any other value
publishes a preview instead.

---

## Custom domain

In the Pages project settings → **Custom domains** → add `lr.vistarlogitek.com`
(or your domain). Cloudflare handles the SSL cert automatically.

---

## What's wired up for production web

- **Path URL strategy** ([lib/main.dart](lib/main.dart)) — clean URLs (`/lrs/new` not `/#/lrs/new`)
- **SPA fallback** ([web/_redirects](web/_redirects)) — any unknown path serves `index.html` so go_router can handle it
- **Cache headers** ([web/_headers](web/_headers)) — everything Flutter emits under a *stable* filename (`index.html`, the entry JS, the service worker, and everything under `/assets/`) is served `max-age=0, must-revalidate`, so a new deploy reaches returning browsers. Flutter does **not** content-hash asset filenames, so do not add an `immutable` rule on the assumption that it does: the test is whether the FILENAME changes per build, not whether the file is an "asset". A stale `AssetManifest.bin` also makes assets added in a later release unresolvable.
- **No caching service worker** — current Flutter no longer keeps a cache-first service worker; `flutter build web` emits a self-unregistering *cleanup* `flutter_service_worker.js` instead (do not overwrite it — `flutter.js` version-coordinates with it). A browser re-fetches `/flutter_service_worker.js` on its own (the service-worker update check, independent of the page), so a browser still carrying a caching worker from an **older** build fetches this cleanup worker, unregisters the old one, and reloads — every user picks up the new build without clearing their cache. This, together with the `no-cache` header on that file, is what fixes "some users stuck on the old build after deploy."

---

## Common issues

- **`No build command specified` → `Output directory "build/web" not found`** — the dashboard Build command was cleared. See "The one setting that does not live in this repo" above. Nothing was built; this is not a build failure.
- **A deploy targets a missing project** — the project is `vistar-transport-management-system`, not `lr-management`. Check with `npx wrangler pages project list`.
- **`wrangler: command not found`** — install Node 18+ and run `npm install -g wrangler`
- **404 on deep links** — confirm `web/_redirects` was included in the build (it should auto-copy to `build/web/_redirects`)
- **Stale UI after deploy** — should no longer happen: `flutter build web` emits a self-unregistering cleanup service worker that removes any caching worker older builds installed, so returning users pick up the new build automatically (at most one extra reload, no manual cache clear). The critical requirement is that [web/_headers](web/_headers) serves `/flutter_service_worker.js` with `no-cache` (it does) so the browser always re-checks it. If a specific browser is *still* stuck, it hasn't re-fetched the worker yet — one hard-reload (Ctrl+Shift+R) forces it; after that it self-heals. Do **not** add a caching service worker (an older Flutter's `--pwa-strategy=offline-first`, or a hand-rolled Workbox cache) or this returns.
- **CI fails on `flutter test`** — run `flutter test` locally first. Note this does not stop the Cloudflare deploy.
