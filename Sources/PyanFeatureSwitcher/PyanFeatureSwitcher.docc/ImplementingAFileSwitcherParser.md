# Implementing a FileSwitcherParser

Support custom file formats by conforming to ``FileSwitcherParser``.

## Overview

``FileSwitcher`` delegates the interpretation of raw configuration data
to a ``FileSwitcherParser``. The library ships with
``PropertyListFileSwitcherParser`` for property list files, but you can
add support for any format — JSON, YAML, TOML, or a proprietary
binary layout — by implementing this protocol.

## The Protocol

``FileSwitcherParser`` has a single requirement:

```swift
public protocol FileSwitcherParser: Sendable {
    func extractStateDescription(
        from data: Data,
        for features: [any Feature.Type],
        filters: Set<String>,
        categories: [FileSwitcher.Options.Category]?,
        onError: (FileSwitcherError) -> Void
    ) throws -> [String: FeatureStateDescription]
}
```

Your implementation receives:

| Parameter | Description |
|---|---|
| `data` | The raw bytes loaded by a ``FileSwitcherLoader``. |
| `features` | The registered ``Feature`` types to look for. |
| `filters` | Active filter keys (e.g. build configuration names). |
| `categories` | Optional category definitions used to validate filters. |
| `onError` | Receives each anomaly found in the data. |

It must return a dictionary mapping the identifiers of `features` to
``FeatureStateDescription`` values. ``FileSwitcher`` ignores any other
identifier and reports it as
``FileSwitcherError/unregisteredFeature(identifier:)``.

## FeatureStateDescription

``FeatureStateDescription`` tells ``FileSwitcher`` *how* to resolve a
feature's state:

```swift
public enum FeatureStateDescription {
    case constant(String)
    case randomized([String: Double])
}
```

- **`constant`** — a fixed state identifier (e.g. `"enabled"`,
  `"redesigned"`). ``FileSwitcher`` gives the feature that state.
- **`randomized`** — a probability distribution mapping state
  identifiers to weights between 0 and 1. ``FileSwitcher`` resolves
  it through a ``RandomSwitcher``.

Return state identifiers and probabilities as the data writes them:
``FileSwitcher`` checks them. It leaves a feature to its default and
reports it when its constant state, or any state of its distribution,
matches none of the feature's ``FeatureState/identifier`` values
(``FileSwitcherError/unknownState(feature:state:)``), or when its
probabilities do not each lie within `0...1` or sum above `1`
(``FileSwitcherError/invalidDistribution(feature:)``).

## Handling Filters

Filters let a single configuration file hold values for different
contexts (e.g. `Debug` vs `Release`). Your parser's only task is to
return, for each feature, the value that applies under the active
`filters`. How the format writes branches, and which value wins when
several apply, are rules of your format: document them for the people
who write its files.

> Note: The same filters are also forwarded to the
> ``FileSwitcherLoader``, so a loader can choose *which* data to fetch
> based on the active filters. Your parser may therefore receive data
> that is already scoped to a specific filter.

If your format does not support branching, you can safely ignore
`filters` and `categories`. ``PropertyListFileSwitcherParser`` documents
the rules of the property list format.

## Error Handling

Throw only when the data is unusable as a whole, such as bytes that
cannot be deserialized: throw ``FileSwitcherParserError/invalidData``
or an error of your own. ``FileSwitcher`` then falls back as it does
when loading fails.

Report any other anomaly through `onError`, skip what it concerns,
and parse the rest of the data:

- ``FileSwitcherError/unexpectedKey(path:)`` — a key your format does
  not expect there, such as a misspelled filter when `categories` are
  declared.
- ``FileSwitcherError/invalidValue(path:)`` — a value of the wrong type
  where a feature's configuration was expected.
- ``FileSwitcherError/conflictingValues(feature:paths:)`` — values for
  a feature that your format's rules cannot settle. Leave the feature
  out.

A misspelled filter or a malformed entry then costs only the features
it concerns.

In Debug builds, ``FileSwitcher`` calls your parser once more under
other filter sets, to report what goes wrong there: keep it free of
side effects.

## Example: JSON Parser

The following example parses a flat JSON object where keys are feature
identifiers and values are either a state string or a distribution
object:

```json
{
    "DarkMode": "enabled",
    "OnboardingFlow": {
        "classic": 0.5,
        "redesigned": 0.3,
        "experimental": 0.2
    }
}
```

```swift
import Foundation

struct JSONFileSwitcherParser: FileSwitcherParser {
    func extractStateDescription(
        from data: Data,
        for features: [any Feature.Type],
        filters: Set<String>,
        categories: [FileSwitcher.Options.Category]?,
        onError: (FileSwitcherError) -> Void
    ) throws -> [String: FeatureStateDescription] {
        guard let root = try? JSONSerialization.jsonObject(
            with: data
        ) as? [String: Any] else {
            throw FileSwitcherParserError.invalidData
        }

        var descriptions: [String: FeatureStateDescription] = [:]

        for feature in features {
            guard let value = root[feature.identifier] else {
                continue
            }

            if let stateIdentifier = value as? String {
                descriptions[feature.identifier] = .constant(
                    stateIdentifier
                )
            } else if let distribution = value as? [String: Double] {
                descriptions[feature.identifier] = .randomized(
                    distribution
                )
            } else {
                onError(.invalidValue(path: feature.identifier))
            }
        }

        return descriptions
    }
}
```

## Plugging It In

Pass your parser to ``FileSwitcher/init(loader:parser:options:)``
alongside any ``FileSwitcherLoader``:

```swift
let switcher = FileSwitcher(
    loader: LocalFileSwitcherLoader(path: jsonFileURL),
    parser: JSONFileSwitcherParser()
)
```

You can also create a convenience factory, mirroring
``FileSwitcher/propertyList(path:options:)``:

```swift
extension FileSwitcher {
    static func json(
        path: URL,
        options: Options = .default
    ) -> FileSwitcher {
        FileSwitcher(
            loader: LocalFileSwitcherLoader(path: path),
            parser: JSONFileSwitcherParser(),
            options: options
        )
    }
}
```
