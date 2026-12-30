#!/usr/bin/env bash
set -uo pipefail

cd "$(git rev-parse --show-toplevel)" || { echo "FAILED: not inside the repo"; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fact() {
	local label=$1
	shift
	local out
	if out=$("$@" 2>/dev/null) && [ -n "$out" ]; then
		echo "  $label: $out"
	else
		echo "  $label: FAILED ($*)"
	fi
}

installed() {
	node -p "require('./node_modules/$1/package.json').version"
}

echo "TypeScript, held at 6 until Shiki and Astro use async Twoslash"
fact "installed typescript" installed typescript
fact "latest typescript" pnpm view typescript version
fact "twoslash typescript range" pnpm view twoslash peerDependencies.typescript
fact "latest @shikijs/twoslash" pnpm view @shikijs/twoslash version
if (cd "$tmp" && npm pack @shikijs/twoslash --silent >/dev/null 2>&1 && tar xzf ./*.tgz 2>/dev/null); then
	if grep -q "transformerTwoslashAsync" "$tmp"/package/dist/*.mjs; then
		echo "  latest @shikijs/twoslash exports transformerTwoslashAsync: yes"
	else
		echo "  latest @shikijs/twoslash exports transformerTwoslashAsync: no"
	fi
else
	echo "  latest @shikijs/twoslash exports transformerTwoslashAsync: FAILED (npm pack)"
fi
helpers=$(find node_modules/.pnpm -path "*@astrojs/internal-helpers/dist/shiki.js" 2>/dev/null | head -1)
if [ -z "$helpers" ]; then
	echo "  Astro calls codeToHastAsync: FAILED (internal-helpers shiki.js not found)"
elif grep -q "codeToHastAsync" "$helpers"; then
	echo "  Astro calls codeToHastAsync: yes"
else
	echo "  Astro calls codeToHastAsync: no"
fi
fact "Shiki pull request #1401" gh pr view 1401 -R shikijs/shiki --json state -q .state

echo
echo "@astrojs/cloudflare, held at 14 until the deploy migration is its own task"
fact "installed" installed @astrojs/cloudflare
fact "latest" pnpm view @astrojs/cloudflare version
[ -f wrangler.toml ] && echo "  wrangler.toml: present" || echo "  wrangler.toml: absent"
[ -f cloudflare.config.ts ] && echo "  cloudflare.config.ts: present" || echo "  cloudflare.config.ts: absent"

echo
echo "magicast, held while PWA packages require ^0.5.0"
fact "installed" installed magicast
fact "latest" pnpm view magicast version
for pkg in @vite-pwa/astro @vite-pwa/workbox-build @unplugin-pwa/vite; do
	fact "$pkg magicast range" pnpm view "$pkg" peerDependencies.magicast
done

echo
echo "Vite and Rolldown alignment"
fact "installed root rolldown" installed rolldown
fact "latest vite rolldown range" pnpm view vite dependencies.rolldown
fact "latest astro rolldown range" pnpm view astro dependencies.rolldown
fact "latest astro vite range" pnpm view astro dependencies.vite
