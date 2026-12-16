//
//  TestsFixtures.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation
import Synchronization
import PyanFeatureSwitcher

enum UseOnboarding: Feature {}

enum ProfilePosition: Feature {
	enum State: String, FeatureState {
		case top
		case middle
		case bottom
	}
}

enum HomeLayout: Feature {
	enum State: String, FeatureState {
		case grid
		case list
		case carousel

		static let `default`: Self = .list
	}
}

/// Has enough states for whole percents to sum above 1 in floating point.
enum DayTheme: Feature {
	enum State: String, FeatureState {
		case monday, tuesday, wednesday, thursday, friday, saturday, sunday
	}
}

/// Takes the key a filtered `UseOnboarding` state would get if dots were not escaped.
enum DottedIdentifierFeature: Feature {
	static let identifier = "Debug.UseOnboarding"
}

final class SpyFeatureSwitcher: FeatureSwitcher {
	nonisolated(unsafe) var receivedIdentifiers: [String] = []

	func generateState(for features: [any Feature.Type]) async throws -> [String: any FeatureState] {
		receivedIdentifiers = features.map({ $0.identifier })
		return [:]
	}
}
final class MockFileSwitcherParser: FileSwitcherParser {
	nonisolated(unsafe) var result: Result<[String: FeatureStateDescription], Error> = .success([:])
	/// Overrides `result` under the given filters.
	nonisolated(unsafe) var resultsByFilters: [Set<String>: Result<[String: FeatureStateDescription], Error>] = [:]
	nonisolated(unsafe) var anomalies: [FileSwitcherError] = []
	nonisolated(unsafe) private(set) var receivedFilters: [Set<String>] = []

	func extractStateDescription(
		from data: Data,
		for features: [any Feature.Type],
		filters: Set<String>,
		categories: [FileSwitcher.Options.Category]?,
		onError: (FileSwitcherError) -> Void
	) throws -> [String: FeatureStateDescription] {
		receivedFilters.append(filters)
		anomalies.forEach(onError)
		return try (resultsByFilters[filters] ?? result).get()
	}
}

struct StubFileSwitcherLoader: FileSwitcherLoader {
	var selectingFilters: Set<String> = []

	func load(filters: Set<String>) async throws -> FileSwitcherLoaderResult {
		FileSwitcherLoaderResult(data: Data(), selectingFilters: selectingFilters)
	}
}

struct FailingFileSwitcherLoader: FileSwitcherLoader {
	enum LoadError: Error {
		case simulatedFailure
	}

	func load(filters: Set<String>) async throws -> FileSwitcherLoaderResult {
		throw LoadError.simulatedFailure
	}
}

/// A `UserDefaults` suite of its own, wiped when created and removed when released.
final class ThrowawayUserDefaults: UserDefaults {
	private let suiteName: String

	init() {
		let suiteName = "PyanFeatureSwitcherTests.\(UUID().uuidString)"
		self.suiteName = suiteName
		super.init(suiteName: suiteName)!
		removePersistentDomain(forName: suiteName)
	}

	deinit {
		removePersistentDomain(forName: suiteName)
	}

	/// The values written to the suite itself, leaving out registered defaults and launch arguments.
	var persistedValues: [String: Any] {
		persistentDomain(forName: suiteName) ?? [:]
	}
}

/// A store that fails on demand, backed by an in-memory store otherwise.
final class FlakySwitcherStore: SwitcherStore {
	enum StoreError: Error {
		case simulatedFailure
	}

	private let backing = InMemorySwitcherStore()
	nonisolated(unsafe) var failsReads = false
	nonisolated(unsafe) var failsWrites = false

	func persistState(_ identifier: String, for feature: any Feature.Type, filters: Set<String>) throws {
		guard !failsWrites else { throw StoreError.simulatedFailure }
		backing.persistState(identifier, for: feature, filters: filters)
	}

	func loadState(for feature: any Feature.Type, filters: Set<String>) throws -> String? {
		guard !failsReads else { throw StoreError.simulatedFailure }
		return backing.loadState(for: feature, filters: filters)
	}

	func removeState(for feature: any Feature.Type, filters: Set<String>) throws {
		guard !failsWrites else { throw StoreError.simulatedFailure }
		backing.removeState(for: feature, filters: filters)
	}

	func persistBucket(_ bucket: Double, for feature: any Feature.Type) throws {
		guard !failsWrites else { throw StoreError.simulatedFailure }
		backing.persistBucket(bucket, for: feature)
	}

	func loadBucket(for feature: any Feature.Type) throws -> Double? {
		guard !failsReads else { throw StoreError.simulatedFailure }
		return backing.loadBucket(for: feature)
	}
}

/// A ``FileSwitcherError`` without its underlying error, so tests can compare them.
enum ReportedError: Hashable {
	case loadFailed(restoredFeatures: [String])
	case unknownState(feature: String, state: String)
	case invalidDistribution(feature: String)
	case conflictingValues(feature: String, paths: [String])
	case unexpectedKey(path: String)
	case unregisteredFeature(identifier: String)
	case invalidValue(path: String)
	case storeFailed(feature: String)
	case invalidBucket(feature: String)
	indirect case otherFilters(Set<String>, ReportedError)

	init(_ error: FileSwitcherError) {
		switch error {
		case .loadFailed(_, let restoredFeatures): self = .loadFailed(restoredFeatures: restoredFeatures)
		case .unknownState(let feature, let state): self = .unknownState(feature: feature, state: state)
		case .invalidDistribution(let feature): self = .invalidDistribution(feature: feature)
		case .conflictingValues(let feature, let paths): self = .conflictingValues(feature: feature, paths: paths)
		case .unexpectedKey(let path): self = .unexpectedKey(path: path)
		case .unregisteredFeature(let identifier): self = .unregisteredFeature(identifier: identifier)
		case .invalidValue(let path): self = .invalidValue(path: path)
		case .storeFailed(let feature, _): self = .storeFailed(feature: feature)
		case .invalidBucket(let feature): self = .invalidBucket(feature: feature)
		case .otherFilters(let filters, let error): self = .otherFilters(filters, ReportedError(error))
		}
	}
}

/// Collects the errors a ``FileSwitcher`` reports.
final class ErrorCollector: Sendable {
	private let errors = Mutex<[FileSwitcherError]>([])

	var all: [FileSwitcherError] {
		errors.withLock { $0 }
	}

	var reported: [ReportedError] {
		all.map(ReportedError.init)
	}

	func collect(_ error: FileSwitcherError) {
		errors.withLock { $0.append(error) }
	}
}
