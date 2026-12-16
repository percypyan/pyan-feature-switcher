# Implementing a SwitcherStore

Keep what switchers need across launches in a backend of your own by conforming to ``SwitcherStore``.

## Overview

Switchers like ``RandomSwitcher`` and ``FileSwitcher`` rely on a
``SwitcherStore`` to resolve a feature the same way across launches.
The library ships with two built-in implementations:

- ``InMemorySwitcherStore`` — process-scoped, useful for tests
- ``UserDefaultsSwitcherStore`` — persists across launches (Apple platforms)

If you need to keep values in a different backend — Keychain, a
database, or a custom file — implement your own store. Switchers call
it synchronously while bootstrapping: keep a network backend out of
it.

## The Protocol

``SwitcherStore`` has five requirements, in two groups:

```swift
public protocol SwitcherStore: Sendable {
    func persistState(_ identifier: String, for feature: any Feature.Type, filters: Set<String>) throws
    func loadState(for feature: any Feature.Type, filters: Set<String>) throws -> String?
    func removeState(for feature: any Feature.Type, filters: Set<String>) throws

    func persistBucket(_ bucket: Double, for feature: any Feature.Type) throws
    func loadBucket(for feature: any Feature.Type) throws -> Double?
}
```

A store keeps raw values only: switchers turn them back into states.

The first group keeps **state identifiers**: the
``FeatureState/identifier`` of a resolved state, under the feature and
a set of **filter** strings that describe the current context.
``FileSwitcher`` removes the state of a feature its file no longer
resolves, unless it failed to keep that feature's bucket, so that a
later load failure gives it its default.

The second group keeps **buckets**: the number in `0..<1` that
``RandomSwitcher`` draws once per feature and maps through the
feature's distribution on every launch. A bucket takes no filters,
since every filter set shares it. Return `nil` from
``SwitcherStore/loadBucket(for:)`` until a bucket has been persisted:
the switcher then draws one.

## Building Keys

Key every value with the feature's ``Feature/identifier``. It is the
type name unless the feature declares one: see ``Feature`` before
renaming a feature type.

### Handling Filters

Filters allow the same feature to have **different stored states**
depending on the active context. For example, a ``FileSwitcher``
configured with the `"Debug"` filter persists every state it resolves
under `["Debug"]`, keeping them separate from `"Release"` states, and
loads them back when its file fails to load. Buckets are not
filtered: Debug and Release read and write the same one.

A store serves a single ``FileSwitcher``: two file switchers sharing
one overwrite each other's states. Give each its own storage: an
instance over a separate backend, or its own namespace within a shared
one.

Build state keys so that different filter sets never collide:

```swift
private func stateKey(for feature: any Feature.Type, filters: Set<String>) -> String {
    let components = (filters.sorted() + [feature.identifier]).map(escaped)
    return "state.\(components.joined(separator: "."))"
}

private func escaped(_ component: String) -> String {
    return component
        .replacingOccurrences(of: "%", with: "%25")
        .replacingOccurrences(of: ".", with: "%2E")
}
```

> Important: `Set` is unordered. Always sort the filters before
> building the key to ensure deterministic lookups.

Escaping keeps the separator out of every component. Without it, a
feature identified as `Debug.DarkMode` would read the state `DarkMode`
stored under the `"Debug"` filter.

### Keeping Buckets Apart

Store buckets apart from states: in a store of their own, or under
keys no state key can take. Since every state key above starts with
`state.`, a different prefix is enough:

```swift
private func bucketKey(for feature: any Feature.Type) -> String {
    return "bucket.\(feature.identifier)"
}
```

A state written over a bucket loses it: the switcher draws a new one,
and may move the user.

## Reporting Failures

Throw when the storage itself fails, such as a database that cannot
open. A value that was never stored is not a failure: return `nil`.

No switcher lets the error escape. The feature takes its default state
for the launch, and nothing overwrites what the store holds, so users
get their state back once the storage recovers. ``FileSwitcher``
reports the error as ``FileSwitcherError/storeFailed(feature:_:)``.

## Plugging It In

Pass your store to any switcher that accepts one:

```swift
let store = KeychainSwitcherStore()

let randomSwitcher = RandomSwitcher(store: store)

let fileSwitcher = FileSwitcher.propertyList(
    path: fileURL,
    options: try .init(filters: ["Release"], store: store)
)
```
