# Coding guidelines

Tony's development and coding rules, one section per subject.

## Code

- Layers are targets: Core, Store, Adapters (system services), Presentation, UI models, UI components, screens, Debug (developer screens), Log, app. `make check-imports` and member import visibility enforce them: a module uses only what it imports.
- `guard` with early returns. `@unchecked Sendable`, `nonisolated(unsafe)` or `@preconcurrency` only with a one-line reason.
- No force unwraps, `try!` or `fatalError` in shipping code. Tests may `#require`.
- Debug-only code is `#if DEBUG`. No `///` that restates a name or signature.
- Frameworks load resources with `#bundle`, never `Bundle.main`.
- Scheduler and energy tunables (guessed numbers) live in one JSON file, not in code.

## Tests

- Swift Testing, except XCTest for UI tests.
- Where the spec is silent and only the code answers, tag the test `toVerify` and list it for Matteo. A spec test the code fails gets `withKnownIssue` with the reason.
- Scheduler behaviour: fixtures and table-driven tests (`@Test(arguments:)`).
- One exception to "no test-only code in shipping code", in Debug builds only: the `-now` and `-tasks` launch flags, so UI tests start on a frozen clock and a store in memory instead of creating tasks through the UI.
- Fixtures never use Matteo's real records.
- Debug-only code gets no tests.

## Text and style

- No hardcoded user-facing text: String Catalog, English and French together. A missing string is a bug.
- Model prompts: one English text file per prompt, beside the others, answering in the passed locale's language. Parsing and prompts checked in both languages.
- Developer screens' text is English, not translated. They ship: a Debug tab in Debug builds, a shake in Release.
- No hardcoded colours, fonts, sizes or radii: tokens and components from Figma.
- Shell scripts and Makefile: named variables, one action per line.

## Messages from Core to the user

- Core tells the user something (a refused action, for example) by throwing a typed error. It never returns wording.
- The store catches it; the view model maps it to a localised alert. Text lives in the String Catalog.

## View models and data models

Applies to every SwiftUI view: screen, sheet, component, Debug view.

- A view takes one input: its view model or its data model. It decides nothing:
  no `if` on domain state, no formatting, no own strings.
- Data model: an `Equatable` value struct of localised, formatted values plus actions.
  It computes nothing from domain state. The parent's view model stores it and replaces it when it changes.
- View model: used when what the view shows can change. `@MainActor @Observable final class`,
  created once, with stored `private(set)` properties, each a value or data model.
  No computed properties for what the view shows.
- Each property comes from a pure static reducer, run again only when something it read
  changes, and assigned only if different. Tests target the reducers.
- A change of clock, calendar or locale recomputes every property.
- Actions are built once. `Action(id:parameters:)` equality uses both, so parameters hold
  everything the closure depends on.
- A child view takes only the property it draws.
- Awaited lifecycle work (`load()`) stays an async view model method.
- Every view and token has a Debug preview with sample data; view models have a `preview(...)` factory.

### Screens

One store per screen, one direction.

1. State: internal `@Observable` class of business values, seen only by TonyPresentation.
2. Store: the state's only writer; one method per change; does the async work;
   dependencies, clock included, passed to `init`.
3. View model, then view, as above.
4. User action → data model closure → store method.

- A form with its own lifetime may get a child store, created by its screen's store.
- Component data models in TonyUIModels, views in TonyUIKit; view models in
  TonyPresentation, screens in TonyScreens.
