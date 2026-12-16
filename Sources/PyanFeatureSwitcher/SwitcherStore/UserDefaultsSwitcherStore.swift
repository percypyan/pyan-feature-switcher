//
//  UserDefaultsSwitcherStore.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 05/03/2026.
//

#if canImport(Darwin)

import Foundation

/// A ``SwitcherStore`` backed by `UserDefaults`.
///
/// This is the default store on Apple platforms. State identifiers and
/// buckets survive app restarts, ensuring users see a consistent
/// experience. Their keys start with `PyanFeatureSwitcher.State.` and
/// `PyanFeatureSwitcher.Bucket.`, and stay the same across versions of
/// the library.
public struct UserDefaultsSwitcherStore: SwitcherStore {
	// Unsafe is fine because UserDefaults is thread-safe
	nonisolated(unsafe) private let userDefaults: UserDefaults

	/// Creates a store backed by the given `UserDefaults` suite.
	/// - Parameter userDefaults: The defaults database to use. Defaults to `.standard`.
	public init(userDefaults: UserDefaults = .standard) {
		self.userDefaults = userDefaults
	}

	public func persistState(_ identifier: String, for feature: any Feature.Type, filters: Set<String>) {
		userDefaults.set(identifier, forKey: stateKey(for: feature, filters: filters))
	}

	public func loadState(for feature: any Feature.Type, filters: Set<String>) -> String? {
		return userDefaults.string(forKey: stateKey(for: feature, filters: filters))
	}

	public func removeState(for feature: any Feature.Type, filters: Set<String>) {
		userDefaults.removeObject(forKey: stateKey(for: feature, filters: filters))
	}

	public func persistBucket(_ bucket: Double, for feature: any Feature.Type) {
		userDefaults.set(bucket, forKey: bucketKey(for: feature))
	}

	public func loadBucket(for feature: any Feature.Type) -> Double? {
		return userDefaults.object(forKey: bucketKey(for: feature)) as? Double
	}

	private func stateKey(for feature: any Feature.Type, filters: Set<String>) -> String {
		// Escaped so that no filter or identifier can take the dots between components
		let components = (filters.sorted() + [feature.identifier]).map(escaped)
		return "PyanFeatureSwitcher.State.\(components.joined(separator: "."))"
	}

	private func bucketKey(for feature: any Feature.Type) -> String {
		return "PyanFeatureSwitcher.Bucket.\(feature.identifier)"
	}

	private func escaped(_ component: String) -> String {
		return component
			.replacingOccurrences(of: "%", with: "%25")
			.replacingOccurrences(of: ".", with: "%2E")
	}
}

#endif
