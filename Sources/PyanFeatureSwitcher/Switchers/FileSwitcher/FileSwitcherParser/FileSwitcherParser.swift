//
//  FileSwitcherParser.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation

/// Errors thrown by ``FileSwitcherParser`` implementations.
///
/// > Warning: Minor versions of the library may add cases: switch over
/// them with an `@unknown default` case.
public enum FileSwitcherParserError: Error {
	/// The data could not be parsed (e.g. malformed plist).
	case invalidData
}

/// A type that extracts ``FeatureStateDescription`` values from raw data.
///
/// Conform to this protocol to support custom file formats.
/// The library ships with ``PropertyListFileSwitcherParser`` for
/// property list files.
public protocol FileSwitcherParser: Sendable {
	/// Parses raw data and returns a description for each recognized feature.
	///
	/// Throw only when the data is unusable as a whole, such as
	/// ``FileSwitcherParserError/invalidData``: ``FileSwitcher`` then falls
	/// back as when loading fails. Report an anomaly in otherwise usable
	/// data through `onError`, skip it, and parse the rest.
	/// - Parameters:
	///   - data: The raw configuration data.
	///   - features: The registered feature types to look for.
	///   - filters: Active filter keys (e.g. build configuration names).
	///   - categories: Optional category definitions for filter validation.
	///   - onError: Receives each anomaly found in the data.
	/// - Returns: A dictionary mapping the identifiers of `features` to their state descriptions.
	///   ``FileSwitcher`` reports any other identifier as ``FileSwitcherError/unregisteredFeature(identifier:)``.
	func extractStateDescription(
		from data: Data,
		for features: [any Feature.Type],
		filters: Set<String>,
		categories: [FileSwitcher.Options.Category]?,
		onError: (FileSwitcherError) -> Void
	) throws -> [String: FeatureStateDescription]
}
