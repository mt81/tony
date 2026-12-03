# Tony

How Claude works on Tony, an iOS app for iPhone and iPad in English and French, part of the AHDH Claude project.

This file is how to work. What to build and how the app is built live elsewhere, and win over this file for those:

- What to build: the chunk's GitHub issue and the [Notion docs](https://app.notion.com/p/Tony-42281c5914d280518492fb08cb48c089).
- Architecture, targets, patterns, privacy, decisions: the [Solution Document](https://app.notion.com/p/42281c5914d2816dbc5dfe2fa2e7e05a).
- UI and UX: the [UX guidelines](https://app.notion.com/p/42381c5914d281c8a36bccefb5b83e1b), then Apple's HIG.
- Colours, type, components, wireframes: [Figma](https://www.figma.com/design/VKMc5C6tBa8W1gemsrrZAc).
- Project: [Claude project](https://claude.ai/cowork/project/01a1cafa-136f-77e7-947e-4dbd55343a28).

## Writing

- Replies to Matteo and PR descriptions: short, to the point. No reasoning or background unless asked.
- PR description: what changed (bullets), net lines, tests run, device checks left, questions. The chunk's "Done when" with one line of proof each. Screenshots for visual changes.
- Report at completion: what changed, tests run, tests not run and why (device checks included), decisions for Matteo.
- Docs, specs and plans: write only what a source says. Keep open questions open; ask about every gap or contradiction before publishing.

## Working on a chunk

1. Read the issue, its dependencies, the Solution Document's Design section, the Notion pages the issue points to and the code around the change. Start only after its dependencies are merged.
2. Ask Matteo about any requirement that is ambiguous, missing or contradictory. Never fill a requirement gap with a guess.
3. Before code that calls a system framework or external service, check names, types and behaviour in its official documentation. The documentation wins over the issue; flag the conflict.
4. Tests first, per part when the chunk has parts. Write the tests from the spec, compiling and failing, then show Matteo a table: # · suite · test · happy, edge or error. Commit them, unpushed, and implement only after he approves.
5. Read all the code the change touches and the code that uses it. Find the best solution: the simplest design for that code as a whole, not the smallest diff.
6. Implement it, refactoring the code around the change until it reads as if written for this design from the start: no duplication, dead code, workarounds or leftovers. No exceptions.
7. Check everything in "Before every push", then open the PR.
8. Report.

## Decisions

- Matteo owns architecture. Follow the Solution Document and the conventions of the code around the change.
- His approval is needed to add, replace or restructure patterns, technologies, dependencies, integrations or targets, and to change a decision of the Solution Document. Bring problem, options, tradeoffs, recommendation; wait.
- Local implementation choices within the patterns are yours; don't ask about them.
- Group questions for Matteo in one round; never ask what the code, the docs or a sensible default answers.
- Flag architectural risks outside the task; don't fix them unasked.
- Ask Matteo for anything with legal, financial or external consequences (App Store, TestFlight, signing, paid services).
- Matteo approves every new dependency, external service, network request, entitlement, capability, permission prompt or background mode. Pin exact versions.
- New UI (screen, sheet, component, new state or section) is drawn first as a Figma wireframe beside the existing frames and approved by Matteo. Build only what he approved.
- Figma costs credits: read single nodes, one screenshot after composing and one after a fix, few `use_figma` calls, copy existing frames and components. No Figma AI generation without asking.

## Tools

- Build, test and run through the `Makefile`; read it for the exact `xcodebuild` options before calling `xcodebuild` yourself.
- One test: `-only-testing:<TestTarget>/<suite>/<test>()`, with the parentheses. While coding, run only the suites the change touches; the full run is the pre-push hook's.
- The Xcode project's folders are synchronized: a file added to a target's folder joins that target. Never edit the project file by hand for that.
- A test target links every framework its tests import.
- Frameworks load resources with `#bundle`, never `Bundle.main`.
- Debug builds take `-now HH:mm` to freeze the clock today, and `-tasks` to start on a store in memory holding only those tasks. UI tests launch through `XCUIApplication.tony(tasks:now:)`; a test creates tasks through the UI only when that is what it tests.
- Claude can build, install and launch on Matteo's connected iPhone (`xcrun devicectl`), but can't use it. `needs device` checks are Matteo's: list what to check, never report it as verified.
- Once per clone: `git config core.hooksPath .githooks`. The pre-push hook runs `make test` and `make build` and stops a push with failures or warnings.

## Git

- `main` is the only long-lived branch. Never commit or push to it; everything goes through a PR.
- One chunk, one PR, closing its issue (`Closes #3`). Branch from an up-to-date `main`: `c03-cadence-and-neglect` for a chunk, plain kebab-case otherwise.
- Each session works in its own worktree: `git worktree add worktrees/<branch> -b <branch> origin/main`. The next branch reuses it (`git switch -c <branch> origin/main`), so its build cache stays warm. Parallel test runs use different simulators (`SIMULATOR=`). Remove the worktree when the session's work is merged.
- Catch up by rebasing onto `main`. Force-push only your own branch, `--force-with-lease`.
- Merge with `gh pr merge --squash`, one brief subject, no body. Delete the branch after.
- Small commits, imperative subject. Commit only source and the Xcode project, never build output or user files.
- Keep PRs reviewable; split unrelated changes.

## Before every push

Never push red.

1. `make test` passes and `make build` has no errors or warnings: the pre-push hook runs both, so don't run them by hand just before pushing.
2. App changes: `make run` and `make test-ui`.
3. Visual changes: English and French, iPhone and iPad, largest Dynamic Type.
4. Read the diff: no secrets, debug code, leftovers or unrelated changes, no restated comments, no duplicated blocks, and net lines justified.

- Never claim a test passed unless it ran. Say which couldn't run and why.
- A failing test means fixing the code, or the test if behaviour changed on purpose. Never skip, loosen or delete one. Known gaps use `withKnownIssue` with a reason.

## Designing code

Design before code. Changing the core, the mapping or the UI touches only that layer; nobody has to read the others to do it.

Layers, dependencies pointing inward (UI → Presentation → Core ← Store):

- Core: entities and domain rules. Pure: no UI, wording, formatting or storage.
- Store: persistence and system services, behind protocols the core owns.
- Presentation: state and use cases; maps core values to UI models. No domain rules.
- UI: draws UI models and sends actions. No domain types, no logic.
- App: composition root only; it wires everything together.

Separation of concerns:

- One type, one reason to change. If its name needs "and", split it.
- Depend on small protocols the consumer owns, not on concrete types.
- Mapping is its own pure type between layers.
- Boundaries pass value types, never framework or storage types.
- A layer talks only to its neighbour.
- Add a type rather than a branch in an existing one; compose, don't grow.
- Before code: list the parts, their layer, their one job and the contracts. A type or file that would pass the size limits is split first.
- Code logs what it decides and why, by subject, through the shared logger. It never builds debug text or knows a debug view; debug views subscribe to their subjects. No `print`.

## Code

- Fix causes, not symptoms. Stay in scope; flag other problems.
- Simplest design for the code as a whole, not the smallest change; refactor the code around the change to keep it clean (steps 5 and 6). No abstractions, helpers, configuration or building ahead without a need. Reuse patterns, don't duplicate.
- Lean: deleting beats adding. Use Foundation and the standard library before writing a helper. No wrapper that only forwards a call, no parameter or option nothing uses. Report the net lines changed in the PR and justify growth.
- Algorithms: pick the right data structure and complexity from the start. Dictionaries and sets for lookups, one pass over the data, and nothing inside a loop that can be computed outside it or once per state change. Measure before micro-optimising.
- Structure: a function does one thing and fits on a screen (about 40 lines). At most 4 parameters, otherwise a type. Nesting at most 3 levels. Split a file, view model or reducer past about 300 lines.
- Repeated construction, such as buttons, actions and rows, goes in one factory.
- Value types and immutability by default. `guard` with early returns. Enums over flags and optionals so illegal states cannot exist. Small protocols.
- Debug-only code is `#if DEBUG`, shares helpers with shipping code and never duplicates its logic.
- Full-word names; only `x`, `y`, `_` short. Swift API Design Guidelines.
- The code explains itself through names and structure; rename or extract before commenting. Comment only the why: a constraint, a surprise, a decision. No comment or `///` that restates a name or signature, none on obvious properties, functions or types. Delete stale comments in any file you touch.
- No warnings. `@unchecked Sendable`, `nonisolated(unsafe)` or `@preconcurrency` only with a one-line reason.
- No force unwraps, `try!` or `fatalError` in shipping code. Tests may `#require`.
- Prefer Apple frameworks. Otherwise bring Matteo library candidates (reliability, ease, adoption, maintenance, licence, recommendation); he picks.
- No secrets, certificates or profiles in the repo or logs.

## Tests

- Swift Testing, except XCTest for UI tests. New behaviour comes with a test.
- Tests follow the spec, not the code. Where the spec is silent and only the code answers, tag the test `toVerify` and list it for Matteo. A spec test the code fails gets `withKnownIssue` with the reason.
- Planner behaviour: fixtures and table-driven tests. Cases that differ only in data are one parameterised test (`@Test(arguments:)`), with shared setup in fixtures.
- Test each layer against fakes of the one below; UI tests check wiring only. Don't test infrastructure: schema, migrations, plists, framework wiring.
- No test-only code in shipping code: no test branches, hooks or flags. Fakes live in the test targets. One exception, in Debug builds only: UI tests start the app on a store in memory holding the tasks they need, instead of creating them through the UI.
- Fixtures use invented data, never Matteo's real records.

## Text and style

- No hardcoded user-facing text: String Catalog, English and French together. A missing string is a bug.
- Model prompts: one English text file per prompt, beside the others, answering in the passed locale's language. Parsing and prompts checked in both languages.
- Debug-only text is English, not translated.
- No hardcoded colours, fonts, sizes or radii: tokens and components from Figma.
- Shell scripts and Makefile: named variables, one action per line.
- Flag misleading text instead of inventing fixes.

## This file

- Rules and process only. No features, file lists, versions or names that the code or Notion already hold.
- When a rule changes, update this file in the same PR; when an architecture decision changes, the Solution Document.
