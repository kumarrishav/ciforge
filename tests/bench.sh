#!/usr/bin/env bash
# One-line edit, then a full pipeline: ciforge vs. the usual `npm ci`, scripts in order, `docker build`.
# Both use the same Node image, a warm npm cache and warm layer caches. Usage: tests/bench.sh [rounds]
set -euo pipefail; export COPYFILE_DISABLE=1
here=$(cd "$(dirname "$0")/.." && pwd); n=${1:-3}
T=$(mktemp -d "${TMPDIR:-/tmp}/ciforge-bench.XXXXXX"); T=$(cd "$T" && pwd -P)
trap 'docker rm -f cf-bench >/dev/null 2>&1; docker volume rm cf-bench >/dev/null 2>&1; docker rmi -f cf-bench-base node-api:bench >/dev/null 2>&1; CIFORGE_CACHE=$T/c "$here/ciforge" clean -C "$T/p" >/dev/null 2>&1; rm -rf "$T"' EXIT
mkdir "$T/p"; (cd "$here/examples/node-api" && tar cf - --exclude node_modules --exclude dist .) | tar xf - -C "$T/p"
cat > "$T/Dockerfile" <<'D'
FROM node:22-slim
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund
COPY dist dist
USER node
CMD ["node","dist/server.js"]
D
docker run -d --init --name cf-bench -v cf-bench:/w node:22-slim sleep infinity >/dev/null
ms() { python3 -c 'import time;print(int(time.time()*1000))'; }
usual() {
  local a b c d
  a=$(ms); tar cf - --no-xattrs -C "$T/p" . | docker exec -i cf-bench sh -c 'rm -rf /w/app; mkdir -p /w/app; tar xf - -C /w/app; cd /w/app; npm ci --prefer-offline --no-audit --no-fund >/dev/null 2>&1'
  b=$(ms); docker exec -w /w/app cf-bench sh -c 'npm run lint && npm test && npm run build' >/dev/null 2>&1
  c=$(ms); rm -rf "$T/ctx"; mkdir "$T/ctx"; cp "$T/p"/package*.json "$T/ctx"; docker cp -q cf-bench:/w/app/dist "$T/ctx/dist"
  docker build -q -t cf-bench-base -f "$T/Dockerfile" "$T/ctx" >/dev/null; d=$(ms)
  echo "usual    $((d-a))ms  (install $((b-a)), scripts $((c-b)), docker build $((d-c)))"
}
forge() { local a b; a=$(ms); CIFORGE_CACHE=$T/c "$here/ciforge" -C "$T/p" --tag bench > "$T/log" || { cat "$T/log"; exit 1; }; b=$(ms); echo "ciforge  $((b-a))ms  ($(grep -E '^  ✓ .*s$' "$T/log" | awk '{printf "%s %s, ",$2,$3}' | sed 's/, $//'))"; }
echo "first run (cold for both)"; usual; forge
for i in $(seq "$n"); do echo "// $i" >> "$T/p/src/cart.ts"; echo "edit $i"; if [ $((i%2)) = 1 ]; then usual; forge; else forge; usual; fi; done
echo "nothing changed"; forge; forge
