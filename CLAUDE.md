# Tony

How Claude works on Tony, an iOS app for iPhone and iPad in English and French, part of the ADHD Claude project.

This file is how to work on Tony. General rules for design, code, tests, agents and credits are in `~/.claude/CLAUDE.md`. What to build and how the app is built live elsewhere, and win over this file for those:

- What to build: the chunk's GitHub issue and the [Notion docs](https://app.notion.com/p/Tony-42281c5914d280518492fb08cb48c089).
- Architecture, targets, patterns, privacy, decisions: the [Solution Document](https://app.notion.com/p/42281c5914d2816dbc5dfe2fa2e7e05a).
- Any SwiftUI view, view model or data model: read [docs/view-models.md](docs/view-models.md) first.
- UI and UX: the [UX guidelines](https://app.notion.com/p/42381c5914d281c8a36bccefb5b83e1b), then Apple's HIG.
- Colours, type, components, wireframes: [Figma](https://www.figma.com/design/VKMc5C6tBa8W1gemsrrZAc).

## Writing

- PR description: what changed (bullets), net lines, tests run, device checks left, questions. The chunk's "Done when" with one line of proof each. Screenshots for visual changes.
- Report at completion: device checks left are listed with the tests not run.

## Working on a chunk

1. Read the issue, its dependencies, the Solution Document's Design section, the Notion pages the issue points to and the code around the change. Start only after its dependencies are merged.
2. Ask Matteo about any requirement that is ambiguous, missing or contradictory. Never fill a requirement gap with a guess.
3. Before code that calls a system framework or external service, check names, types and behaviour in its official documentation. The documentation wins over the issue; flag the conflict.
4. Tests first, per part when the chunk has parts:
   - List every test in a Claude Sheet: one row per test with the conditions and the expected result in plain words, its status (new, kept, changed, removed with the reason) and its suite. No duplicates: cases that differ only in data are one row.
   - Matteo reviews the sheet and marks each row approved. Only approved rows become tests.
   - Write the approved tests, compiling and failing, each with a `// Sheet row N` line, and commit them unpushed. Implement only after that.
   - When the chunk's PR is merged, copy the sheet's kept rows into the Notion Tests folder, one database per app feature, with Approved ticked only on approved rows.
5. Read all the code the change touches and the code that uses it. Find the simplest design for that code as a whole, not the smallest diff: list the parts, their layer, their one job and the contracts.
6. Implement it, refactoring the code around the change until it reads as if written for this design from the start: no duplication, dead code, workarounds or leftovers. No exceptions.
7. Check everything in "Before every push", then open the PR.
8. Report.

## Decisions

- Matteo owns architecture. Follow the Solution Document and the conventions of the code around the change.
- His approval is needed to add, replace or restructure patterns, technologies, integrations or targets, and to change a decision of the Solution Document. Bring problem, options, tradeoffs, recommendation; wait.
- Local implementation choices within the patterns are yours; don't ask about them.
- Group questions for Matteo in one round; never ask what the code or the docs answer, nor an implementation choice a sensible default settles.
- Flag architectural risks outside the task; don't fix them unasked.
- Ask Matteo for anything with legal, financial or external consequences (App Store, TestFlight, signing, paid services).
- Matteo approves every new dependency, external service, network request, entitlement, capability, permission prompt or background mode. Pin exact versions. Prefer Apple frameworks; otherwise bring library candidates (reliability, ease, adoption, maintenance, licence, recommendation).
- New UI (screen, sheet, component, new state or section) is drawn first as a Figma wireframe beside the existing frames and approved by Matteo. Build only what he approved.
- Figma costs credits: read single nodes, one screenshot after composing and one after a fix, few `use_figma` calls, copy existing frames and components. No Figma AI generation without asking.

## Tools

- Build, test and run through the `Makefile`; read it for the exact `xcodebuild` options before calling `xcodebuild` yourself.
- One test: `-only-testing:<TestTarget>/<suite>/<test>()`, with the parentheses. While coding, run only the suites the change touches; the full run is the pre-push hook's.
- The Xcode project's folders are synchronized: a file added to a target's folder joins that target. Never edit the project file by hand for that.
- Frameworks load resources with `#bundle`, never `Bundle.main`.
- Debug builds take `-now HH:mm` to freeze the clock today, and `-tasks` to start on a store in memory holding only those tasks. UI tests launch through `XCUIApplication.tony(tasks:now:)`; a test creates tasks through the UI only when that is what it tests.
- Claude can build, install and launch on Matteo's connected iPhone (`xcrun devicectl`), but can't use it. `needs device` checks are Matteo's: list what to check, never report it as verified.
- Once per clone: `git config core.hooksPath .githooks`, so pushes run the pre-push hook.

## Git

- `main` is the only long-lived branch. Never commit or push to it; everything goes through a PR.
- One chunk, one PR, closing its issue (`Closes #3`). Branch from an up-to-date `main`: `c03-cadence-and-neglect` for a chunk, plain kebab-case otherwise.
- Work in the main checkout, never in a worktree, so Matteo sees the branch in his editor.
- Catch up by rebasing onto `main`. Force-push only your own branch, `--force-with-lease`.
- Merge with `gh pr merge --squash`, one brief subject, no body. Delete the branch after.
- Small commits, imperative subject. Commit only source and the Xcode project, never build output or user files.

## Before every push

Never push red.

Tests and builds only when code changed. If it did not (documentation only), run none and push with `git push --no-verify`.

1. `make test` passes and `make build` has no errors or warnings: the pre-push hook runs both and stops a red push, so don't run them by hand just before pushing.
2. App changes: `make run` and the changed feature's UI tests, never the whole suite.
3. Visual changes: English and French, iPhone and iPad, largest Dynamic Type.
4. Read the diff: no secrets, debug code, leftovers or unrelated changes, no restated comments, no duplicated blocks, and net lines justified.

## Code

- Layers are targets: Core, Store, Adapters (system services), Presentation, UI models, UI components, screens, Debug (developer screens), Log, app. `make check-imports` and member import visibility enforce them: a module uses only what it imports.
- `guard` with early returns. `@unchecked Sendable`, `nonisolated(unsafe)` or `@preconcurrency` only with a one-line reason.
- No force unwraps, `try!` or `fatalError` in shipping code. Tests may `#require`.
- Debug-only code is `#if DEBUG`. No `///` that restates a name or signature.

## Tests

- Swift Testing, except XCTest for UI tests.
- Where the spec is silent and only the code answers, tag the test `toVerify` and list it for Matteo. A spec test the code fails gets `withKnownIssue` with the reason.
- Planner behaviour: fixtures and table-driven tests (`@Test(arguments:)`).
- One exception to "no test-only code in shipping code", in Debug builds only: the `-now` and `-tasks` launch flags, so UI tests start on a frozen clock and a store in memory instead of creating tasks through the UI.
- Fixtures never use Matteo's real records.

## Text and style

- No hardcoded user-facing text: String Catalog, English and French together. A missing string is a bug.
- Model prompts: one English text file per prompt, beside the others, answering in the passed locale's language. Parsing and prompts checked in both languages.
- Developer screens' text is English, not translated. They ship: a Debug tab in Debug builds, a shake in Release.
- No hardcoded colours, fonts, sizes or radii: tokens and components from Figma.
- Shell scripts and Makefile: named variables, one action per line.
- Flag misleading text instead of inventing fixes.

## This file

- Rules and process only. No features, file lists or versions that the code or Notion already hold.
- When a rule changes, update this file in the same PR; when an architecture decision changes, the Solution Document.
