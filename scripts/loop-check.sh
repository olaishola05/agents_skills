#!/bin/bash
# ============================================================
# loop-check.sh: the referee for /agent-loop
#
# Runs the full quality gate WITHOUT flooding the AI conversation:
# every log goes to a file, the terminal gets one line per step.
# It also owns the round limit and the finish line, so the agent
# cannot lose count or declare itself done.
#
# Usage (from inside any project):
#   loop-check.sh start [--max N]      begin a loop (default 5 rounds)
#   loop-check.sh check [--build]      run one round of checks
#   loop-check.sh review pass|fail "summary"   record the reviewer's verdict
#   loop-check.sh commit "message"     commit staged files, hooks included
#   loop-check.sh status               where the loop is, and any flags
#   loop-check.sh finish               only succeeds if the work is really done
#   loop-check.sh extend N             USER ONLY: allow N more rounds
#   loop-check.sh abandon              USER ONLY: drop the current loop
#
# Exit codes: 0 ok, 1 failed, 2 setup problem, 3 STOP and ask the user
#
# Custom steps: add .agent-loop.conf to a project, one "name: command"
# per line. It replaces stack detection for that project.
# Step time limit: LOOP_STEP_TIMEOUT in seconds (default 900).
#
# Written for bash 3.2 so it works on a stock Mac.
# ============================================================

set -u

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
STEP_TIMEOUT="${LOOP_STEP_TIMEOUT:-900}"
STUCK_AFTER=3
TEST_FILE_RE='(^|/)(__tests__|tests?|spec)/|[._-](test|spec)\.[A-Za-z]+$|(^|/)test_[^/]*\.py$'

die()  { echo "SETUP: $1"; exit 2; }
halt() { echo "STOP: $1"; exit 3; }

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
cd "$ROOT" || die "cannot open $ROOT"
STATE="$(git rev-parse --git-path agent-loop)"
case "$STATE" in /*) ;; *) STATE="$ROOT/$STATE" ;; esac

get() { cat "$STATE/$1" 2>/dev/null; }
put() { printf '%s\n' "$2" > "$STATE/$1"; }
need_loop() {
  [ -f "$STATE/base" ] || die "no loop running. Use: loop-check.sh start"
  [ "$(git branch --show-current)" = "$(get branch)" ] || die "this loop belongs to branch $(get branch)"
}
is_count() { case "$1" in ''|*[!0-9]*|0) return 1 ;; esac; }
hooks_sum() { cat "$SELF_DIR/loop-check.sh" "$SELF_DIR"/../hooks/* 2>/dev/null | cksum; }

# Fingerprint of the whole working copy, so a pass only counts for the exact
# code that was checked. task.md is left out: ticking a box is not a code change.
fingerprint() {
  local idx="$STATE/index.tmp"
  rm -f "$idx"
  GIT_INDEX_FILE="$idx" git read-tree HEAD &&
  GIT_INDEX_FILE="$idx" git add -A >/dev/null 2>&1 &&
  GIT_INDEX_FILE="$idx" git rm -q -f --cached --ignore-unmatch task.md .phase4-signoff >/dev/null 2>&1 &&
  GIT_INDEX_FILE="$idx" git write-tree
  rm -f "$idx"
}

dirty() { git status --porcelain --untracked-files=no | grep -v ' task\.md$'; }

plain() { sed $'s/\033\\[[0-9;]*[A-Za-z]//g' "$1" | tr -d '\r'; }

# The useful part of a failing log: error lines first, then the ending.
excerpt() {
  { plain "$1" | grep -E -i 'error|fail|✗|×|assert|expected|received|panic|exception|not found' | head -15
    echo "..."
    plain "$1" | grep -v '^[[:space:]]*$' | tail -8
  } | awk '!seen[$0]++' | cut -c1-200 | sed 's/^/     | /'
}

# Run one command with a time limit and nothing on stdin, so watch modes
# and prompts cannot hang the loop.
run_quiet() {
  local log="$1" pid waited=0 rc; shift
  set -m
  CI=1 bash -c "$1" < /dev/null > "$log" 2>&1 &
  pid=$!
  set +m
  trap 'kill -TERM -- "-$pid" 2>/dev/null; exit 130' INT TERM
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge "$STEP_TIMEOUT" ]; then
      kill -TERM -- "-$pid" 2>/dev/null; sleep 1; kill -KILL -- "-$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      echo "error: timed out after ${STEP_TIMEOUT}s (watch mode, or waiting for input?)" >> "$log"
      trap - INT TERM
      return 124
    fi
    sleep 1; waited=$((waited + 1))
  done
  wait "$pid" 2>/dev/null; rc=$?
  trap - INT TERM
  return $rc
}

has_script() {
  if command -v node >/dev/null 2>&1; then
    node -e 'const s=JSON.parse(require("fs").readFileSync("package.json","utf8")).scripts||{};process.exit(s[process.argv[1]]?0:1)' "$1" 2>/dev/null
  else
    grep -Eq "\"$1\"[[:space:]]*:" package.json
  fi
}

# Print one "name<TAB>command" per step. An empty command means the gate is missing.
list_steps() {
  local s pm pre
  tool() { if command -v "$2" >/dev/null 2>&1; then printf '%s\t%s\n' "$1" "$3"; else printf '%s\t\n' "$1"; fi; }

  if [ -f .agent-loop.conf ]; then
    sed -n 's/^[[:space:]]*\([A-Za-z0-9_-][A-Za-z0-9_-]*\)[[:space:]]*:[[:space:]]*\(.*\)$/\1	\2/p' .agent-loop.conf
  elif [ -f package.json ]; then
    pm=npm
    [ -f yarn.lock ] && pm=yarn
    { [ -f bun.lockb ] || [ -f bun.lock ]; } && pm=bun
    [ -f pnpm-lock.yaml ] && pm=pnpm
    for s in lint typecheck test $1; do
      if has_script "$s"; then printf '%s\t%s run %s\n' "$s" "$pm" "$s"; else printf '%s\t\n' "$s"; fi
    done
  elif [ -f pyproject.toml ] || [ -f requirements.txt ]; then
    pre=""
    if [ -f uv.lock ] && command -v uv >/dev/null 2>&1; then pre="uv run "
    elif [ -f poetry.lock ] && command -v poetry >/dev/null 2>&1; then pre="poetry run "; fi
    if [ -n "$pre" ]; then
      printf 'lint\t%sruff check .\ntypecheck\t%smypy .\ntest\t%spytest -q\n' "$pre" "$pre" "$pre"
    else
      tool lint ruff "ruff check ."; tool typecheck mypy "mypy ."; tool test pytest "pytest -q"
    fi
  elif [ -f Gemfile ]; then
    tool lint rubocop "rubocop"; tool test bundle "bundle exec rspec"
  elif [ -f go.mod ]; then
    tool lint golangci-lint "golangci-lint run"
    printf 'vet\tgo vet ./...\ntest\tgo test ./...\nbuild\tgo build ./...\n'
  elif [ -f Cargo.toml ]; then
    printf 'typecheck\tcargo check\ntest\tcargo test\n'
  fi
}

# Every line added since the loop began, as "file<TAB>text". Docs are skipped.
added_lines() {
  local f
  git -c core.quotePath=false diff --no-ext-diff --no-color -U0 "$1" -- . ':(exclude)*.md' |
    awk '/^\+\+\+ /{f=substr($0,7);sub(/\t$/,"",f);next} /^\+/{print f "\t" substr($0,2)}'
  git -c core.quotePath=false ls-files --others --exclude-standard | grep -v '\.md$' | while IFS= read -r f; do
    [ -f "$f" ] && [ ! -L "$f" ] && grep -Iq . "$f" && F="$f" awk '{print ENVIRON["F"] "\t" $0}' "$f"
  done
}

# Ways to make checks go green without fixing anything. Flags do not fail the
# round, since some are legitimate. They must reach the reviewer and the user.
find_flags() {
  local base="$1" lines="$STATE/added.tmp" gone new
  added_lines "$base" > "$lines"

  git -c core.quotePath=false diff --no-ext-diff -M --name-only --diff-filter=D "$base" |
    grep -E "$TEST_FILE_RE" | sed 's/^/test file deleted: /'

  # Test counts per loop, not per file, so moving a test is not flagged.
  local re='^[[:space:]]*((it|test)(\.each[^(]*)?[(]|def test_|async def test_|func Test|#\[test\])'
  gone=$(git diff --no-ext-diff --no-color -U0 "$base" | grep '^-' | grep -v '^---' | cut -c2- | grep -Ec "$re")
  new=$(cut -f2- "$lines" | grep -Ec "$re")
  [ "$gone" -gt "$new" ] && echo "tests removed: $gone removed, $new added"

  grep -E '(\b(it|test|describe)\.(skip|only|todo)\b|\b(xit|xtest|xdescribe|fit|fdescribe)[(]|pytest\.mark\.(skip|xfail)|pytest\.skip|unittest\.skip|\bt\.Skip(Now)?[(]|#\[ignore)' "$lines" |
    cut -c1-140 | sed 's/^/test skipped or isolated: /'
  grep -E '(eslint-disable|@ts-ignore|@ts-nocheck|@ts-expect-error|# type: ignore|# noqa|//nolint|rubocop:disable|--no-verify)' "$lines" |
    cut -c1-140 | sed 's/^/check silenced: /'

  { git -c core.quotePath=false diff --no-ext-diff --name-only "$base"; git ls-files --others --exclude-standard; } |
    grep -E '(^|/)(\.eslintrc[^/]*|eslint\.config\.[^/]+|biome\.json|tsconfig[^/]*\.json|(vitest|jest)\.config\.[^/]+|pyproject\.toml|ruff\.toml|mypy\.ini|pytest\.ini|\.golangci[^/]*|\.rubocop\.yml|\.securityignore|\.agent-loop\.conf)$|^hooks/' |
    sort -u | sed 's/^/check settings changed: /'
  git diff --no-ext-diff -U0 "$base" -- package.json |
    grep -Eq '^[-+][[:space:]]*"(lint|typecheck|test|build)"[[:space:]]*:' && echo "check settings changed: package.json scripts"
  [ "$(hooks_sum)" = "$(get hooks)" ] || echo "check settings changed: the shared agents_skills hooks or loop-check.sh"
  rm -f "$lines"
}

show_flags() {
  [ -s "$STATE/flags" ] || return 0
  echo "FLAGS (the reviewer and the user must see these):"
  head -20 "$STATE/flags" | sed 's/^/  ! /'
  [ "$(wc -l < "$STATE/flags")" -gt 20 ] && echo "  ! more in $STATE/flags"
  return 0
}

cmd_start() {
  local max=5 branch main
  if [ "${1:-}" = "--max" ]; then max="${2:-}"; is_count "$max" || die "--max needs a whole number above 0"
  elif [ -n "${1:-}" ]; then die "unknown option: $1"; fi
  [ -f "$STATE/base" ] && halt "a loop is already open on branch $(get branch), round $(get round) of $(get max). Resume it, or the user can run: loop-check.sh abandon"
  git rev-parse -q --verify HEAD >/dev/null || die "make a first commit before starting a loop"
  branch="$(git branch --show-current)"
  main="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's@^origin/@@')"
  case "$branch" in "") die "not on a branch" ;; main|master|"$main") die "on $branch. Create a branch first: git checkout -b loop/<phase>" ;; esac
  [ -z "$(dirty)" ] || die "uncommitted changes. Commit or stash them so the loop does not mix them in"
  [ -n "$(list_steps '')" ] || die "no known stack here. Add .agent-loop.conf with lines like  test: make test"
  mkdir -p "$STATE" && rm -f "${STATE:?}"/*
  put branch "$branch"; put max "$max"; put round 0; put hooks "$(hooks_sum)"
  put base "$(git rev-parse HEAD)"
  echo "STARTED: branch $branch, up to $max rounds, base $(git rev-parse --short HEAD)"
  list_steps '' | awk -F'\t' '{print "  " $1 ": " ($2==""?"MISSING, will not be checked":$2)}'
}

cmd_check() {
  need_loop
  local extra="" round max name cmd log failed="" ran=0 missing="" began sig same
  case "${1:-}" in "") ;; --build) extra=build ;; *) die "unknown option: $1" ;; esac
  round=$(get round); max=$(get max)
  [ -f "$STATE/stuck" ] && halt "stuck on the same failure for $STUCK_AFTER rounds. The user must decide what changes"
  [ "$round" -ge "$max" ] && halt "round limit reached ($max). Report what is still failing and ask the user"
  round=$((round + 1)); put round "$round"
  rm -f "$STATE/passed"
  echo "ROUND $round of $max"

  list_steps "$extra" > "$STATE/steps"
  : > "$STATE/sig.tmp"
  while IFS='	' read -r name cmd <&3; do
    if [ -z "$cmd" ]; then echo "  SKIP $name (not set up in this project)"; missing="$missing $name"; continue; fi
    ran=$((ran + 1)); log="$STATE/round-$round-$name.log"; began=$(date +%s)
    if run_quiet "$log" "$cmd"; then
      echo "  PASS $name ($(($(date +%s) - began))s)"
    else
      echo "  FAIL $name: $cmd"; excerpt "$log"; echo "     log: $log"
      failed="$failed $name"
      { echo "$name"; excerpt "$log" | tr -d '0-9'; } >> "$STATE/sig.tmp"
    fi
  done 3< "$STATE/steps"

  find_flags "$(get base)" > "$STATE/flags"
  show_flags
  put missing "$missing"
  [ "$ran" -gt 0 ] || die "every check is missing, so nothing was verified"

  if [ -z "$failed" ]; then
    put passed "$(fingerprint)"; rm -f "$STATE/sig" "$STATE/same"
    echo "round $round: passed" >> "$STATE/history"
    echo "RESULT: PASS${missing:+ (not checked:$missing)}. Next: independent review"
    return 0
  fi
  echo "round $round: failed$failed" >> "$STATE/history"
  sig="$(cksum < "$STATE/sig.tmp")"
  if [ "$sig" = "$(get sig)" ]; then same=$(( $(get same) + 1 )); else same=1; fi
  put sig "$sig"; put same "$same"
  if [ "$same" -ge "$STUCK_AFTER" ]; then
    touch "$STATE/stuck"; halt "same failure $same rounds in a row:$failed. Ask the user"
  fi
  [ "$round" -ge "$max" ] && halt "round limit reached ($max). Still failing:$failed. Ask the user"
  echo "RESULT: FAIL:$failed. $((max - round)) round(s) left"
  return 1
}

cmd_review() {
  need_loop
  local now; now="$(fingerprint)"
  case "${1:-}" in pass|fail) ;; *) die 'use: review pass|fail "summary"' ;; esac
  [ -n "${2:-}" ] || die "add a one-line summary of the review"
  [ -n "$now" ] && [ "$now" = "$(get passed)" ] || die "this code has not passed check yet, so there is nothing to review"
  echo "round $(get round): review $1: $2" >> "$STATE/history"
  if [ "$1" = pass ]; then put reviewed "$now"; echo "REVIEW: pass recorded for this exact code"
  else
    rm -f "$STATE/reviewed"
    [ "$(get round)" -ge "$(get max)" ] && halt "review failed and no rounds are left. Ask the user"
    echo "REVIEW: fail recorded. Fix, then run check again"
  fi
}

cmd_commit() {
  need_loop
  local log="$STATE/commit.log" envs
  [ -n "${1:-}" ] || die 'use: commit "message"'
  git diff --cached --quiet && die "nothing staged. Stage files by name, not with git add ."
  envs="$(git diff --cached --name-only --diff-filter=d | grep -E '(^|/)\.env' | grep -Ev '\.(example|sample|template)$')"
  [ -z "$envs" ] || halt "refusing to commit env file: $envs"
  if git commit -m "$1" < /dev/null > "$log" 2>&1; then echo "COMMITTED $(git rev-parse --short HEAD) $1"; return 0; fi
  echo "COMMIT BLOCKED by git or the pre-commit hook:"; excerpt "$log"; echo "     log: $log"
  return 1
}

cmd_status() {
  need_loop
  echo "Loop on $(get branch): round $(get round) of $(get max)"
  [ -f "$STATE/history" ] && sed 's/^/  /' "$STATE/history"
  echo "Commits:"; git log --oneline "$(get base)..HEAD" | sed 's/^/  /'
  [ -n "$(get missing)" ] && echo "Not checked:$(get missing)"
  show_flags
}

cmd_finish() {
  need_loop
  local now; now="$(fingerprint)"
  [ -n "$now" ] || die "could not fingerprint the code"
  [ -z "$(dirty)" ] || { echo "NOT DONE: uncommitted changes"; return 1; }
  [ "$now" = "$(get passed)" ] || { echo "NOT DONE: the current code has not passed check"; return 1; }
  [ "$now" = "$(get reviewed)" ] || { echo "NOT DONE: the current code has not passed review"; return 1; }
  cmd_status
  local extra; extra="$(git ls-files --others --exclude-standard | grep -v '^task\.md$')"
  [ -n "$extra" ] && { echo "Files never committed:"; echo "$extra" | head -10 | sed 's/^/  /'; }
  rm -f "$STATE/base"
  echo "DONE: checks and review both passed on this exact code. Nothing was pushed"
}

cmd_extend() {
  need_loop; is_count "${1:-}" || die "use: extend N"
  put max $(( $(get max) + $1 )); rm -f "$STATE/stuck" "$STATE/sig" "$STATE/same"
  echo "EXTENDED: up to $(get max) rounds"
}

CMD="${1:-}"; [ $# -gt 0 ] && shift
case "$CMD" in
  start|check|review|commit|status|finish|extend) "cmd_$CMD" "$@" ;;
  abandon) [ -f "$STATE/base" ] || die "no loop running"; rm -f "$STATE/base"; echo "ABANDONED. Your commits and files are untouched" ;;
  *) sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
