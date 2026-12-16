# PyanFeatureSwitcher

A lightweight, type-safe feature flag management system for Swift.

## Requirements

### Platform

- iOS 18.0+
- macOS 15.0+
- macCatalyst 18.0+
- tvOS 18.0+
- watchOS 11.0+
- visionOS 2.0+

### Toolchain

- Swift 6.2+

## Installation

Add the package dependency in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/percypyan/pyan-feature-switcher.git", .upToNextMinor(from: "0.4.0"))
]
```

## Quick Start

### Define a feature

```swift
import PyanFeatureSwitcher

enum DarkMode: Feature {}
```

### Resolve and query state

```swift
let switcher = ConstantSwitcher()
    .constant(DarkMode.self, enabled: true)

let manager = FeatureManager(switcher: switcher)
    .register(DarkMode.self)

try await manager.bootstrap()

if manager.isEnabled(DarkMode.self) {
    // Dark mode is on
}
```

### Multi-variant features

```swift
enum OnboardingFlow: Feature {
    enum State: String, FeatureState {
        case classic, redesigned, experimental
        static let `default`: Self = .classic
    }
}

let state = manager.state(of: OnboardingFlow.self)
```

## Switchers

| Switcher | Description |
|---|---|
| `ConstantSwitcher` | Hard-coded, predetermined states |
| `RandomSwitcher` | Probability-based random assignment with persistence |
| `FileSwitcher` | Reads states from configuration files (e.g. property lists) |

Switchers can be composed using `multiplex(_:)` — the receiver takes precedence over the switcher passed in.

## Storage

| Store | Description |
|---|---|
| `InMemorySwitcherStore` | Process-lifetime storage |
| `UserDefaultsSwitcherStore` | Persists across launches (Apple platforms) |

## Upgrading from 0.3

0.4 stores states and buckets under new keys and does not read those of
0.3. On the first launch after the upgrade, each randomized feature
draws a new bucket, so users may move to another variant, and a
`FileSwitcher` that fails to load has no stored state to restore. The
0.3 keys, prefixed with `PyanFeatureSwitcher.Switcher.SwitcherPersistor`,
stay in `UserDefaults`.

## Documentation

See the DocC catalog included in the package for detailed guides:

- [Getting Started](Sources/PyanFeatureSwitcher/PyanFeatureSwitcher.docc/GettingStarted.md)
- [Implementing a custom `FeatureSwitcher`](Sources/PyanFeatureSwitcher/PyanFeatureSwitcher.docc/ImplementingAFeatureSwitcher.md)
- [Implementing a custom `FileSwitcherLoader`](Sources/PyanFeatureSwitcher/PyanFeatureSwitcher.docc/ImplementingAFileSwitcherLoader.md)
- [Implementing a custom `FileSwitcherParser`](Sources/PyanFeatureSwitcher/PyanFeatureSwitcher.docc/ImplementingAFileSwitcherParser.md)
- [Implementing a custom `SwitcherStore`](Sources/PyanFeatureSwitcher/PyanFeatureSwitcher.docc/ImplementingASwitcherStore.md)

## License

See [LICENSE.md](LICENSE.md).
