//
//  SwitcherStore.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 05/03/2026.
//

/// A store that keeps what switchers need to resolve features the same
/// way across launches.
///
/// A store holds two kinds of values:
/// - **State identifiers**, keyed by feature and filter set.
///   ``FileSwitcher`` stores the identifier of every state it resolves,
///   removes those of the features its file leaves unresolved, unless it
///   failed to keep their bucket, and restores them when its file fails
///   to load.
/// - **Buckets**, one per feature whatever the filters: a number in
///   `0..<1` drawn once and mapped by ``RandomSwitcher`` through the
///   feature's distribution on every launch.
///
/// Keep the two apart: a bucket must never overwrite a state, nor the
/// reverse. A store only keeps values; switchers turn identifiers back
/// into states.
///
/// A method throws when the storage itself fails. No switcher lets that
/// error escape: a feature whose bucket cannot be read or written takes
/// its default state for the launch, and nothing overwrites what the
/// store holds.
///
/// The library provides two built-in implementations:
/// - ``InMemorySwitcherStore`` — lives only for the process lifetime
/// - ``UserDefaultsSwitcherStore`` — persists across launches (Apple platforms)
public protocol SwitcherStore: Sendable {
	/// Stores the identifier of a state resolved under the given filters.
	func persistState(_ identifier: String, for feature: any Feature.Type, filters: Set<String>) throws

	/// Loads the state identifier stored under the given filters, or `nil` if none was stored.
	func loadState(for feature: any Feature.Type, filters: Set<String>) throws -> String?

	/// Removes the state identifier stored under the given filters, if any.
	func removeState(for feature: any Feature.Type, filters: Set<String>) throws

	/// Stores the bucket drawn for a feature, a number in `0..<1`.
	func persistBucket(_ bucket: Double, for feature: any Feature.Type) throws

	/// Loads the bucket drawn for a feature, or `nil` if none was drawn yet.
	func loadBucket(for feature: any Feature.Type) throws -> Double?
}
