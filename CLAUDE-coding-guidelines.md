# Coding guidelines

Tony's development and coding rules, one section per subject.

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
