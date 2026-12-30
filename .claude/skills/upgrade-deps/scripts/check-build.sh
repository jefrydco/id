#!/usr/bin/env bash
set -uo pipefail

cd "$(git rev-parse --show-toplevel)" || { echo "FAILED: not inside the repo"; exit 1; }

failures=0

pass() {
	echo "  ok    $1"
}

fail() {
	echo "  FAIL  $1"
	failures=$((failures + 1))
}

[ -d dist/client ] || { echo "FAILED: dist/client is missing, run pnpm build first"; exit 1; }

if [ -s dist/client/sw.js ]; then
	pass "service worker at dist/client/sw.js"
else
	fail "service worker missing from dist/client/sw.js, check the @vite-pwa/astro patch"
fi

if grep -q "output === \"server\" || adapter" node_modules/@vite-pwa/astro/dist/prepare-build-context-*.mjs 2>/dev/null; then
	pass "@vite-pwa/astro patch applied"
else
	fail "@vite-pwa/astro patch not applied in node_modules"
fi

stubs=$(grep -rlE '__require\("' dist/server 2>/dev/null | wc -l | tr -d ' ')
if [ "$stubs" = "0" ]; then
	pass "no __require stubs in the Worker bundle"
else
	fail "$stubs files in dist/server still call __require, see the Rolldown trap"
fi

if [ -s dist/client/blog/atom.xml ]; then
	pass "Atom feed built ($(wc -c < dist/client/blog/atom.xml | tr -d ' ') bytes)"
else
	fail "dist/client/blog/atom.xml missing or empty"
fi

twoslash=$(grep -rl "twoslash-hover" dist/client 2>/dev/null | grep -c '\.html$')
if [ "$twoslash" -gt 0 ]; then
	pass "$twoslash pages with Twoslash popups"
else
	fail "no pages with Twoslash popups"
fi

mermaid=$(grep -o 'data-mermaid-version="[^"]*"' dist/client/notes/clang-compilation-stages/index.html 2>/dev/null | head -1)
if [ -n "$mermaid" ]; then
	pass "Mermaid diagram rendered ($mermaid)"
else
	fail "Mermaid diagram missing from /notes/clang-compilation-stages/"
fi

og=$(find public/open-graph -name "*.png" 2>/dev/null | wc -l | tr -d ' ')
if [ "$og" -gt 0 ]; then
	pass "$og OG images in public/open-graph"
else
	fail "no OG images in public/open-graph"
fi

if grep -qE 'pruneSource: false' astro.config.ts; then
	pass "Beasties pruneSource is off"
else
	fail "pruneSource: false missing from astro.config.ts"
fi

if grep -qhoE '\.toc-mobile\{[^}]*display:block' dist/client/_astro/*.css 2>/dev/null; then
	pass "mobile table of contents rule present in shared CSS"
else
	fail "mobile table of contents rule missing from dist/client/_astro CSS"
fi

if pnpm exec biome ci --colors=off . >/dev/null 2>&1; then
	pass "biome ci passes"
else
	fail "biome ci fails, run pnpm exec biome ci . to see why"
fi

echo
if [ "$failures" -eq 0 ]; then
	echo "All checks passed."
else
	echo "$failures checks failed."
	exit 1
fi
