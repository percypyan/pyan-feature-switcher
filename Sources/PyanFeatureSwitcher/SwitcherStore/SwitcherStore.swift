//
//  SwitcherStore.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 05/03/2026.
//

/// A store that keeps what switchers need to resolve features the same
/// way across launches.
///
/// The library provides two built-in implementations:
/// - ``InMemorySwitcherStore`` — lives only for the process lifetime
/// - ``UserDefaultsSwitcherStore`` — persists across launches (Apple platforms)
public protocol SwitcherStore: Sendable {
	/// Stores the identifier of a state resolved under the given filters.
	func persistState(_ identifier: String, for feature: any Feature.Type, filters: Set<String>) throws

	/// Loads the state identifier stored under the given filters, or `nil` if none was stored.
	func loadState(for feature: any Feature.Type, filters: Set<String>) throws -> String?
}
