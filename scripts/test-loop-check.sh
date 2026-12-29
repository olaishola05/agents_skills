#!/bin/bash
# Self-test for loop-check.sh. Uses throwaway repos and its own git config,
# so your real projects and global git settings are never touched.
# Usage: scripts/test-loop-check.sh

LC="$(cd "$(dirname "$0")" && pwd)/loop-check.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/loop-check-test.XXXXXX")" || exit 1
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name Test; git config --global user.email test@example.com
git config --global init.defaultBranch main; git config --global commit.gpgsign false
PASS=0; FAIL=0

# t "name" expected_exit "text expected in output" command...
t() {
  local name="$1" want="$2" text="$3" out rc; shift 3
  out="$("$@" 2>&1)"; rc=$?
  if [ "$rc" = "$want" ] && { [ -z "$text" ] || printf '%s' "$out" | grep -qF -- "$text"; }; then PASS=$((PASS + 1)); echo "ok    $name"
  else FAIL=$((FAIL + 1)); echo "FAIL  $name (exit $rc, wanted $want and \"$text\")"; printf '%s\n' "$out" | sed 's/^/        /'; fi
}

# A tiny project whose test passes only when value.txt says good
project() {
  mkdir "$WORK/$1" && cd "$WORK/$1" && git init -q || exit 1
  printf 'test: grep -q good value.txt || { echo "error: value is bad"; exit 1; }\n' > .agent-loop.conf
  echo bad > value.txt; mkdir tests; printf "it('a', x)\nit('b', y)\n" > tests/a.test.js
  git add -A; git commit -qm first; git checkout -q -b loop/x
}
save() { git add -A; git commit -qm "$1"; }

project happy
git checkout -q main;    t "refuses main branch" 2 "Create a branch" "$LC" start
git checkout -q loop/x;  echo x >> value.txt
t "refuses uncommitted work" 2 "uncommitted" "$LC" start; git checkout -q value.txt
t "check needs a loop" 2 "no loop running" "$LC" check
t "starts" 0 "up to 5 rounds" "$LC" start
t "cannot restart to reset the count" 3 "already open" "$LC" start
t "failing round" 1 "value is bad" "$LC" check
t "cannot review failing code" 2 "has not passed check" "$LC" review pass "fine"
echo good > value.txt
t "passing round" 0 "RESULT: PASS" "$LC" check
t "cannot finish with uncommitted work" 1 "uncommitted" "$LC" finish
git add value.txt; t "commits" 0 "COMMITTED" "$LC" commit "fix: value"
t "cannot finish before review" 1 "has not passed review" "$LC" finish
t "review fail recorded" 0 "fail recorded" "$LC" review fail "missing case"
t "failed review blocks finish" 1 "has not passed review" "$LC" finish
t "review pass recorded" 0 "pass recorded" "$LC" review pass "criteria met"
echo "new code" > extra.js; save sneaky
t "code added after review blocks finish" 1 "has not passed check" "$LC" finish
t "recheck" 0 "ROUND 3" "$LC" check
t "old review does not carry over" 1 "has not passed review" "$LC" finish
"$LC" review pass "criteria met" >/dev/null; echo "- [x] done" > task.md
t "task.md ticks do not undo the pass" 0 "DONE" "$LC" finish
t "new loop allowed after finish" 0 "STARTED" "$LC" start

project stuck; "$LC" start >/dev/null
"$LC" check >/dev/null; "$LC" check >/dev/null
t "stops after 3 identical failures" 3 "same failure 3 rounds" "$LC" check
t "stays stopped" 3 "stuck" "$LC" check
t "user can extend" 0 "up to 7" "$LC" extend 2
t "runs again after extend" 1 "ROUND 4 of 7" "$LC" check

project cap; "$LC" start --max 2 >/dev/null; "$LC" check >/dev/null
t "stops at the round limit" 3 "round limit reached (2)" "$LC" check
t "no extra round" 3 "round limit reached" "$LC" check

project flags; "$LC" start >/dev/null; echo good > value.txt
t "clean change has no flags" 0 "RESULT: PASS" "$LC" check
printf "it.skip('a', x)\n" > tests/a.test.js
echo "// eslint-disable-next-line" > "new file.js"
echo "test: true" > .agent-loop.conf
t "flags removed tests" 0 "tests removed: 2 removed, 0 added" "$LC" check
t "flags skipped test" 0 "test skipped or isolated: tests/a.test.js" "$LC" status
t "flags silenced lint in untracked file" 0 "check silenced: new file.js" "$LC" status
t "flags changed gate settings" 0 "check settings changed: .agent-loop.conf" "$LC" status
git rm -qf tests/a.test.js; t "flags deleted test file" 0 "test file deleted: tests/a.test.js" "$LC" check

project moved; "$LC" start >/dev/null; echo good > value.txt; git mv tests/a.test.js tests/b.test.js
out="$("$LC" check)"; t "moved test is not flagged" 1 "" grep -q FLAGS <<< "$out"

project env; "$LC" start >/dev/null; echo K=1 > .env; git add .env
t "refuses .env" 3 "refusing to commit env file" "$LC" commit "add env"
git rm -qf --cached .env; t "nothing staged" 2 "nothing staged" "$LC" commit "x"
mkdir "$WORK/hooks"; printf '#!/bin/bash\nfor i in $(seq 500); do echo line $i; done; echo "error: lint broke"; exit 1\n' > "$WORK/hooks/pre-commit"
chmod +x "$WORK/hooks/pre-commit"; git config core.hooksPath "$WORK/hooks"; echo y > y.txt; git add y.txt
t "hook still blocks commits" 1 "error: lint broke" "$LC" commit "y"
lines=$("$LC" commit "y" | wc -l); t "hook output stays short" 0 "" test "$lines" -lt 20

project hang; echo "test: sleep 60 & sleep 60" > .agent-loop.conf; save conf; "$LC" start >/dev/null
t "hung step is killed" 1 "timed out after 2s" env LOOP_STEP_TIMEOUT=2 "$LC" check

mkdir "$WORK/none"; cd "$WORK/none" || exit 1; git init -q; echo a > a; git add a; git commit -qm a; git checkout -q -b loop/x
t "unknown stack is not a pass" 2 "no known stack" "$LC" start

cd / || exit 1
case "$WORK" in */loop-check-test.??????) rm -rf "$WORK" ;; esac
echo; echo "$PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]
