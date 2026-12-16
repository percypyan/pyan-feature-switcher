//
//  SwitcherStoreTests.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 06/03/2026.
//

import Testing
@testable import PyanFeatureSwitcher

enum TestableSwitcherStore {
	case inMemory
	case userDefaults

	func new() -> any SwitcherStore {
		return switch self {
		case .inMemory: InMemorySwitcherStore()
		case .userDefaults: UserDefaultsSwitcherStore(userDefaults: ThrowawayUserDefaults())
		}
	}
}

@Suite("SwitcherStore implementations")
struct SwitcherStoreImplementationTests {
	static let storesToTest: [TestableSwitcherStore] = [.inMemory, .userDefaults]

	// MARK: - Persist and Load

	@Test("persists and loads a state identifier", arguments: storesToTest)
	func persistsAndLoadsState(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("middle", for: ProfilePosition.self, filters: [])

		#expect(try store.loadState(for: ProfilePosition.self, filters: []) == "middle")
	}

	@Test("overwrites previously persisted state", arguments: storesToTest)
	func overwritesPreviousState(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: [])
		try store.persistState("disabled", for: UseOnboarding.self, filters: [])

		#expect(try store.loadState(for: UseOnboarding.self, filters: []) == "disabled")
	}

	@Test("returns nil when no state has been persisted", arguments: storesToTest)
	func returnsNilForMissingState(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		#expect(try store.loadState(for: UseOnboarding.self, filters: []) == nil)
	}

	@Test("removes the state stored under the given filters only", arguments: storesToTest)
	func removesStateUnderGivenFiltersOnly(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()
		try store.persistState("enabled", for: UseOnboarding.self, filters: ["Debug"])
		try store.persistState("disabled", for: UseOnboarding.self, filters: ["Release"])

		try store.removeState(for: UseOnboarding.self, filters: ["Debug"])

		#expect(try store.loadState(for: UseOnboarding.self, filters: ["Debug"]) == nil)
		#expect(try store.loadState(for: UseOnboarding.self, filters: ["Release"]) == "disabled")
	}

	// MARK: - Feature isolation

	@Test("stores states independently per feature", arguments: storesToTest)
	func storesStatesIndependentlyPerFeature(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: [])
		try store.persistState("bottom", for: ProfilePosition.self, filters: [])

		#expect(try store.loadState(for: UseOnboarding.self, filters: []) == "enabled")
		#expect(try store.loadState(for: ProfilePosition.self, filters: []) == "bottom")
	}

	@Test("keeps a dotted identifier apart from a filtered state", arguments: storesToTest)
	func keepsDottedIdentifierApartFromFilteredState(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: ["Debug"])
		try store.persistState("disabled", for: DottedIdentifierFeature.self, filters: [])

		#expect(try store.loadState(for: UseOnboarding.self, filters: ["Debug"]) == "enabled")
	}

	// MARK: - Filters

	@Test("isolates states by filter set", arguments: storesToTest)
	func isolatesStatesByFilters(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: ["Debug"])
		try store.persistState("disabled", for: UseOnboarding.self, filters: ["Release"])

		#expect(try store.loadState(for: UseOnboarding.self, filters: ["Debug"]) == "enabled")
		#expect(try store.loadState(for: UseOnboarding.self, filters: ["Release"]) == "disabled")
	}

	@Test("unfiltered load does not return filtered state", arguments: storesToTest)
	func unfilteredLoadDoesNotReturnFilteredState(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: ["Debug"])

		#expect(try store.loadState(for: UseOnboarding.self, filters: []) == nil)
	}

	@Test("filtered load does not return unfiltered state", arguments: storesToTest)
	func filteredLoadDoesNotReturnUnfilteredState(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: [])

		#expect(try store.loadState(for: UseOnboarding.self, filters: ["Debug"]) == nil)
	}

	@Test("filter order does not affect lookup", arguments: storesToTest)
	func filterOrderDoesNotAffectLookup(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: ["B", "A"])

		#expect(try store.loadState(for: UseOnboarding.self, filters: ["A", "B"]) == "enabled")
	}

	@Test("keeps a dotted filter apart from separate filters", arguments: storesToTest)
	func keepsDottedFilterApartFromSeparateFilters(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: ["A.B"])
		try store.persistState("disabled", for: UseOnboarding.self, filters: ["A", "B"])

		#expect(try store.loadState(for: UseOnboarding.self, filters: ["A.B"]) == "enabled")
	}

	// MARK: - Buckets

	@Test("persists and loads a bucket", arguments: storesToTest)
	func persistsAndLoadsBucket(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistBucket(0.25, for: UseOnboarding.self)

		#expect(try store.loadBucket(for: UseOnboarding.self) == 0.25)
	}

	@Test("returns nil when no bucket has been persisted", arguments: storesToTest)
	func returnsNilForMissingBucket(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		#expect(try store.loadBucket(for: UseOnboarding.self) == nil)
	}

	@Test("stores buckets independently per feature", arguments: storesToTest)
	func storesBucketsIndependentlyPerFeature(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistBucket(0.25, for: UseOnboarding.self)
		try store.persistBucket(0.75, for: ProfilePosition.self)

		#expect(try store.loadBucket(for: UseOnboarding.self) == 0.25)
		#expect(try store.loadBucket(for: ProfilePosition.self) == 0.75)
	}

	@Test("keeps a bucket apart from the feature's state", arguments: storesToTest)
	func keepsBucketApartFromState(storeToTest: TestableSwitcherStore) throws {
		let store = storeToTest.new()

		try store.persistState("enabled", for: UseOnboarding.self, filters: [])
		try store.persistBucket(0.25, for: UseOnboarding.self)

		#expect(try store.loadState(for: UseOnboarding.self, filters: []) == "enabled")
		#expect(try store.loadBucket(for: UseOnboarding.self) == 0.25)
	}
}

@Suite("UserDefaultsSwitcherStore keys")
struct UserDefaultsSwitcherStoreKeyTests {
	private let userDefaults = ThrowawayUserDefaults()

	@Test("stores a state under a key made of the sorted filters and the identifier")
	func storesStateUnderStableKey() throws {
		let store = UserDefaultsSwitcherStore(userDefaults: userDefaults)

		store.persistState("enabled", for: UseOnboarding.self, filters: ["Release", "iOS"])

		#expect(userDefaults.string(forKey: "PyanFeatureSwitcher.State.Release.iOS.UseOnboarding") == "enabled")
	}

	@Test("escapes dots and percent signs in state keys")
	func escapesStateKeyComponents() throws {
		let store = UserDefaultsSwitcherStore(userDefaults: userDefaults)

		store.persistState("enabled", for: DottedIdentifierFeature.self, filters: ["50%"])

		#expect(userDefaults.string(forKey: "PyanFeatureSwitcher.State.50%25.Debug%2EUseOnboarding") == "enabled")
	}

	@Test("stores a bucket under a key made of the identifier")
	func storesBucketUnderStableKey() throws {
		let store = UserDefaultsSwitcherStore(userDefaults: userDefaults)

		store.persistBucket(0.25, for: UseOnboarding.self)

		#expect(userDefaults.object(forKey: "PyanFeatureSwitcher.Bucket.UseOnboarding") as? Double == 0.25)
	}

	@Test("writes a state that a registered default already gives")
	func writesStateGivenByRegisteredDefault() throws {
		let store = UserDefaultsSwitcherStore(userDefaults: userDefaults)
		userDefaults.register(defaults: ["PyanFeatureSwitcher.State.RegisteredDefaultFeature": "enabled"])

		store.persistState("enabled", for: RegisteredDefaultFeature.self, filters: [])

		#expect(userDefaults.persistedValues["PyanFeatureSwitcher.State.RegisteredDefaultFeature"] as? String == "enabled")
	}
}

/// Has a key of its own, as a registered default may outlive the test that registers it.
private enum RegisteredDefaultFeature: Feature {}
