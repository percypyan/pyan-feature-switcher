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
}
