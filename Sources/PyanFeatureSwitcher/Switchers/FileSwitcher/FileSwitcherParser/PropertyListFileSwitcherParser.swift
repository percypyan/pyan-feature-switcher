//
//  PropertyListFileSwitcherParser.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation

/// A ``FileSwitcherParser`` that reads feature states from a property list.
///
/// The root dictionary maps feature identifiers to a state identifier, a
/// Boolean for a ``BooleanState`` feature, or a dictionary mapping state
/// identifiers to probabilities. A key naming a filter starts a branch,
/// read only when the filter is active. It holds features at the root or
/// within another branch, and a feature's value within a feature:
///
/// ```xml
/// <dict>
///     <key>DarkMode</key>
///     <dict>
///         <key>Debug</key>
///         <true/>
///         <key>Release</key>
///         <false/>
///     </dict>
///     <key>Debug</key>
///     <dict>
///         <key>OnboardingFlow</key>
///         <string>experimental</string>
///     </dict>
/// </dict>
/// ```
///
/// A value overrides another when its filters include all of the other's
/// and more, whatever the key order. The parser reports each anomaly
/// through `onError` and skips what it concerns:
/// - ``FileSwitcherError/conflictingValues(feature:paths:)``: two values
///   under the same filters, values none of which overrides all the
///   others, or filters of two categories at one level of a feature. The
///   feature is left out.
/// - ``FileSwitcherError/unexpectedKey(path:)``: a feature within a
///   feature, a filter already on its path, or another choice of its
///   category. With categories declared, also a key that is neither a
///   feature, a state nor a category choice, such as a misspelled filter;
///   without them, such a key is ignored.
/// - ``FileSwitcherError/invalidValue(path:)``: a value of the wrong type.
///
/// Within a feature, a key holding a number joins its distribution, so a
/// misspelled state there leaves the feature out as
/// ``FileSwitcherError/unknownState(feature:state:)``. A key repeated
/// within one dictionary goes unnoticed: its last value is read.
public struct PropertyListFileSwitcherParser: FileSwitcherParser {
	public init() {}

	public func extractStateDescription(
		from data: Data,
		for features: [any Feature.Type],
		filters: Set<String>,
		categories: [FileSwitcher.Options.Category]?,
		onError: (FileSwitcherError) -> Void
	) throws -> [String: FeatureStateDescription] {
		guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
			throw FileSwitcherParserError.invalidData
		}

		var reading = PropertyListReading(
			features: Dictionary(features.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first }),
			filters: filters,
			categories: categories
		)
		reading.readSection(root, usedFilters: [], path: nil, onError: onError)
		return reading.descriptions(onError: onError)
	}
}

/// Collects every value the active branches of a property list give each feature.
private struct PropertyListReading {
	private struct Candidate {
		let description: FeatureStateDescription
		let filters: Set<String>
		let path: String
	}

	private let features: [String: any Feature.Type]
	private let filters: Set<String>
	private let categories: [FileSwitcher.Options.Category]?

	private var candidates: [String: [Candidate]] = [:]
	private var rejectedFeatures: Set<String> = []

	init(features: [String: any Feature.Type], filters: Set<String>, categories: [FileSwitcher.Options.Category]?) {
		self.features = features
		self.filters = filters
		self.categories = categories
	}

	mutating func readSection(
		_ section: [String: Any],
		usedFilters: Set<String>,
		path: String?,
		onError: (FileSwitcherError) -> Void
	) {
		for (key, value) in section.sorted(by: { $0.key < $1.key }) {
			let keyPath = path.map { "\($0).\(key)" } ?? key

			if isUsed(key, along: usedFilters) {
				onError(.unexpectedKey(path: keyPath))
			} else if filters.contains(key) {
				guard let branch = value as? [String: Any] else {
					onError(.invalidValue(path: keyPath))
					continue
				}
				readSection(branch, usedFilters: usedFilters.union([key]), path: keyPath, onError: onError)
			} else if let feature = features[key] {
				readFeature(feature, value, usedFilters: usedFilters, path: keyPath, onError: onError)
			} else if categories != nil, categoryIndex(of: key) == nil {
				onError(.unexpectedKey(path: keyPath))
			}
		}
	}

	func descriptions(onError: (FileSwitcherError) -> Void) -> [String: FeatureStateDescription] {
		var descriptions: [String: FeatureStateDescription] = [:]
		for (identifier, candidates) in candidates.sorted(by: { $0.key < $1.key })
		where !rejectedFeatures.contains(identifier) {
			let duplicates = candidates.filter { candidate in
				candidates.contains { $0.path != candidate.path && $0.filters == candidate.filters }
			}
			let mostSpecific = candidates.filter { candidate in
				!candidates.contains { candidate.filters.isStrictSubset(of: $0.filters) }
			}
			if duplicates.isEmpty, mostSpecific.count == 1 {
				descriptions[identifier] = mostSpecific[0].description
			} else {
				let conflicting = duplicates.isEmpty ? mostSpecific : duplicates
				onError(.conflictingValues(feature: identifier, paths: conflicting.map(\.path).sorted()))
			}
		}
		return descriptions
	}

	private mutating func readFeature(
		_ feature: any Feature.Type,
		_ value: Any,
		usedFilters: Set<String>,
		path: String,
		onError: (FileSwitcherError) -> Void
	) {
		if let state = stateIdentifier(of: feature, in: value) {
			add(.constant(state), for: feature.identifier, filters: usedFilters, path: path)
		} else if let configuration = value as? [String: Any] {
			readConfiguration(configuration, of: feature, usedFilters: usedFilters, path: path, onError: onError)
		} else {
			onError(.invalidValue(path: path))
		}
	}

	private mutating func readConfiguration(
		_ configuration: [String: Any],
		of feature: any Feature.Type,
		usedFilters: Set<String>,
		path: String,
		onError: (FileSwitcherError) -> Void
	) {
		let filterKeys = configuration.keys.filter { key in
			!isUsed(key, along: usedFilters) && (filters.contains(key) || categoryIndex(of: key) != nil)
		}
		guard Set(filterKeys.compactMap(categoryIndex)).count <= 1 else {
			onError(.conflictingValues(feature: feature.identifier, paths: filterKeys.sorted().map { "\(path).\($0)" }))
			rejectedFeatures.insert(feature.identifier)
			return
		}

		var distribution: [String: Double] = [:]

		for (key, value) in configuration.sorted(by: { $0.key < $1.key }) {
			let keyPath = "\(path).\(key)"

			if isUsed(key, along: usedFilters) || features[key] != nil {
				onError(.unexpectedKey(path: keyPath))
			} else if filters.contains(key) {
				readFeature(feature, value, usedFilters: usedFilters.union([key]), path: keyPath, onError: onError)
			} else if categoryIndex(of: key) != nil {
				continue
			} else if let probability = probability(in: value) {
				distribution[key] = probability
			} else if feature.stateIdentifiers.contains(key) {
				onError(.invalidValue(path: keyPath))
			} else if categories != nil {
				onError(.unexpectedKey(path: keyPath))
			}
		}

		if !distribution.isEmpty {
			add(.randomized(distribution), for: feature.identifier, filters: usedFilters, path: path)
		}
	}

	private mutating func add(_ description: FeatureStateDescription, for identifier: String, filters: Set<String>, path: String) {
		candidates[identifier, default: []].append(Candidate(description: description, filters: filters, path: path))
	}

	/// Whether `key` repeats a filter on its path, or names another choice of that filter's category.
	private func isUsed(_ key: String, along usedFilters: Set<String>) -> Bool {
		if usedFilters.contains(key) {
			return true
		}
		guard let category = categoryIndex(of: key) else {
			return false
		}
		return usedFilters.contains { categoryIndex(of: $0) == category }
	}

	private func categoryIndex(of key: String) -> Int? {
		return categories?.firstIndex { $0.choices.contains(key) }
	}

	private func stateIdentifier(of feature: any Feature.Type, in value: Any) -> String? {
		if let identifier = value as? String {
			return identifier
		} else if feature.stateType == BooleanState.self, let isEnabled = boolean(in: value) {
			return isEnabled ? BooleanState.enabled.identifier : BooleanState.disabled.identifier
		}
		return nil
	}

	// A property list Boolean bridges to NSNumber like its numbers: only its CF type tells them apart.
	private func boolean(in value: Any) -> Bool? {
		guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
			return nil
		}
		return number.boolValue
	}

	private func probability(in value: Any) -> Double? {
		guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
			return nil
		}
		return number.doubleValue
	}
}
