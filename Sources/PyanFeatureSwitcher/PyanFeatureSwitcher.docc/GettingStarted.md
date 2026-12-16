# Getting Started

Define features, choose a switching strategy, and query state at runtime.

## Overview

This guide walks through defining features, configuring switchers,
bootstrapping the manager, and querying feature states.

## Defining Features

A feature is a type conforming to ``Feature``. The default state type
is ``BooleanState`` (enabled / disabled):

```swift
enum DarkMode: Feature {}
```

For multi-variant features, declare a custom ``FeatureState``:

```swift
enum OnboardingFlow: Feature {
    enum State: String, FeatureState {
        case classic
        case redesigned
        case experimental
    }
}
```

If you want to reuse an existing enum, you can also use `typealias`:

```swift
enum OnboardingVariant: String, FeatureState { /* ... */ }

enum OnboardingFlow: Feature {
    typealias State = OnboardingVariant
}
```

### Default state

By default, the **first defined case** will be used as the default, but you
can explicitly define a default state for a feature.

```swift
enum OnboardingFlow: Feature {
    enum State: String, FeatureState {
        case classic // Implicitly used
        case redesigned
        case experimental

        // Explicitly sets the default
        static let `default`: Self = .redesigned
    }
}
```

## Choosing a Switcher

### Constant values

Use ``ConstantSwitcher`` when states are known ahead of time:

```swift
let switcher = ConstantSwitcher()
    .constant(DarkMode.self, enabled: true)
    .constant(OnboardingFlow.self, state: .redesigned)
```

### Random assignment

Use ``RandomSwitcher`` for probability-based assignment:

```swift
let switcher = RandomSwitcher()
    .probabilities(for: OnboardingFlow.self, [
        .classic: 0.5,
        .redesigned: 0.3,
        .experimental: 0.2
    ])
```

States without a probability share what is left equally. When every
state has one and they sum below `1.0`, the rest resolves to the
state's ``FeatureState/default``.

#### Stable bucket

The first time a feature resolves, the switcher draws its **bucket**:
a number in `0..<1`, persisted in the provided ``SwitcherStore`` and
drawn again only if the store gives it back outside that range. Every
launch maps that bucket through the current distribution: each state
takes an interval as wide as its share, and the intervals are laid end
to end in the case order of the feature's `State`. With the distribution
above, `classic` takes `0..<0.5`, `redesigned` takes `0.5..<0.8` and
`experimental` takes `0.8..<1`.

A user keeps their state as long as the distribution holds. Changing
a share only moves the users whose bucket falls between the old and
the new boundary: raising `classic` to `0.6` at the expense of
`redesigned` moves the buckets in `0.5..<0.6`, and nobody else.

#### Ordering cases

Because the interval order is the case order, plan it for the shares
you expect to change:

- A transfer between two adjacent cases only moves the users at their
  shared boundary. Any other transfer shifts the cases in between, and
  moves their users too.
- Place the reservoir case, the one others take their share from, next
  to the cases expected to grow. With three cases, put it in the middle:
  either end can then grow without moving the other end's users. With
  more, only the reservoir's two neighbours grow without shifting
  others.
- Reordering cases moves users. Append new cases at the end of the enum.
- Configure every state of a randomized feature explicitly. Otherwise
  adding a case changes the share of the unconfigured ones, and moves
  their users.

```swift
enum CheckoutFlow: Feature {
    enum State: String, FeatureState {
        case express
        case standard // Reservoir: both neighbours grow from it
        case guest
    }
}

let switcher = RandomSwitcher()
    .probabilities(for: CheckoutFlow.self, [
        .express: 0.1,
        .standard: 0.8,
        .guest: 0.1
    ])
```

### File-driven configuration

Use ``FileSwitcher`` to read states from a property list (or any
custom format via ``FileSwitcherParser``):

```swift
let path = Bundle.main.url(forResource: "Features", withExtension: "plist")!
let switcher = FileSwitcher.propertyList(path: path)
```

The plist can contain constant values, randomized distributions,
and filter branches (e.g. per build configuration):

```xml
<dict>
    <key>DarkMode</key>
    <dict>
        <key>Debug</key>
        <true/>
        <key>Release</key>
        <false/>
    </dict>
    <key>OnboardingFlow</key>
    <dict>
        <key>classic</key>
        <real>0.5</real>
        <key>redesigned</key>
        <real>0.5</real>
        <key>Debug</key>
        <string>experimental</string>
    </dict>
</dict>
```

A value in the branch of an active filter overrides the values outside
that branch: above, `OnboardingFlow` is `experimental` in Debug, and
randomized elsewhere. ``PropertyListFileSwitcherParser`` details the format and
what it rejects.

A randomized feature maps its bucket through the file's distribution,
as ``RandomSwitcher`` does. A constant state never reads or writes the
bucket: a feature that turns constant then randomized again maps its
old bucket through the distribution in force at that time.

#### Handling failures

Resolution never fails. When the file cannot be loaded or read, each
feature takes the state resolved on the last successful load, or its
default when that load did not resolve it or load failure recovery is
disabled. A feature whose bucket the store failed to keep on that load
takes the state stored before it instead. An anomaly in an otherwise
usable file, such as a state the feature does not have, only leaves out
what it concerns. A misspelled filter is an anomaly only when the
options declare categories: without them, the parser cannot tell it
from the filter of another context, and ignores it.

Each of these fallbacks is reported as a ``FileSwitcherError`` through
the `onError` handler of the options. By default, it stops Debug builds
with an assertion failure on each error a developer can fix: an anomaly
in the file, or a load failure the loader does not mark as
``FileSwitcherLoaderError/transient(_:)``. Store failures and transient
load failures pass, and Release builds never stop. Pass a handler of
your own to log the errors: it then decides what each one calls for.

```swift
let switcher = FileSwitcher.propertyList(
    path: path,
    options: try .init(
        filters: ["Release"],
        categories: [.exclusive(["Debug", "Release"])],
        store: UserDefaultsSwitcherStore(),
        onError: { error in logger.warning("Feature fallback: \(error)") }
    )
)
```

A load failure carries the error its loader threw, as is: it may hold
file paths or URLs. Keep secrets out of the URLs a loader requests.

In Debug builds, ``FileSwitcher`` also reads the data it loaded under
other filter sets, without loading it again, nor resolving or storing
anything there. A Release value naming a state the feature does not
have then shows while developing rather than after shipping. Each
category the active filters pick from takes each of its choices in
turn, but a category whose filter chose the file keeps its active
choice; the others stay unpicked. Each error found there reaches
`onError` as ``FileSwitcherError/otherFilters(_:_:)``, with the filters
it occurred under. Without categories, only the active filters are
read.

A configuration error in the options themselves, such as a filter that
belongs to no category, makes their initializer throw: it shows on the
first run, in Debug.

#### Using LocalFileSwitcherLoader

Use ``LocalFileSwitcherLoader`` to load a file from the local file system.

``LocalFileSwitcherLoader`` provides two initializers:

- **Static path** — ``LocalFileSwitcherLoader/init(path:)`` reads from
a fixed URL, ignoring filters.

```swift
let loader = LocalFileSwitcherLoader(
    path: Bundle.main.url(forResource: "Features", withExtension: "plist")!
)
```

- **Factory** — ``LocalFileSwitcherLoader/init(factory:)`` receives
the active filters and returns the URL to read from, with the filters
that chose it, or throws when there is none. Here the platform picks
the file, which holds the Debug and Release values:

```swift
let loader = LocalFileSwitcherLoader { filters in
    let platform = filters.intersection(["iOS", "macOS"])
    let name = "Features-\(platform.sorted().joined())"
    guard let url = Bundle.main.url(forResource: name, withExtension: "plist") else {
        throw CocoaError(.fileNoSuchFile)
    }
    return (url: url, selectingFilters: platform)
}
```

A file missing for the active filters is a configuration error. Debug
validation keeps the selecting filters, so the files of other platforms
need not ship with this build.

> Notice: Filters are passed using a `Set`, which are unordered by default. You will need
> to order them in some way to ensure you always pass the same path for a given filters
> `Set`.

#### Custom `FileSwitcherLoader` and `FileSwitcherParser`

You can implement custom ``FileSwitcherLoader`` and ``FileSwitcherParser`` (or
use third-party ones) to load states from different sources and formats. For
example, you could define `RemoteFileSwitcherLoader` and
`JSONFileSwitcherParser` to handle a JSON file served over the internet.

See <doc:ImplementingAFileSwitcherLoader> and
<doc:ImplementingAFileSwitcherParser> for detailed guides.

### Combining switchers

Compose multiple switchers with ``MultiplexSwitcher`` or the
convenience ``FeatureSwitcher/multiplex(_:)`` extension.
Later switchers in the array take precedence:

```swift
let switcher = MultiplexSwitcher(switchers: [
    FileSwitcher.propertyList(path: fileURL),
    ConstantSwitcher().constant(DarkMode.self, enabled: true)
])
```

Or equivalently, using the extensions:

```swift
let switcher = ConstantSwitcher() // Has priority
    .constant(DarkMode.self, enabled: true)
    .multiplex(FileSwitcher.propertyList(path: fileURL))
```

To combine file switchers, give each one a store of its own, such as a
``UserDefaultsSwitcherStore`` on a suite of its own: two file switchers
sharing a store overwrite each other's states.

## Bootstrapping the Manager

Every manager needs to be bootstrapped once and only once. This
will trigger the effective setting of a state of each registered feature
using its switcher.

Register your features, then call ``FeatureManager/bootstrap()``:

```swift
let manager = FeatureManager(switcher: switcher)
    .register(DarkMode.self)
    .register(OnboardingFlow.self)

await manager.bootstrap()
```

## Querying State

For boolean features use the convenience ``FeatureManager/isEnabled(_:)``:

```swift
if manager.isEnabled(DarkMode.self) { ... }
```

For multi-variant features use ``FeatureManager/state(of:)``:

```swift
switch manager.state(of: OnboardingFlow.self) {
case .classic:
    showClassicOnboarding()
case .redesigned:
    showRedesignedOnboarding()
case .experimental:
    showExperimentalOnboarding()
}
```

## Storage

Switchers that involve randomness or file loading use a
``SwitcherStore`` to persist results:

- ``UserDefaultsSwitcherStore`` (default on Apple platforms) —
  persists across launches
- ``InMemorySwitcherStore`` — useful for testing or ephemeral contexts

Pass a custom store when creating a switcher:

```swift
let switcher = RandomSwitcher(store: InMemorySwitcherStore())
```

Stored values are keyed by ``Feature/identifier``: declare it before
renaming a feature type, or users lose their assignment.

### Filter-Aware Storage

States are stored under a set of filters, so the same feature can
have different stored states depending on the active context
(e.g. `"Debug"` vs `"Release"`).

``FileSwitcher`` persists every state it resolves, constant or
random, under its ``FileSwitcher/Options`` filters, and removes the
stored state of the features its file leaves unresolved, unless it
failed to keep their bucket. When loading fails, it restores them from
there.

Buckets take no filters: a feature has one bucket, shared by every
filter set. Debug and Release map the same number through their own
distribution.

See <doc:ImplementingASwitcherStore> for a guide on building a custom
store implementation.

