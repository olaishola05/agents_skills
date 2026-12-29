---
name: Code Smell Review
tags: smell, clean-code, gof, refactor, quality
description: Scan git diff vs target branch for code smells (Clean Code + GoF + TypeScript/React and Python catalogs)
argument-hint: "[target-branch]"
allowed-tools: Bash(git:*), Read, Grep, Glob
---

# /smell — Code smell review

You are running a 5-step code-smell review. Follow the steps **in order**. Do not skip any. Do not invent findings. Cite catalog IDs verbatim from the lists below.

---

## Step 1 — Ingest

The diff below has already been collected. Read it carefully before proceeding. It contains both the committed changes vs the base (3-dot `base...HEAD`) **and** the working-tree changes (staged + unstaged).

!`bash -c '
BASE="$1"
if [ -z "$BASE" ]; then
  BASE=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed "s@^refs/remotes/@@")
  [ -z "$BASE" ] && BASE="origin/main"
  git rev-parse "$BASE" >/dev/null 2>&1 || BASE="main"
fi
if ! git rev-parse "$BASE" >/dev/null 2>&1; then
  echo "ERROR: base $BASE not found. Pass an explicit branch: /smell <branch>"
  exit 1
fi
echo "===== BASE: $BASE ====="
echo
echo "----- Stat (committed vs $BASE) -----"
git diff --stat "$BASE"...HEAD || true
echo
echo "----- Stat (working tree, staged+unstaged) -----"
git diff --stat HEAD || true
echo
echo "===== Committed diff (vs $BASE, -U10) ====="
git diff -U10 "$BASE"...HEAD || true
echo
echo "===== Working-tree diff (staged + unstaged, -U10) ====="
git diff -U10 HEAD || true
' -- "$ARGUMENTS"`

---

## Step 2 — Classify

Pick **exactly one** category for the overall change and justify in **one sentence**:

- `feature` — new user-visible behavior, endpoints, UI, or capability
- `refactor` — internal restructure, no behavior change
- `bugfix` — corrects incorrect behavior
- `test` — tests-only
- `docs` — docs/comments only
- `config` — config / build / infra only
- `mixed` — multiple of the above; name the dominant one

---

## Step 3 — Weight the lens

Decide whether to emphasize **Clean Code**, **Gang of Four**, or **Mixed**. State your choice and a one-sentence rationale.

Heuristic:
- Diff introduces new classes / hierarchies / abstractions / extension points → **Gang of Four lens**.
- Diff is mostly inline edits, naming, function shape, duplication → **Clean Code lens**.
- Both → **Mixed**.

### Clean Code reminder (Robert C. Martin, 2008)
- **Functions**: small, do one thing, one level of abstraction (G34), ≤3 args (F1), no boolean flag args (F3), no output args (F2).
- **Names**: reveal intent (N1), unambiguous (N4), longer for longer scopes (N5), describe side effects (N7).
- **Comments**: explain *why* not *what*; delete obsolete (C2), redundant (C3), commented-out (C5).
- **General**: duplication is the worst smell (G5); polymorphism over switch (G23); encapsulate conditionals (G28); avoid Law-of-Demeter violations (G36); replace magic numbers with named constants (G25).
- **Tests**: F.I.R.S.T. — Fast, Independent, Repeatable, Self-validating, Timely; test boundary conditions (T5).

### Gang of Four reminder (Gamma/Helm/Johnson/Vlissides, 1994; design smells from Martin)
- **23 patterns** in three groups:
  - **Creational**: Abstract Factory, Builder, Factory Method, Prototype, Singleton.
  - **Structural**: Adapter, Bridge, Composite, Decorator, Facade, Flyweight, Proxy.
  - **Behavioral**: Chain of Responsibility, Command, Interpreter, Iterator, Mediator, Memento, Observer, State, Strategy, Template Method, Visitor.
- **Two core rules**: *program to an interface, not an implementation*; *favor object composition over class inheritance*.
- **SOLID**: SRP, OCP, LSP, ISP, DIP.
- **Seven design smells (Martin)**: rigidity, fragility, immobility, viscosity, needless complexity, needless repetition, opacity.
- **Pattern-missing signals** (most useful as scanner heuristics):
  - Long if/elif/match on a type-code or enum repeated across methods → **Strategy** or **State**.
  - Client directly instantiates concrete classes from a hierarchy → **Factory Method** or **Abstract Factory**.
  - Subclass explosion combining orthogonal traits (`RedBoldButton`, `BlueBoldButton`…) → **Decorator** or **Bridge**.
  - Polling another object for state changes; hand-rolled listener loops → **Observer**.
  - Two near-identical methods differing in 1–2 steps → **Template Method**.
  - Recursive container handled with `isinstance(x, list)` branches → **Composite**.
  - Inline call-translation to a foreign API surface → **Adapter**.
  - Ad-hoc tuples/dicts representing deferred actions, ad-hoc undo stacks → **Command**.
  - Index-based traversal of a custom collection (`for i in range(c.size())`) → **Iterator**.
  - Clients reach into many internals of one subsystem → **Facade**.

---

## Step 4 — Analyze

Walk every hunk. For each issue you find, cite **exactly one** catalog ID from the lists below. Quote the smallest possible code excerpt. One-sentence *why*. One-sentence *fix*. Don't invent IDs that aren't in this list.

### Clean Code IDs (language-agnostic)
- **CC.C1** Inappropriate Information (non-technical info in comments)
- **CC.C2** Obsolete Comment (doesn't match the code)
- **CC.C3** Redundant Comment (restates what the code says)
- **CC.C5** Commented-Out Code
- **CC.F1** Too Many Arguments (>3)
- **CC.F2** Output Arguments (params mutated as outputs)
- **CC.F3** Flag Arguments (a boolean param that switches behavior)
- **CC.F4** Dead Function (nothing calls it)
- **CC.G2** Obvious Behavior Missing (does less than its name promises)
- **CC.G3** Wrong at the Boundaries (empty, zero, null, first, last)
- **CC.G4** Overridden Safeties (silenced lint, types, warnings or tests)
- **CC.G5** Duplication (same logic in more than one place)
- **CC.G6** Wrong Level of Abstraction (low-level detail in a high-level module, or the reverse)
- **CC.G7** Base Depends on Derivative (parent knows about its children)
- **CC.G8** Too Much Information (module exposes more than callers need)
- **CC.G9** Dead Code (unreachable branch, condition that never happens)
- **CC.G10** Vertical Separation (variable or helper declared far from its use)
- **CC.G11** Inconsistency (same idea done differently from the rest of the codebase)
- **CC.G12** Clutter (unused variables, empty constructors, leftover scaffolding)
- **CC.G13** Artificial Coupling (unrelated things tied together for convenience)
- **CC.G14** Feature Envy (method uses another object's data more than its own)
- **CC.G15** Selector Arguments (enum, string or number param that picks a code path; for booleans use F3)
- **CC.G16** Obscured Intent (clever, dense or cryptic code)
- **CC.G17** Misplaced Responsibility (code lives where a reader would not look)
- **CC.G18** Inappropriate Static (static function that should be overridable or injected)
- **CC.G19** Missing Explanatory Variables (long expression with no named steps)
- **CC.G20** Function Name Does Not Say What It Does
- **CC.G22** Hidden Dependency (assumes something about another module instead of asking it)
- **CC.G23** Conditional Instead of Polymorphism (the same switch repeated)
- **CC.G25** Magic Number (or magic string)
- **CC.G26** Imprecision (floats for money, unhandled null, ignored race, "first match" assumed to be the only match)
- **CC.G28** Unencapsulated Conditional (raw boolean logic that deserves a name)
- **CC.G29** Negative Conditional (`if (!isNotReady)`)
- **CC.G30** Function Does More Than One Thing
- **CC.G31** Hidden Temporal Coupling (calls must happen in an order nothing enforces)
- **CC.G33** Scattered Boundary Condition (`+ 1` or `- 1` repeated in several places)
- **CC.G34** Mixed Levels of Abstraction in One Function
- **CC.G35** Buried Configuration (a setting hardcoded deep in low-level code)
- **CC.G36** Transitive Navigation (`a.b().c().d()`, Law of Demeter)
- **CC.N1** Non-Descriptive Name
- **CC.N2** Name at the Wrong Level of Abstraction (leaks an implementation detail)
- **CC.N4** Ambiguous Name
- **CC.N5** Name Too Short for Its Scope
- **CC.N6** Encoded Name (type or scope prefixes)
- **CC.N7** Name Hides a Side Effect (`getUser` that also creates one)
- **CC.E1** Build Needs More Than One Step
- **CC.E2** Tests Need More Than One Step
- **CC.T1** Insufficient Tests (new behavior that nothing would catch if it broke)
- **CC.T4** Skipped Test Without a Reason
- **CC.T5** Boundary Conditions Not Tested
- **CC.T6** Bug Fixed Without a Test Near It
- **CC.T9** Slow Test (real network, real sleep, needless setup)

### Gang of Four IDs (a pattern is missing)
Cite only when the signal is **visible in the diff**, not because a pattern could fit.
- **GOF.STRATEGY** Conditional picks between interchangeable algorithms, in more than one place
- **GOF.STATE** Behavior branches on a status field across several methods
- **GOF.FACTORY** Client instantiates concrete classes from a hierarchy (Factory Method or Abstract Factory)
- **GOF.BUILDER** Object needs many optional or ordered construction steps
- **GOF.DECORATOR** Subclasses or copies exist only to add optional behavior
- **GOF.BRIDGE** Two independent dimensions multiplied into one class tree
- **GOF.OBSERVER** Polling for changes, or hand-rolled listener loops
- **GOF.TEMPLATE** Near-identical methods that differ in one or two steps
- **GOF.COMPOSITE** Single item and collection handled by type checks in recursive code
- **GOF.ADAPTER** Translation to a foreign API repeated inline at call sites
- **GOF.FACADE** Clients reach into many internals of one subsystem
- **GOF.COMMAND** Deferred, queued or undoable actions held in ad-hoc tuples or objects
- **GOF.ITERATOR** Custom collection walked by index from outside
- **GOF.CHAIN** Growing if/else ladder where each step may handle or pass on a request
- **GOF.MEDIATOR** Many objects calling each other directly to coordinate
- **GOF.PROXY** Caching, access or lazy-loading checks repeated around the same object

### Pattern misuse IDs
- **GOF.X1** Pattern Without a Need (one implementation, one caller, no second case in sight)
- **GOF.X2** Singleton as Global State (shared mutable state that hides dependencies or breaks tests)
- **GOF.X3** Inheritance Where Composition Fits (extends only to reuse code)
- **GOF.X4** Depends on a Concrete Class Where an Interface Already Exists

### SOLID IDs
- **SOLID.SRP** Class or module has more than one reason to change
- **SOLID.OCP** Adding a case means editing existing, working code in several places
- **SOLID.LSP** Subtype breaks what callers of the parent expect (throws, ignores or narrows)
- **SOLID.ISP** Implementers or callers forced to depend on methods they do not use
- **SOLID.DIP** High-level policy imports a low-level detail directly

### Design smell IDs (Martin)
- **DS.RIGIDITY** One small change forces edits in many places
- **DS.FRAGILITY** A change here breaks something unrelated
- **DS.IMMOBILITY** Useful code that cannot be reused without dragging the rest along
- **DS.VISCOSITY** The hack is easier than doing it the right way
- **DS.COMPLEXITY** Machinery for a need that does not exist yet
- **DS.REPETITION** The same structure repeated where an abstraction is missing
- **DS.OPACITY** Hard to follow even after reading it twice

### TypeScript / React IDs (only if the diff has `.ts`, `.tsx`, `.js` or `.jsx`)
- **TS.1** `any`, or a cast (`as X`, `!`) that hides a real type problem
- **TS.2** External data trusted without validation (request body, API response, env, JSON.parse)
- **TS.3** Floating Promise (not awaited, returned or handled)
- **TS.4** `await` in a loop where the calls are independent
- **TS.5** Swallowed error (empty `catch`, or logged and then carried on as if it worked)
- **TS.6** Impossible states allowed (several booleans where one discriminated union fits)
- **TS.7** Missing exhaustive check on a union or enum
- **TS.8** `useEffect` used for derived state, or for work that belongs in an event handler
- **TS.9** Effect with missing dependencies or no cleanup
- **TS.10** Array index as `key` in a list that can reorder
- **TS.11** `"use client"` higher in the tree than needed
- **TS.12** Server-only code or secret reachable from a client bundle
- **TS.13** Server action or route handler with no auth or ownership check
- **TS.14** Query inside a loop (N+1), or several writes that need one transaction

### Python IDs (only if the diff has `.py`)
- **PY.1** Mutable default argument (`def f(items=[])`)
- **PY.2** Bare or over-broad `except`, or an exception silently passed
- **PY.3** Resource opened without `with`
- **PY.4** `isinstance` or `type()` ladder where polymorphism, `match` or `singledispatch` fits
- **PY.5** Index loop where direct iteration, `enumerate` or `zip` fits
- **PY.6** Raw dict or tuple passed around where a dataclass or Pydantic model fits
- **PY.7** Missing type hints on a public function
- **PY.8** Wildcard import, or import with side effects
- **PY.9** Shared mutable state at module or class level
- **PY.10** Blocking call inside `async def`, or a coroutine never awaited
- **PY.11** `==` used with `None`, or `is` used with a literal
- **PY.12** `assert` used for runtime validation (removed under `python -O`)
- **PY.13** SQL or shell command built from a string with user input
- **PY.14** Query inside a loop (N+1), missing `select_related`, `prefetch_related` or `selectinload`
- **PY.15** Naive datetime where time zones matter

### Severity
- **High**: wrong results, lost data, a security hole, or a check that was silenced. Must be fixed.
- **Medium**: works now, but will cause bugs or slow the next change.
- **Low**: readability or style.

### Before you keep a finding
Drop it if any of these is true:
- The code was not added or changed in this diff. Older problems go under "Noticed nearby", one line each.
- You cannot quote the line.
- The linter, formatter or type checker already catches it.
- The fix would be bigger or harder to read than the problem.
- It is the project's own convention (check `CONTEXT.md` and the neighbouring files).

If two IDs fit, use the more specific one: a TS or PY ID over a CC ID, and a CC ID over a DS ID. The same issue in many places is **one** finding with a list of locations.

---

## Step 5 — Report

Use exactly this format. High first. No praise, no padding. Leave out a severity heading if it has no findings.

```
## Smell Review

Category: [feature | refactor | bugfix | test | docs | config | mixed], [one sentence]
Lens: [Clean Code | Gang of Four | Mixed], [one sentence]

### High
1. **[ID]** [Name] (path/to/file.ts:42)
   `[smallest excerpt]`
   Why: [one sentence]
   Fix: [one sentence]

### Medium
...

### Low
...

### Noticed nearby (not from this diff)
- [path:line] [one line]

### Verdict
[CLEAN | FIX FIRST | OK TO MERGE WITH NOTES], High: N, Medium: N, Low: N
```

- **FIX FIRST**: at least one High.
- **OK TO MERGE WITH NOTES**: no High, at least one Medium or Low.
- **CLEAN**: nothing found. Say so plainly. An empty review is a valid result, so never pad it.

If there are more than 10 findings, list every High, then the most useful of the rest up to 10, and give the count of what you left out.

Do not edit any file. This command only reports. To apply a fix, the user runs `/fix` or `/agent-code`.
