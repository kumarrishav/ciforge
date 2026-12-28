#!/usr/bin/env bash
# End-to-end checks against real Docker. Usage: tests/e2e.sh [group...]
# Groups: steps image pnpm push maven host prune native cache cachenative shapes parts partsnative. Each uses its own folder, cache and worker.
set -uo pipefail; esc=$'\033'
here=$(cd "$(dirname "$0")/.." && pwd); bin=$here/ciforge
groups=("$@"); [ $# -gt 0 ] || groups=(steps image pnpm push maven host prune native cache cachenative shapes parts partsnative)
if [ ${#groups[@]} -gt 1 ]; then
  pids=(); for g in "${groups[@]}"; do "$0" "$g" & pids+=($!); done
  rc=0; for p in "${pids[@]}"; do wait "$p" || rc=1; done; exit $rc
fi
g=${groups[0]}; T=$(mktemp -d "${TMPDIR:-/tmp}/ciforge-e2e.XXXXXX"); P=$T/p; mkdir -p "$P"
unset FORCE_COLOR NO_COLOR GITHUB_ACTIONS GITHUB_REF_TYPE GITHUB_REF_NAME GITLAB_CI; export CIFORGE_CACHE=$T/cache; fails=0; img=cf-e2e-$g
# the same checks on every system; the host group covers the Linux default
case $g in host|native|cachenative|partsnative) ;; maven) export CIFORGE_WORKER_IMAGE=maven:3.9-eclipse-temurin-21;; *) export CIFORGE_WORKER_IMAGE=node:22-slim;; esac
# Linux without Docker: a command that answers like one whose service is down
nodocker=$T/bin; mkdir -p "$nodocker"
if [ "$(uname)" != Darwin ]; then
  printf '#!/bin/sh\necho "Cannot connect to the Docker daemon" >&2; exit 1\n' > "$nodocker/docker"; chmod +x "$nodocker/docker"
  case $g in cachenative|partsnative) PATH=$nodocker:$PATH;; esac
fi
cleanup() {
  "$bin" clean -C "$P" >/dev/null 2>&1
  [ "$g" = push ] && docker rm -f cf-e2e-registry >/dev/null 2>&1
  [ -z "${CIFORGE_HOST_ROOT:-}" ] || docker volume rm "$CIFORGE_HOST_ROOT" >/dev/null 2>&1
  docker images --format '{{.Repository}}:{{.Tag}}' | grep -E "^(localhost:38555/)?$img:" | xargs -r docker rmi >/dev/null 2>&1
  rm -rf "$T"
}
trap cleanup EXIT
run() { out=$("$bin" -C "$P" "$@" 2>&1); code=$?; }
ok() { if eval "$2"; then echo "ok   $g: $1"; else echo "FAIL $g: $1"; echo "$out" | sed 's/^/     /'; fails=1; fi; }
has() { grep -qF -- "$1" <<<"$out"; }
app() {
  echo "{\"name\":\"$img\",\"version\":\"1.0.0\",\"scripts\":$1}" > "$P/package.json"
  echo '{"name":"x","version":"1.0.0","lockfileVersion":3,"packages":{}}' > "$P/package-lock.json"
  echo 'console.log("hello", process.env.WHO || "nobody", process.getuid())' > "$P/a.js"
}

case $g in
cache|cachenative)
  # another machine: nothing local, only what was shared
  machine() { "$bin" clean -C "$P" >/dev/null 2>&1; export CIFORGE_CACHE=$T/machine$1; }
  app '{"lint":"echo linting","build":"mkdir -p dist .tool/cache && cat .tool/cache/n 2>/dev/null; echo x >> .tool/cache/n; cp a.js dist/; echo RUNS=$(grep -c x .tool/cache/n)","start":"node dist/a.js"}'
  (cd "$P" && npm install --silent --no-audit --no-fund ms@2.1.3 >/dev/null 2>&1; rm -rf node_modules)
  none='[image]\nenabled = false\n'
  printf '[step.build]\ncache = [".tool/cache"]\noutputs = ["dist", ".tool"]\n[cache]\nfolder = ".shared"\n'"$none" > "$P/ciforge.toml"
  run -v; ok "results are stored in a folder" '[ $code = 0 ] && has "stored" && has RUNS=1 && [ -n "$(ls "$P/.shared/v1/blobs")" ]'
  run; ok "the shared folder isn't a source" 'has " 0 ran" && ! has stored'
  machine 2; run; ok "another machine runs nothing" '[ $code = 0 ] && has " 0 ran" && has "(2 from the shared cache)"'
  machine 3; echo '// edit' >> "$P/a.js"; run -v
  ok "after an edit, node_modules and the tool cache come from the shared cache" 'has "from the shared cache" && ! has "added 1 package" && has RUNS=2'
  run --no-cache -v build; ok "--no-cache starts tools without their cache" 'has RUNS=1'
  ok "a tool cache isn't among the kept files" '! (for b in "$CIFORGE_CACHE"/blobs/*; do tar -tzf "$b"; done | grep -q "^app/.tool/cache")'
  machine 4; for b in "$P"/.shared/v1/blobs/*; do rm -f "$b"; echo junk > "$b"; done
  printf '[step.build]\ncache = [".tool/cache"]\n[step.use]\nrun = "ls dist"\nneeds = ["build"]\n[cache]\nfolder = ".shared"\n'"$none" > "$P/ciforge.toml"
  run; ok "damaged archives only cost time" '[ $code = 0 ]'
  rm -rf "$P/.shared"; mkdir "$T/remote"
  printf '[step.use]\nrun = "ls dist"\nneeds = ["build"]\n[cache]\nget = "cp %s/$(echo $CIFORGE_KEY | tr / _) $CIFORGE_FILE"\nput = "echo $CIFORGE_KEY >> %s/log; cp $CIFORGE_FILE %s/$(echo $CIFORGE_KEY | tr / _)"\n'"$none" "$T/remote" "$T/remote" "$T/remote" > "$P/ciforge.toml"
  machine 5; run; ok "commands can store results" '[ $code = 0 ] && has stored && grep -q v1/blobs/ "$T/remote/log"'
  machine 6; run; ok "commands can bring them back" '[ $code = 0 ] && has " 0 ran"'
  machine 7; printf '[step.use]\nrun = "ls -l dist"\nneeds = ["build"]\n' > "$T/top"; { cat "$T/top"; sed -n '/^\[cache\]/,$p' "$P/ciforge.toml"; } > "$T/new"; cp "$T/new" "$P/ciforge.toml"
  run use; ok "files are fetched for a step that needs them" '[ $code = 0 ] && has "1 ran" && has "from the shared cache" && [ -n "$(ls "$CIFORGE_CACHE/blobs")" ]'
  machine 8; rm -f "$T"/remote/v1_blobs_*; echo '// again' >> "$T/top"; printf '[step.use]\nrun = "ls -la dist"\nneeds = ["build"]\n' > "$T/top"; { cat "$T/top"; sed -n '/^\[cache\]/,$p' "$P/ciforge.toml"; } > "$T/new"; cp "$T/new" "$P/ciforge.toml"
  : > "$T/remote/log"; run use; ok "a missing archive is built and stored again" '[ $code = 0 ] && grep -q v1/blobs/ "$T/remote/log"'
  printf '[cache]\nget = "cp %s/$(echo $CIFORGE_KEY | tr / _) $CIFORGE_FILE"\nput = "echo NO >> %s/log"\nput_if = "env.CAN_PUT"\n'"$none" "$T/remote" "$T/remote" > "$P/ciforge.toml"
  : > "$T/remote/log"; echo '// 3' >> "$P/a.js"; run; ok "put_if stops storing" '[ $code = 0 ] && [ ! -s "$T/remote/log" ] && ! has stored'
  printf '[cache]\nget = "no-such-command"\nput = "echo no access >&2; exit 1"\n'"$none" > "$P/ciforge.toml"
  echo '// 4' >> "$P/a.js"; run; ok "a broken shared cache is reported, and the build goes on" '[ $code = 0 ] && has "get\` can'"'"'t run"'
  printf '[cache]\nget = "exit 1"\nput = "echo no access >&2; exit 1"\n'"$none" > "$P/ciforge.toml"
  echo '// 5' >> "$P/a.js"; run; ok "a failed put is reported" '[ $code = 0 ] && has "no access"'
  printf '[cache]\nput = "x"\n' > "$P/ciforge.toml"; run; ok "a bad [cache] is explained" '[ $code = 2 ] && has "[cache] needs"'
  ;;
parts|partsnative)
  app '{"test":"echo tests with $DB $LOCAL; exit ${RC:-0}"}'
  # said STEP TEXT: a line of that step's output, not its command
  said() { grep -qE "\[$1\] +${2:-}" <<<"$out"; }
  toml() { cat > "$P/ciforge.toml"; printf '[image]\nenabled = false\n' >> "$P/ciforge.toml"; }
  order() { sed -n 's/^[0-9:]* \[test\] *//p' <<<"$out" | grep -E '^(✓|✗|▸) |^(tests|post|after|setup)' | sed -E 's/ [0-9.]+m?s$//' | tr '\n' ','; }
  full() { toml <<E
[step.test]
pre_run = """
echo setup; export LOCAL=loc
echo DB=one >> \$CIFORGE_ENV
"""
post_run = "echo post \$DB \$LOCAL; echo COVER=90 >> \$CIFORGE_ENV"
always = "echo after \$CIFORGE_STATUS,\$CIFORGE_FAILED_IN,\$CIFORGE_EXIT_CODE db=\$DB local=\$LOCAL; echo LATE=1 >> \$CIFORGE_ENV"
env = { RC = "$1" }
[step.report]
needs = ["test"]
run = "echo got \$DB \$COVER late=\$LATE"
E
  }
  full 0; run test report; ok "parts run in order around the default command" '[ $code = 0 ] && [ "$(order)" = "▸ pre_run: echo setup; export LOCAL=loc ...,setup,✓ pre_run,▸ npm run test,tests with one loc,✓ run,▸ post_run: echo post \$DB \$LOCAL; echo COVER=90 >> \$CIFORGE_ENV,post one loc,✓ post_run,▸ always: echo after \$CIFORGE_STATUS,\$CIFORGE_FAILED_IN,\$CIFORGE_EXIT_CODE db=\$DB local=\$LOCAL; echo LATE=1 >> \$CIFORGE_ENV,after passed,,0 db=one local=,✓ always,✓," ]'
  ok "later steps get what the parts wrote, but not always" 'has "got one 90 late="  && ! has "late=1"'
  run test report; ok "a cached step runs none of its parts" '[ $code = 0 ] && has " 0 ran" && ! has setup'
  full 3; run test report; ok "after a failure only always runs" '[ $code = 1 ] && has "✗ run failed (exit code 3)" && has "after failed,run,3 db=one" && ! said test "post " && ! said report'
  toml <<'E'
[step.a]
pre_run = "exit 5"
run = "echo ran"
always = "echo after $CIFORGE_FAILED_IN $CIFORGE_EXIT_CODE; exit 9"
[step.b]
run = "echo fine"
post_run = "false"
[step.c]
run = "echo fine"
always = "exit 9"
E
  run a; ok "a failed pre_run stops the step" '[ $code = 1 ] && has "✗ pre_run failed (exit code 5)" && has "after pre_run 5" && ! said a ran && has "(exit code 9)"'
  run b; ok "a failed post_run fails the step" '[ $code = 1 ] && has "✗ post_run failed (exit code 1)"'
  run c; ok "a failed always only warns" '[ $code = 0 ] && has "always\` of step \`c\` failed"'
  toml <<'E'
[step.slow]
timeout = 2
run = "(sleep 30; echo leaked) & sleep 30"
always = "echo after $CIFORGE_FAILED_IN $CIFORGE_EXIT_CODE; ps ax 2>/dev/null | grep -c '[s]leep 30' || true"
[step.early]
pre_run = "exit 0"
run = "echo ran"
E
  t=$(date +%s); run slow; ok "always runs after a timeout" '[ $code = 1 ] && has "took too long" && has "after run 124" && [ $(($(date +%s) - t)) -lt 15 ]'
  run early; ok "exit 0 in pre_run is an error, not a pass" '[ $code = 1 ] && has "ended the whole step"'
  watch() { toml <<E
[step.test]
run = "exit $1"
[step.build]
run = "sleep 1; echo built"
[step.after]
needs = ["test"]
run = "echo normal"
[step.alert]
needs = ["test", "build", "after"]
if = "steps.test == 'failed' || steps.build == 'failed'"
run = "echo ALERTED"
[step.info]
needs = ["after"]
if = "steps.after == 'skipped'"
run = "echo AFTER-SKIPPED"
E
  }
  watch 1; run; ok "a step can run because another failed" '[ $code = 1 ] && said alert ALERTED && said info AFTER-SKIPPED && ! said after normal'
  run; ok "and again next time" '[ $code = 1 ] && said alert ALERTED'
  watch 0; run; ok "it is skipped when all passed" '[ $code = 0 ] && said after normal && ! said alert && ! said info'
  run; ok "then nothing is left to do" '[ $code = 0 ] && has " 0 ran" && ! has ALERTED'
  sed 's/, "build", "after"\]/]/' "$P/ciforge.toml" > "$T/x"; cp "$T/x" "$P/ciforge.toml"
  run plan; ok "asking about a step that isn't in needs is explained" '[ $code != 0 ] && has "asks about \`build\`"'
  printf '[image]\nif = "steps.test == '"'failed'"'"\n' > "$P/ciforge.toml"; run plan; ok "steps.NAME is only for steps" '[ $code = 2 ] && has "only works in a step"'
  if [ "$g" = parts ]; then
    echo '{"name":"x","version":"1.0.0","scripts":{"start":"node a.js"},"dependencies":{"ms":"2.1.3"}}' > "$P/package.json"; (cd "$P" && npm install --package-lock-only --silent --no-audit --no-fund >/dev/null 2>&1)
    printf '[install]\npre_run = "echo logging in"\nalways = "echo done with install"\n[step.test]\nrun = "ls node_modules"\n[image]\nname = "%s"\n' $img > "$P/ciforge.toml"
    run; ok "install has parts too, and the image works" '[ $code = 0 ] && has "logging in" && has "done with install" && docker run --rm $img:latest | grep -q hello'
  fi
  ;;
shapes)
  lock() { (cd "$P" && rm -rf node_modules && npm install --package-lock-only --silent --no-audit --no-fund >/dev/null 2>&1); }
  echo '{"name":"cf-e2e-shapes","version":"1.0.0","scripts":{"prepare":"husky","start":"node a.js"},"dependencies":{"ms":"2.1.3"},"devDependencies":{"husky":"9.1.7"}}' > "$P/package.json"
  echo 'console.log("up", require("ms")("1s"))' > "$P/a.js"; lock
  run; ok "a prepare script with a dev tool (husky)" '[ $code = 0 ] && [ "$(docker run --rm $img:latest)" = "up 1000" ]'
  echo '{"name":"cf-e2e-shapes","version":"1.0.0","scripts":{"prepare":"npm run build","build":"mkdir -p dist && cp a.js dist/","start":"node dist/a.js"},"dependencies":{"ms":"2.1.3"}}' > "$P/package.json"; lock
  run; ok "a prepare script that builds" '[ $code = 0 ] && [ "$(docker run --rm $img:latest)" = "up 1000" ]'
  echo 20 > "$P/.nvmrc"; run plan; ok ".nvmrc chooses the image" 'has "node:20-slim"'; rm "$P/.nvmrc"
  app '{"test":"echo tested"}'; run; ok "a library has no image" '[ $code = 0 ] && has "no image:" && has "✓ test"'
  run --push; ok "asking for an image without a start command is an error" '[ $code = 2 ]'
  mv "$P/package-lock.json" "$P/yarn.lock"; run; ok "Yarn is explained" '[ $code = 2 ] && has "uses Yarn"'; rm "$P/yarn.lock"
  mkdir -p "$P/packages/util" "$P/apps/api" "$P/apps/web"
  echo '{"name":"cf-e2e-shapes","private":true,"workspaces":["packages/*","apps/*"]}' > "$P/package.json"
  echo '{"name":"@m/util","version":"1.0.0","main":"dist/i.js","scripts":{"build":"mkdir -p dist && cp i.js dist/"},"dependencies":{"ms":"2.0.0"}}' > "$P/packages/util/package.json"
  echo 'module.exports = "util " + require("ms")("1s")' > "$P/packages/util/i.js"
  echo '{"name":"@m/api","version":"1.0.0","scripts":{"build":"node -p \"require(\\\"@m/util\\\")\" && mkdir -p dist && cp i.js dist/","start":"node dist/i.js"},"dependencies":{"@m/util":"1.0.0","ms":"2.1.3"}}' > "$P/apps/api/package.json"
  echo 'console.log("api", require("ms/package.json").version, require("@m/util"), process.cwd())' > "$P/apps/api/i.js"
  echo '{"name":"@m/web","version":"1.0.0","dependencies":{"picocolors":"1.1.1"}}' > "$P/apps/web/package.json"
  printf '[image]\npackage = "apps/api"\n' > "$P/ciforge.toml"; lock
  run; ok "a workspace builds, and one of its apps runs" '[ $code = 0 ] && has "✓ build" && [ "$(docker run --rm $img:latest)" = "api 2.1.3 util 1000 /app/apps/api" ]'
  ok "the image leaves out what only other apps need" '! docker run --rm $img:latest sh -c "find / -name picocolors -type d 2>/dev/null" | grep -q .'
  CIFORGE_WORKER_IMAGE=host run; ok "a workspace with the machine's own tools" '[ $code = 0 ] && [ "$(docker run --rm $img:latest)" = "api 2.1.3 util 1000 /app/apps/api" ]'
  echo '// x' >> "$P/apps/api/i.js"; run -v; ok "an edit doesn't install again" '[ $code = 0 ] && ! has "added"'
  printf '[image]\npackage = "apps/nope"\n' > "$P/ciforge.toml"; run; ok "an unknown package is explained" '[ $code = 2 ] && has "apps/nope"'
  ;;
steps)
  app '{"lint":"echo linting","test":"test -f a.js","build":"mkdir -p dist && cp a.js dist/","start":"node dist/a.js"}'
  run; ok "default steps pass" '[ $code = 0 ] && has "✓ build"'
  run; ok "second run is fully cached" '[ $code = 0 ] && has " 0 ran"'
  echo '// x' >> "$P/a.js"; run; ok "an edit reruns steps" 'has " 0 cached"'
  echo '# docs' > "$P/README.md"; run; echo 'more' >> "$P/README.md"; run
  ok "a README edit reruns nothing" '[ $code = 0 ] && has " 0 ran"'
  printf '[step.docs]\nrun = "cat README.md"\ninputs = ["*.md"]\n[step.test]\nrun = "cat README.md"\n' > "$P/ciforge.toml"
  run -v docs; ok "a step can ask for docs" '[ $code = 0 ] && has more'
  run test; ok "a step that didn't ask can't read them" '[ $code = 1 ] && has "No such file"'
  printf '[step.test]\nrun = "echo custom-$WHO; ls /host /w; id -u; grep CapEff /proc/self/status"\n[step.test.env]\nWHO = "me"\n' > "$P/ciforge.toml"
  run -v test; ok "a command can be replaced" 'has custom-me'
  ok "steps are unprivileged and can't see the cache" 'has 1000 && has "0000000000000000" && ! has steps && ! has deps'
  printf '[step.test]\nrun = "cat a.js"\ninputs = ["dist/**"]\n' > "$P/ciforge.toml"
  run test; ok "undeclared inputs are missing, not silently stale" '[ $code = 1 ] && has "No such file"'
  printf '[step.test]\nrun = "grep hello dist/a.js"\nneeds = ["build"]\n' > "$P/ciforge.toml"
  run test; ok "needs passes files along" '[ $code = 0 ]'
  printf '[step.gen]\nrun = "mkdir -p src/gen && echo made > src/gen/x"\noutputs = ["src/gen/**"]\n[step.test]\nrun = "grep made src/gen/x"\nneeds = ["gen"]\n' > "$P/ciforge.toml"
  run test; ok "outputs takes folder/**" '[ $code = 0 ]'
  printf '[step.a]\nrun = "echo first; sleep 3; echo second"\n[step.b]\nrun = "sleep 1; echo middle; exit 4"\n[image]\nenabled = false\n' > "$P/ciforge.toml"
  "$bin" -C "$P" a b > "$T/live" 2>&1 & w=$!; early=; for i in $(seq 60); do if grep -q '\] *first$' "$T/live"; then kill -0 $w 2>/dev/null && ! grep -q '\] *second$' "$T/live" && early=1; break; fi; sleep 0.1; done
  wait $w; code=$?; out=$(cat "$T/live"); ok "output appears while a step is running" '[ -n "$early" ] && [ $code = 1 ]'
  ok "each line has the time and its step, in the order it happened" '[ "$(grep -oE "^[0-9]{2}:[0-9]{2}:[0-9]{2} \[[ab]\] (first|middle|second)$" <<<"$out" | cut -d" " -f2- | tr "\n" ,)" = "[a] first,[b] middle,[a] second," ]'
  run -q b; ok "-q shows output only of what failed" '[ $code = 1 ] && has "| middle" && ! grep -q "\[b\]" <<<"$out"'
  ok "nothing of the live output is left behind" '[ -z "$(ls "$CIFORGE_CACHE/live")" ]'
  printf '[step.lint]\nrun = "echo broken; exit 3"\n' > "$P/ciforge.toml"
  run; ok "a failure stops the image and shows the log" '[ $code = 1 ] && has "| broken" && has "- image"'
  ok "logs are kept, and private" '[ "$(cat "$CIFORGE_CACHE"/logs/*/lint.log)" = broken ] && [ "$(ls -ld "$CIFORGE_CACHE/logs" | cut -c1-10)" = drwx------ ]'
  ok "piped output has no escape codes" '! grep -q "$esc" <<<"$out"'
  FORCE_COLOR=1 run; ok "color can be forced" 'grep -q "$esc" <<<"$out"'
  run; ok "failures are never cached" '[ $code = 1 ] && has "✗ lint"'
  printf '[step.lint]\nrun = "sleep 60"\ntimeout = 1\n' > "$P/ciforge.toml"
  run lint; ok "timeout" '[ $code = 1 ] && has "stopped after 1s"'
  printf '[step.lint]\nrun = "true"\noutputs = ["nope"]\n' > "$P/ciforge.toml"
  run lint; ok "missing outputs fail" '[ $code = 1 ] && has "did not write"'
  printf '[step.lint]\nrun = "echo token=$SECRET"\npass_env = ["SECRET"]\n' > "$P/ciforge.toml"
  SECRET=s1 run -v lint; ok "pass_env" 'has token=s1'
  SECRET=s2 run -v lint; ok "pass_env changes the key" 'has token=s2'
  printf '[step.lint]\nrun = "echo $APP_ONE-$APP_TWO-$OTHER-; command -v node; echo home=$HOME"\npass_env = ["APP_*"]\n' > "$P/ciforge.toml"
  APP_ONE=1 APP_TWO=2 OTHER=3 run -v lint; ok "pass_env takes a pattern" 'has "1-2--"'
  sed -i.bak 's/APP_\*/*/' "$P/ciforge.toml"
  APP_ONE=1 APP_TWO=2 OTHER=3 run -v lint; ok "pass_env * passes the shell but keeps the container's own PATH and HOME" 'has "1-2-3-" && has /usr/local/bin/node && has "home=/tmp"'
  APP_ONE=1 APP_TWO=2 OTHER=3 SHLVL=9 TERM_SESSION_ID=new run lint; ok "a new terminal window doesn't defeat the cache" 'has "lint         cached"'
  printf '[step.lint]\nrun = "true"\npass_env = ["NOT_SET_ANYWHERE"]\n' > "$P/ciforge.toml"
  run lint; ok "an unset variable gives a warning" '[ $code = 0 ] && has NOT_SET_ANYWHERE && has warning'
  printf '[project]\npass_env = ["APP_*"]\n[env]\nMODE = "all"\nLEVEL = "all"\n[step.lint]\nrun = "echo lint-$APP_ONE-$MODE-$LEVEL-"\n[step.lint.env]\nLEVEL = "own"\n' > "$P/ciforge.toml"
  sed -i.bak 's/"test":"[^"]*"/"test":"echo test-$APP_ONE-$MODE-$LEVEL-"/' "$P/package.json"
  APP_ONE=1 run -v lint test; ok "global variables reach every step, and a step's own win" 'has lint-1-all-own- && has test-1-all-all-'
  APP_ONE=2 run -v lint test; ok "a global variable's new value reruns the steps" 'has lint-2-all-own- && has test-2-all-all-'
  cat > "$P/ciforge.toml" <<'E'
[step.version]
run = '''echo "VERSION=1.2 it's \$HOME" >> $CIFORGE_ENV; echo MODE=dev >> $CIFORGE_ENV'''
[step.mid]
run = "echo mid-$VERSION-; echo MODE=mid >> $CIFORGE_ENV"
needs = ["version"]
[step.last]
run = "echo last-$VERSION-$MODE-"
needs = ["mid"]
[step.own]
run = "echo own-$MODE-"
needs = ["version"]
[step.own.env]
MODE = "mine"
[step.apart]
run = "echo apart-$VERSION-"
E
  run -v version mid last own apart
  ok "variables reach later steps, through steps in between" "has \"mid-1.2 it's \\\$HOME-\" && has \"last-1.2 it's \\\$HOME-mid-\""
  ok "a step's own value wins, and unrelated steps get nothing" 'has own-mine- && has apart--'
  # no backup file in the project: that would be a changed input
  sed 's/echo last/echo again/' "$P/ciforge.toml" > "$T/new.toml"; cp "$T/new.toml" "$P/ciforge.toml"; run -v last
  ok "variables from cached steps still arrive" "has 'mid          cached' && has \"again-1.2 it's \\\$HOME-mid-\""
  printf '[step.lint]\nrun = "echo oops >> $CIFORGE_ENV"\n' > "$P/ciforge.toml"
  run lint; ok "a bad line fails the step" '[ $code = 1 ] && has "KEY=value"'
  cat > "$P/ciforge.toml" <<'E'
[step.check]
run = "echo RUN_E2E=$WANT >> $CIFORGE_ENV"
pass_env = ["WANT"]
[step.e2e]
run = "echo e2e-ran"
needs = ["check"]
if = "env.RUN_E2E == 'true'"
[step.after]
run = "echo after-$RUN_E2E-"
needs = ["e2e"]
[step.deploy]
run = "echo deploying"
if = "branch == 'main'"
E
  WANT=true run -v e2e; ok "if reads a variable from an earlier step" '[ $code = 0 ] && has e2e-ran'
  WANT=no run -v after; ok "a false if skips the step, and says why; steps after it still run" "[ \$code = 0 ] && has \"skipped: env.RUN_E2E == 'true' is false\" && ! has e2e-ran && has after--"
  WANT=no run e2e after; ok "a skipped step stays skipped without running anything" 'has " 0 ran" && has "1 skipped"'
  git -C "$P" init -q -b main; run -v deploy; ok "if knows the branch" 'has deploying'
  git -C "$P" checkout -q -b dev; run deploy; ok "another branch" '[ $code = 0 ] && has "skipped: branch" && has "0 ran"'
  git -C "$P" checkout -q -b main; run deploy; ok "back on the first branch, the result is still cached" 'has "deploy       cached"'
  GITHUB_REF_TYPE=branch GITHUB_REF_NAME=7/merge GITHUB_HEAD_REF=main run deploy; ok "a pull request isn't main" 'has "skipped: branch"'
  printf '[step.build]\nif = "tag"\n' > "$P/ciforge.toml"; run --push; ok "no build, no image, no push" '[ $code = 0 ] && has "needs files from build" && ! has "push  "'
  printf '[image]\nif = "branch == '"'x'"'"\n' > "$P/ciforge.toml"; run; ok "the image can have an if" '[ $code = 0 ] && has "✓ build" && ! has prod-deps && has "image        skipped"'
  printf '[step.lint]\nif = "branch = main"\n' > "$P/ciforge.toml"; run; ok "a bad if is explained" '[ $code = 2 ] && has "step.lint.if"'
  rm -rf "$P/.git"
  printf '[step.lint]\nrun = "getent hosts host.docker.internal"\n' > "$P/ciforge.toml"
  run lint; ok "steps can find the host machine" '[ $code = 0 ]'
  run clean; root=$(cd "$P" && pwd -P)
  ok "clean removes the worker and its volume" 'has "removed worker" && [ -z "$(docker ps -aq --filter "label=ciforge.root=$root")" ] && [ ! -d "$CIFORGE_CACHE/blobs" ]'
  ;;
image)
  app '{"build":"mkdir -p dist && cp a.js dist/ && chmod +x dist/a.js && ln -s a.js dist/link.js","start":"node dist/link.js"}'
  printf '[image.env]\nWHO = "layers"\n' > "$P/ciforge.toml"
  run; out+=$(docker run --rm "$img"); ok "native image runs as node, with env and symlinks" 'has "hello layers 1000"'
  a=$(docker image inspect -f '{{.Id}}' "$img"); run --no-cache; b=$(docker image inspect -f '{{.Id}}' "$img")
  ok "the same input gives the same image" '[ "$a" = "$b" ]'
  printf '[image]\nrun = "echo tool=$CIFORGE_IMAGE; ls $CIFORGE_CONTEXT/dist"\n' > "$P/ciforge.toml"
  run -v; ok "custom image tool gets the name and built files" '[ $code = 0 ] && has "tool=$img:latest" && has link.js'
  printf 'FROM node:22-slim\nCOPY dist /d\nCMD ["node","/d/a.js"]\n' > "$P/Dockerfile"
  printf '[image]\nbuilder = "buildkit"\n' > "$P/ciforge.toml"
  run -v --tag bk; out+=$(docker run --rm "$img:bk"); ok "buildkit uses the Dockerfile" 'has "hello nobody 0"'
  ;;
pnpm)
  app '{"test":"node a.js","start":"node a.js"}'; rm "$P/package-lock.json"
  echo '{"name":"cf-e2e-pnpm","version":"1.0.0","packageManager":"pnpm@9.15.4","scripts":{"test":"is-odd-check || node a.js","start":"node a.js"},"dependencies":{"is-odd":"3.0.1"},"devDependencies":{"is-even":"1.0.0"}}' > "$P/package.json"
  echo 'console.log("odd", require("is-odd")(3))' > "$P/a.js"
  (cd "$P" && npx -y pnpm@9.15.4 install --lockfile-only >/dev/null 2>&1)
  run -v; ok "pnpm install and test" '[ $code = 0 ] && has "odd true"'
  out+=$(docker run --rm "$img"; docker run --rm "$img" ls node_modules); ok "image has production deps only" 'has "odd true" && [ "$(docker run --rm $img ls node_modules)" = is-odd ]'
  run; ok "cached" 'has " 0 ran"'
  ;;
push)
  app '{"start":"node a.js"}'
  docker run -d --name cf-e2e-registry -p 127.0.0.1:38555:5000 registry:2 >/dev/null 2>&1
  printf '[image]\nname = "localhost:38555/%s"\n' "$img" > "$P/ciforge.toml"
  sleep 1; run --push --tag v1; ok "push" '[ $code = 0 ] && has "✓ push"'
  docker rmi -f "localhost:38555/$img:v1" >/dev/null 2>&1
  out+=$(docker run --rm "localhost:38555/$img:v1" 2>&1); ok "the pushed image pulls and runs" 'has "hello nobody 1000"'
  ;;
native)
  app '{"lint":"uname -s; pwd","test":"test -f a.js","build":"mkdir -p dist && cp a.js dist/ && ln -s a.js dist/link.js && chmod +x dist/a.js","start":"node dist/link.js"}'
  # no Docker in PATH: these steps must not need it
  for t in node npm; do ln -s "$(command -v $t)" "$nodocker/$t"; done
  real=$PATH; PATH=$nodocker:/usr/bin:/bin:/usr/sbin:/sbin
  run -v lint test build; ok "steps run on this machine, without Docker" '[ $code = 0 ] && has "$(uname -s)" && has "3 ran"'
  run lint test build; ok "cached" 'has " 0 ran"'
  ok "the project folder is untouched" '[ ! -e "$P/dist" ]'
  run; ok "without Docker only the image is skipped, with a warning" '[ $code = 0 ] && has "no Docker, so" && has "image is skipped" && has "✓ passed"'
  run --push; ok "asking for the image without Docker is an error" '[ $code = 2 ] && has "needs Docker"'
  run --tag v1; ok "so is naming a tag for it" '[ $code = 2 ] && has "needs Docker"'
  printf '[step.a]\nrun = "echo a > shared; sleep 1; cat shared"\n[step.b]\nrun = "echo b > shared; sleep 1; cat shared"\n[step.env]\nrun = "echo home=$HOME other=$OTHER- ci=$CI; pwd"\n' > "$P/ciforge.toml"
  OTHER=1 run -v a b env; ok "parallel steps don't overwrite each other" 'grep -q "\[a\] *a$" <<<"$out" && grep -q "\[b\] *b$" <<<"$out"'
  ok "steps get HOME but not unlisted variables" 'has "home=$HOME other=- ci=true"'
  printf '[step.a]\nrun = "echo first; sleep 3; echo second"\n[step.b]\nrun = "sleep 1; echo middle; exit 4"\n[image]\nenabled = false\n' > "$P/ciforge.toml"
  "$bin" -C "$P" a b > "$T/live" 2>&1 & w=$!; early=; for i in $(seq 60); do if grep -q '\] *first$' "$T/live"; then kill -0 $w 2>/dev/null && ! grep -q '\] *second$' "$T/live" && early=1; break; fi; sleep 0.1; done
  wait $w; code=$?; out=$(cat "$T/live"); ok "output appears while a step is running" '[ -n "$early" ] && [ $code = 1 ]'
  ok "each line has the time and its step, in the order it happened" '[ "$(grep -oE "^[0-9]{2}:[0-9]{2}:[0-9]{2} \[[ab]\] (first|middle|second)$" <<<"$out" | cut -d" " -f2- | tr "\n" ,)" = "[a] first,[b] middle,[a] second," ]'
  run -q b; ok "-q shows output only of what failed" '[ $code = 1 ] && has "| middle" && ! grep -q "\[b\]" <<<"$out"'
  ok "nothing of the live output is left behind" '[ -z "$(ls "$CIFORGE_CACHE/live")" ]'
  printf '[step.gen]\nrun = "mkdir -p src/gen && echo made > src/gen/x && echo V=7 >> $CIFORGE_ENV"\noutputs = ["src/gen/**"]\n[step.use]\nrun = "cat src/gen/x; echo v=$V"\nneeds = ["gen"]\n[step.nothing]\nrun = "true"\noutputs = ["a.js"]\n' > "$P/ciforge.toml"
  run -v use; ok "files and variables reach later steps" 'grep -q "\[use\] *made$" <<<"$out" && has "v=7"'
  run nothing; ok "a file that was already there isn't an output" '[ $code = 1 ] && has "did not write"'
  printf '[step.slow]\nrun = "sleep 77 & sleep 78"\ntimeout = 1\n[step.left]\nrun = "sleep 79 & echo done"\n[step.bad]\nrun = "echo why; exit 3"\n' > "$P/ciforge.toml"
  run slow; ok "timeout" '[ $code = 1 ] && has "stopped after 1s"'
  run left; ok "nothing a step started keeps running" '[ $code = 0 ] && ! pgrep -f "sleep 7[789]" >/dev/null'
  run bad; ok "a failure shows its log" '[ $code = 1 ] && has "| why"'
  "$bin" -C "$P" left >/dev/null 2>&1; printf '[step.long]\nrun = "sleep 76"\n' > "$P/ciforge.toml"
  "$bin" -C "$P" long >/dev/null 2>&1 & w=$!; for i in $(seq 40); do pgrep -f "sleep 76" >/dev/null && break; sleep 0.1; done
  pkill -INT -P $w bash; wait $w; ok "Ctrl-C stops the step" '! pgrep -f "sleep 76" >/dev/null'
  printf '[worker]\ntools = ["no-such-tool"]\n' > "$P/ciforge.toml"
  run lint; ok "a missing tool is named, with what to do" '[ $code = 2 ] && has no-such-tool && has "[worker] image"'
  rm "$P/ciforge.toml"
  # a run that was killed leaves its folder; the next one takes over
  d=$(echo "$CIFORGE_CACHE"/native/*/run); mkdir -p "$d/lint"; echo 999999 > "$d/lint/pid"
  run -v --no-cache lint; ok "leftovers of a killed run are taken over" '[ $code = 0 ] && has "run/lint/app"'
  PATH=$real; npm install --silent --prefix "$T/pn" pnpm@10 left-pad@1.3.0 >/dev/null 2>&1; ln -s "$T/pn/node_modules/.bin/pnpm" "$nodocker/pnpm"; PATH=$nodocker:/usr/bin:/bin:/usr/sbin:/sbin
  mkdir "$T/pp"; echo '{"name":"pp","version":"1.0.0","dependencies":{"left-pad":"1.3.0"},"scripts":{"test":"node -e \"console.log(require('"'left-pad'"')('"'ok'"',5))\""}}' > "$T/pp/package.json"
  (cd "$T/pp" && "$T/pn/node_modules/.bin/pnpm" install --lockfile-only >/dev/null 2>&1)
  out=$("$bin" -C "$T/pp" -v test 2>&1); code=$?; ok "pnpm" '[ $code = 0 ] && has "    ok"'
  if (PATH=$real; command -v mvn && java -version) >/dev/null 2>&1; then
    m=$T/mv; mkdir -p "$m/src/main/java/x"; v=$(PATH=$real; java -version 2>&1 | sed -n '1s/.*"\([0-9]*\).*/\1/p')
    echo "<project><modelVersion>4.0.0</modelVersion><groupId>x</groupId><artifactId>cf-mv</artifactId><version>1</version><properties><maven.compiler.release>$v</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties><build><plugins><plugin><artifactId>maven-jar-plugin</artifactId><configuration><archive><manifest><mainClass>x.Main</mainClass></manifest></archive></configuration></plugin></plugins></build></project>" > "$m/pom.xml"
    echo 'package x; public class Main { public static void main(String[] a) { System.out.println("hi"); } }' > "$m/src/main/java/x/Main.java"
    out=$(PATH=$nodocker:$real "$bin" -C "$m" verify 2>&1); code=$?; ok "Maven builds and its jar is found" '[ $code = 0 ] && has "✓ verify"'
    b=$(ls "$CIFORGE_CACHE"/blobs/* | while read -r f; do tar tzf "$f"; done); ok "the jar is kept for the image" 'grep -q "app/app.jar" <<<"$b"'
  else echo "note native: no Maven on this machine, not tested"; fi
  w=$T/mw; mkdir "$w"; echo '<project><modelVersion>4.0.0</modelVersion><groupId>x</groupId><artifactId>cf-mw</artifactId><version>1</version></project>' > "$w/pom.xml"
  printf '#!/bin/sh\necho wrapper "$@"\n' > "$w/mvnw"; chmod +x "$w/mvnw"; printf '[image]\nenabled = false\n[step.verify]\nrun = "./mvnw -B verify"\n' > "$w/ciforge.toml"
  out=$("$bin" -C "$w" -v 2>&1); code=$?; ok "a Maven wrapper works without mvn" '[ $code = 0 ] && has "wrapper -B verify"'
  run clean; ok "clean works without Docker" '[ $code = 0 ] && [ ! -d "$CIFORGE_CACHE/native" ]'
  PATH=$real
  if docker info >/dev/null 2>&1; then
    echo '{"name":"x","version":"1.0.0"}' > /dev/null
    run; out+=$(docker run --rm "$img" 2>&1); ok "the image runs on Linux" '[ $code = 0 ] && has "hello nobody 1000"'
    a=$(docker image inspect -f '{{.Id}}' "$img"); run --no-cache; b=$(docker image inspect -f '{{.Id}}' "$img"); ok "the same input gives the same image" '[ "$a" = "$b" ]'
    if [ "$(uname)" = Darwin ]; then
    printf '[step.build]\nrun = "mkdir -p dist && cp /bin/ls dist/tool && cp a.js dist/"\n' > "$P/ciforge.toml"
    run; ok "a Mac program can't slip into the image" '[ $code = 1 ] && has "dist/tool" && has "can'"'"'t run in a Linux image"'
    fi
  fi
  ;;
prune)
  app '{"build":"mkdir -p dist && cp a.js dist/","start":"node dist/a.js"}'
  printf '[image]\nenabled = false\n' > "$P/ciforge.toml"
  count() { ls "$CIFORGE_CACHE/$1" | wc -l | tr -d ' '; }
  age() { find "$@" -exec touch -t 202001010000 {} +; }
  run; echo '// v2' >> "$P/a.js"; run; before=$(count blobs)
  age "$CIFORGE_CACHE/steps" "$CIFORGE_CACHE/blobs" "$CIFORGE_CACHE/src" -type f
  run; run prune
  ok "old results go, the one in use stays" '[ $code = 0 ] && [ $before = 2 ] && [ $(count blobs) = 1 ] && [ $(count steps) = 1 ] && [ $(count src) = 0 ]'
  run; ok "a pruned cache still has the last result" '[ $code = 0 ] && has " 0 ran"'
  w=$(docker ps -q --filter "label=ciforge.root=$(cd "$P" && pwd -P)")
  docker exec "$w" sh -c 'touch -d 2020-01-01 /w/used/*'; run prune
  ok "old copies inside the worker go" '[ -z "$(docker exec "$w" find /w/src /w/used -mindepth 1)" ]'
  run --no-cache; ok "steps rebuild what was pruned" '[ $code = 0 ] && has " 1 ran"'
  age "$CIFORGE_CACHE/steps" "$CIFORGE_CACHE/blobs" "$CIFORGE_CACHE/pruned" -type f
  echo '// v3' >> "$P/a.js"; run; ok "pruning happens by itself once a day" '[ $code = 0 ] && [ $(count blobs) = 1 ]'
  name=$(ls "$CIFORGE_CACHE/worker" | grep '^ciforge-'); age "$CIFORGE_CACHE/worker" -type f; run prune
  ok "workers nobody uses go, with their volume" 'has "removed worker $name" && ! docker volume inspect "$name" >/dev/null 2>&1 && ! docker inspect "$name" >/dev/null 2>&1'
  run --no-cache; run stop; run clean
  ok "clean after stop removes the volume" 'has "removed worker" && ! docker volume inspect "$name" >/dev/null 2>&1'
  CIFORGE_CACHE_DAYS=soon run; ok "a bad limit is an error" '[ $code = 2 ] && has CIFORGE_CACHE_DAYS'
  ;;
host)
  if [ "$(uname)" != Linux ]; then
    # no Linux machine here, so a volume plays one; the tools also have to exist on this Mac
    export CIFORGE_HOST_ROOT=cf-e2e-host-$$
    docker run --rm -v "$CIFORGE_HOST_ROOT:/r" node:22-slim sh -c 'cp -a /bin /lib* /usr /etc /home /r/; printf "#!/bin/sh\necho git version fake\n" > /r/usr/bin/git; chmod +x /r/usr/bin/git; mkdir -p /r/var /r/run'
    export PATH=$PATH:/usr/local/bin:/usr/bin:/bin
  fi
  app '{"lint":"git --version","test":"test -f a.js","build":"mkdir -p dist && cp a.js dist/","start":"node dist/a.js"}'
  run plan; ok "the default is this machine's tools" 'has "own tools"'
  printf '[worker]\nimage = "node:22-slim"\n' > "$P/ciforge.toml"; run plan; ok "a named image wins" 'has "in node:22-slim"'
  printf '[worker]\nimage = "host"\ntools = ["git"]\n' > "$P/ciforge.toml"
  run -v; ok "steps use a tool from the machine" '[ $code = 0 ] && has "git version"'
  out=$(docker run --rm "$img"); ok "the image works" 'has "hello nobody"'
  run; ok "cached" 'has " 0 ran"'
  printf '[worker]\nimage = "host"\n[step.lint]\nrun = "[ ! -e /h ] && [ ! -e /w ] && [ ! -e /host ] && ! touch $HOME/cf-e2e-was-here && ! touch /usr/cf-e2e && touch /tmp/x here && getent hosts registry.npmjs.org host.docker.internal && id -u && grep CapEff /proc/self/status"\npass_env = ["HOME"]\n' > "$P/ciforge.toml"
  run -v lint; ok "steps can't change the machine or see the cache, and have DNS" '[ $code = 0 ] && has "0000000000000000" && has registry.npmjs.org'
  ok "the project folder is untouched" '[ ! -e "$P/here" ] && [ ! -e "$P/dist" ]'
  printf '[worker]\nimage = "host"\n[step.lint]\ntimeout = 2\npre_run = "export A=1; echo B=2 >> $CIFORGE_ENV"\nrun = "echo $A$B; sleep 30"\nalways = "echo after $CIFORGE_EXIT_CODE $B; id -u; touch /usr/cf-e2e || echo locked"\n' > "$P/ciforge.toml"
  run lint; ok "always runs after a timeout, with the same limits" '[ $code = 1 ] && has "] 12" && has "after 124 2" && has "] locked" && ! has "] 0"'
  printf '[worker]\nimage = "host"\ntools = ["no-such-tool"]\n' > "$P/ciforge.toml"
  run; ok "a missing tool is named" '[ $code != 0 ] && has no-such-tool'
  ;;
maven)
  # two modules, no framework: a library and an app whose manifest points at target/lib
  mkdir -p "$P"/{core,cli}/src/main/java/x
  parent='<parent><groupId>x</groupId><artifactId>cf-e2e-maven</artifactId><version>1</version></parent><modelVersion>4.0.0</modelVersion>'
  echo '<project><modelVersion>4.0.0</modelVersion><groupId>x</groupId><artifactId>cf-e2e-maven</artifactId><version>1</version><packaging>pom</packaging><modules><module>core</module><module>cli</module></modules><properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties></project>' > "$P/pom.xml"
  echo "<project>$parent<artifactId>core</artifactId></project>" > "$P/core/pom.xml"
  echo "<project>$parent<artifactId>cli</artifactId><dependencies><dependency><groupId>x</groupId><artifactId>core</artifactId><version>1</version></dependency></dependencies><build><plugins>
    <plugin><artifactId>maven-dependency-plugin</artifactId><executions><execution><phase>package</phase><goals><goal>copy-dependencies</goal></goals><configuration><outputDirectory>\${project.build.directory}/lib</outputDirectory></configuration></execution></executions></plugin>
    <plugin><artifactId>maven-jar-plugin</artifactId><configuration><archive><manifest><addClasspath>true</addClasspath><classpathPrefix>lib/</classpathPrefix><mainClass>x.Main</mainClass></manifest></archive></configuration></plugin></plugins></build></project>" > "$P/cli/pom.xml"
  echo 'package x; public class Core { public static String hi() { return "hello from core"; } }' > "$P/core/src/main/java/x/Core.java"
  echo 'package x; public class Main { public static void main(String[] a) { System.out.println(Core.hi()); } }' > "$P/cli/src/main/java/x/Main.java"
  run; out+=$(docker run --rm "$img" 2>&1); ok "modules build, and the image runs with its libraries" '[ $code = 0 ] && has "hello from core"'
  run; ok "cached" 'has " 0 ran"'
  a=$(docker image inspect -f '{{.Id}}' "$img"); run --no-cache; b=$(docker image inspect -f '{{.Id}}' "$img")
  echo "note maven: rebuilt image is $([ "$a" = "$b" ] && echo identical || echo different)"
  echo 'package x; class Broken {' > "$P/core/src/main/java/x/Broken.java"
  run; ok "a compile error fails and shows why" '[ $code = 1 ] && has "COMPILATION ERROR" && has "- image"'
  rm "$P/core/src/main/java/x/Broken.java"
  printf '[cache]\nfolder = "%s/shared"\n' "$T" > "$P/ciforge.toml"; run --no-cache
  "$bin" clean -C "$P" >/dev/null 2>&1; export CIFORGE_CACHE=$T/machine2
  printf '[maven]\ngoals = ["-o", "verify"]\n[cache]\nfolder = "%s/shared"\n' "$T" > "$P/ciforge.toml"
  run; ok "another machine gets Maven's downloads, and builds offline" '[ $code = 0 ] && has "2 ran"'
  rm "$P/ciforge.toml"
  if [ "$(uname)" = Linux ] && command -v mvn >/dev/null; then
    printf '[worker]\nimage = "host"\n' > "$P/ciforge.toml"
    run; out+=$(docker run --rm "$img" 2>&1); ok "builds with the machine's own Maven" '[ $code = 0 ] && has "hello from core"'
  fi
  echo '{}' > "$P/package.json"
  run plan; ok "a mixed folder asks which project to build" '[ $code = 2 ] && has "project] type"'
  ;;
*) echo "unknown group $g"; exit 2;;
esac
exit $fails
