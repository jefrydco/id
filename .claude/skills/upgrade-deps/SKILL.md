---
name: upgrade-deps
description: Upgrade this blog's npm dependencies safely with pnpm. Use when the user asks to update, upgrade, or bump packages or dependencies, or to "update again". Covers which packages are held back and why, how to vet major versions, the full build verification, and the known traps that broke past upgrades.
---

# Upgrade dependencies

This blog is Astro on Cloudflare Workers, built with Vite and Rolldown, with Shiki and Twoslash for code, Mermaid for diagrams, Satori for OG images, and a PWA plugin. Upgrades have broken it in quiet ways before, so every upgrade follows these steps and ends with proof.

Do not commit or push unless the user asks. When asked, the commit message is `chore: bump up version`, and unrelated fixes go in their own commits.

## 1. Start from a known state

```sh
git status --short
git log --oneline -1
pnpm outdated
```

Note what is already uncommitted, so the report can say which changes are new.

## 2. Recheck every held-back package

```sh
bash .claude/skills/upgrade-deps/scripts/check-holds.sh
```

The script prints the facts each hold depends on. A hold is lifted only when its condition below is met. Say in the report why each held package stayed.

| Package               | Held at | Why                                                                                                                                                                                                                                                                      | Lift when                                                                                                                                                                                        |
| --------------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `typescript`          | 6.x     | TypeScript 7 drops the JavaScript compiler API. Twoslash only supports 7 through `createTwoslasherAsync`. Shiki's transformer and Astro's Markdown pipeline call Shiki's synchronous `codeToHast`, so the code blocks with type popups would break.                      | `@shikijs/twoslash` ships `transformerTwoslashAsync` (Shiki pull request #1401) and Astro calls the async highlight API. Patching Shiki is not a fix: it needs Shiki core and Astro changed too. |
| `@astrojs/cloudflare` | 14.x    | Version 15 replaces `wrangler.toml` with `cloudflare.config.ts`, deploys with the `cf` tool, and fails the build while `wrangler.toml` exists. The deploy command lives in Cloudflare's dashboard, which this repo cannot see. It touches the live `jefrydco.id` domain. | The user asks for the migration as its own task.                                                                                                                                                 |
| `magicast`            | 0.5.x   | `@vite-pwa/astro`, `@vite-pwa/workbox-build` and `@unplugin-pwa/vite` require `^0.5.0`.                                                                                                                                                                                  | All three peer ranges accept the new version.                                                                                                                                                    |

## 3. Vet anything risky before upgrading

A major version, or a minor bump of a 0.x package, can break things. For each one:

1. Read the official changelog. Many packages ship without one, so read it from GitHub:

   ```sh
   gh api repos/OWNER/REPO/contents/PATH/CHANGELOG.md -H "Accept: application/vnd.github.raw"
   gh release view TAG -R OWNER/REPO --json body -q .body
   ```
2. Read how this project calls the package before deciding. For example, `src/plugins/rehype-mermaid-ssr.mjs` loads `node_modules/mermaid/dist/mermaid.min.js` into Chrome and calls `mermaid.initialize` and `mermaid.render`.
3. Check the peer ranges of the packages that depend on it with `pnpm view PKG peerDependencies`.

## 4. Upgrade

Name every package explicitly, leaving out the holds:

```sh
pnpm update --latest PKG_A PKG_B PKG_C
```

Then keep Vite and the root `rolldown` package on matching versions. The PWA plugin needs `rolldown` at the root, and the newest Vite pins its own Rolldown range:

```sh
pnpm view vite dependencies.rolldown
pnpm update vite
grep -E "^  rolldown@" pnpm-lock.yaml
```

Astro pins its own Rolldown for bundling `client:*` scripts, so two Rolldown versions in the lockfile are normal when Astro lags Vite.

## 5. Build and verify

Clear Astro's content cache, so Twoslash, Shiki and Mermaid process every post again. The cache lives at `node_modules/.astro/data-store.json`; if it moved, find it with `find . -name data-store.json -not -path "./dist/*"`.

```sh
rm node_modules/.astro/data-store.json
rm -rf dist
pnpm build
bash .claude/skills/upgrade-deps/scripts/check-build.sh
```

The build takes about a minute: run it in the background and keep working. `check-build.sh` exits non-zero on any failed check, and every failure is a blocker.

Then check by eye whatever the upgrade touched:

- **Satori**: open an OG image from `public/open-graph/`, including the longest title, `public/open-graph/id/blog/search-closed-captions-text-youtube-video.png`. Text must not run off the image.
- **Mermaid**: serve `dist/client` with `python3 -I -m http.server PORT --bind 127.0.0.1 --directory dist/client`, saving its pid, and screenshot `.mermaid-ssr` on `/notes/clang-compilation-stages/` with Puppeteer in the light, `dark` and `reading` themes. Stop the server by its saved pid.
- **Shiki or Twoslash**: `check-build.sh` counts pages with Twoslash popups; the count should not drop.

## 6. Report

List what moved and how far, what was held back and why, and each check with its result. Say plainly what was not checked.

## Known traps

- **Patch tied to a version.** `patches/@vite-pwa__astro.patch` fixes the PWA plugin writing the service worker to `dist/` when the site uses `output: "static"` with an adapter. It is registered without a version in `pnpm-workspace.yaml`, so upgrades keep it. A versioned key fails installs with `ERR_PNPM_UNUSED_PATCH`. If an upgrade changes the patched file, pnpm fails loudly: check whether upstream fixed the bug before re-creating the patch.
- **Rolldown upgrades and `require` stubs.** Old CommonJS packages such as `postcss`, loaded by `sanitize-html` for the Atom feed, call `require("path")`. Rolldown can leave that as a `__require` stub that throws in Cloudflare's runtime, failing the `/blog/atom.xml` prerender. The Cloudflare Vite plugin converts those calls; updating it fixed this once: `pnpm update @cloudflare/vite-plugin`. See Astro issue #18791.
- **Optional peers must sit at the root.** The PWA plugin looks for `rolldown`, `magicast`, `@vite-pwa/workbox-window` and `@vite-pwa/workbox-swkit` from the project root. pnpm does not hoist nested packages, so they stay as root devDependencies.
- **Beasties pruning.** `playformInline()` runs Beasties, the critical-CSS inliner. `pruneSource: false` in `astro.config.ts` must stay: with pruning on, Beasties rewrote the shared CSS after every page and deleted rules at random, which hid the mobile table of contents on the live site. Only `astro build` runs Beasties.
- **Biome upgrades can widen what CI checks.** Biome 2.6 started checking Markdown and YAML and failed CI for two months. `biome ci .` runs in `check-build.sh` and in the pre-push hook. `markdown.parser.frontmatter` must stay on, or Biome breaks every post's front matter.
- **Bisecting a failure.** `pnpm add PKG@X` writes `^X`, which can resolve to a newer version: pin exactly in `package.json` for a test. Removing a pnpm override keeps the locked version, so run `pnpm update PKG` to move it. Restore the real versions afterwards and confirm with `git diff`.
- **zsh.** Never name a shell variable `path`: zsh ties it to `PATH`, and every command after it fails.
- **Comparing computed styles between builds.** Sort properties before hashing, since Chrome lists CSS variables in a varying order. Run snapshots one at a time. The Giscus comments frame and the Flexbox quiz change on every load. Turn Beasties off in both builds when comparing CSS changes.
- **CI shows a cancelled run.** The `check_suite` run for the same commit replaces the push run. Look at the `check_suite` run's result.
