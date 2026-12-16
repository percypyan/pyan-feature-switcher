//
//  FileSwitcherTests.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Testing
import Foundation
@testable import PyanFeatureSwitcher

private func makeFileSwitcher(
	parsing descriptions: [String: FeatureStateDescription],
	anomalies: [FileSwitcherError] = [],
	filters: Set<String> = [],
	categories: [FileSwitcher.Options.Category]? = nil,
	store: SwitcherStore = InMemorySwitcherStore(),
	errors: ErrorCollector = ErrorCollector(),
	randomValue: Double = 0.5,
	loader: FileSwitcherLoader = StubFileSwitcherLoader(),
	parser: MockFileSwitcherParser = MockFileSwitcherParser()
) throws -> FileSwitcher {
	parser.result = .success(descriptions)
	parser.anomalies = anomalies
	return FileSwitcher(
		loader: loader,
		parser: parser,
		options: try FileSwitcher.Options(
			filters: filters,
			categories: categories,
			store: store,
			onError: { errors.collect($0) }
		),
		randomGenerator: { _ in randomValue }
	)
}

private final class SpyFileSwitcherLoader: FileSwitcherLoader {
	nonisolated(unsafe) private(set) var receivedFilters: [Set<String>] = []

	func load(filters: Set<String>) async throws -> FileSwitcherLoaderResult {
		receivedFilters.append(filters)
		return FileSwitcherLoaderResult(data: Data())
	}
}

@Suite("FileSwitcher")
struct FileSwitcherTests {

	@Suite("Constant states")
	struct ConstantStateTests {

		@Test("generates constant states from parser output")
		func generatesConstantStates() async throws {
			let parser = MockFileSwitcherParser()
			parser.result = .success([
				"UseOnboarding": .constant("enabled"),
				"ProfilePosition": .constant("top")
			])

			let switcher = FileSwitcher(
				loader: StubFileSwitcherLoader(),
				parser: parser,
				options: try FileSwitcher.Options(filters: [], store: InMemorySwitcherStore())
			)

			let states = await switcher.generateState(
				for: [UseOnboarding.self, ProfilePosition.self]
			)

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
			#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
		}

		@Test("falls back to the default on a constant state the feature does not have")
		func fallsBackOnUnknownConstantState() async throws {
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["ProfilePosition": .constant("left")],
				errors: errors
			)

			let states = await switcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] == nil)
			#expect(errors.reported == [.unknownState(feature: "ProfilePosition", state: "left")])
		}
	}

	// MARK: - Randomized states

	@Suite("Randomized states")
	struct RandomizedStateTests {

		@Test("keeps a randomized state on the next launch under the same filters")
		func keepsRandomizedStateUnderSameFilters() async throws {
			let store = InMemorySwitcherStore()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: ["Debug"],
				store: store,
				randomValue: 0.1
			).generateState(for: [UseOnboarding.self])
			let nextLaunch = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: ["Debug"],
				store: store,
				randomValue: 0.9
			)

			let states = await nextLaunch.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
		}

		@Test("maps the same bucket through each filter set's distribution")
		func mapsSameBucketThroughEachFilterSet() async throws {
			let store = InMemorySwitcherStore()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.3, "disabled": 0.7])],
				filters: ["Debug"],
				store: store,
				randomValue: 0.25
			).generateState(for: [UseOnboarding.self])
			let releaseSwitcher = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.2, "disabled": 0.8])],
				filters: ["Release"],
				store: store,
				randomValue: 0.1
			)

			let states = await releaseSwitcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .disabled)
		}

		@Test("draws a bucket when a constant feature becomes randomized")
		func drawsBucketWhenConstantBecomesRandomized() async throws {
			let store = InMemorySwitcherStore()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .constant("enabled")],
				filters: [],
				store: store,
				randomValue: 0.1
			).generateState(for: [UseOnboarding.self])
			let randomizedSwitcher = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: [],
				store: store,
				randomValue: 0.9
			)

			let states = await randomizedSwitcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .disabled)
		}

		@Test("gives back the randomized state after a constant period")
		func givesBackRandomizedStateAfterConstantPeriod() async throws {
			let store = InMemorySwitcherStore()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				store: store,
				randomValue: 0.1
			).generateState(for: [UseOnboarding.self])
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .constant("disabled")],
				store: store,
				randomValue: 0.9
			).generateState(for: [UseOnboarding.self])
			let randomizedAgain = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				store: store,
				randomValue: 0.9
			)

			let states = await randomizedAgain.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
		}

		@Test("falls back to the default on a distribution naming a state the feature does not have")
		func fallsBackOnDistributionWithUnknownState() async throws {
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "maybe": 0.5])],
				errors: errors,
				randomValue: 0.1
			)

			let states = await switcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] == nil)
			#expect(errors.reported == [.unknownState(feature: "UseOnboarding", state: "maybe")])
		}

		@Test("falls back to the default on an invalid distribution", arguments: [
			["top": 0.6, "bottom": 0.6],
			["top": 0.5, "bottom": 0.500001],
			["top": -0.2, "bottom": 0.5],
			["top": .nan]
		])
		func fallsBackOnInvalidDistribution(distribution: [String: Double]) async throws {
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["ProfilePosition": .randomized(distribution)],
				errors: errors
			)

			let states = await switcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] == nil)
			#expect(errors.reported == [.invalidDistribution(feature: "ProfilePosition")])
		}

		@Test("accepts a distribution whose sum rounds above 1")
		func acceptsDistributionRoundingAboveOne() async throws {
			let switcher = try makeFileSwitcher(
				parsing: ["DayTheme": .randomized([
					"monday": 0.06, "tuesday": 0.07, "wednesday": 0.08, "thursday": 0.1,
					"friday": 0.15, "saturday": 0.2, "sunday": 0.34
				])],
				randomValue: 0.99
			)

			let states = await switcher.generateState(for: [DayTheme.self])

			#expect(states["DayTheme"] as? DayTheme.State == .sunday)
		}

		@Test("reports a stored bucket outside 0..<1 and draws a new one")
		func reportsInvalidBucket() async throws {
			let store = InMemorySwitcherStore()
			store.persistBucket(1.5, for: ProfilePosition.self)
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["ProfilePosition": .randomized(["top": 0.2, "middle": 0.3, "bottom": 0.5])],
				store: store,
				errors: errors,
				randomValue: 0.1
			)

			let states = await switcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
			#expect(errors.reported == [.invalidBucket(feature: "ProfilePosition")])
		}
	}

	// MARK: - Unconfigured features

	@Suite("Unconfigured features")
	struct UnconfiguredFeatureTests {

		@Test("resolves no state for a feature absent from the file")
		func resolvesNoStateForAbsentFeature() async throws {
			let switcher = try makeFileSwitcher(
				parsing: [:],
				store: InMemorySwitcherStore(),
				randomValue: 0.1
			)

			let states = await switcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] == nil)
		}

		@Test("gives the default after a load failure to a feature the last successful load left out")
		func givesDefaultToFeatureLeftOutByLastLoad() async throws {
			let store = InMemorySwitcherStore()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .constant("enabled")],
				store: store
			).generateState(for: [UseOnboarding.self])
			_ = try await makeFileSwitcher(
				parsing: [:],
				store: store
			).generateState(for: [UseOnboarding.self])
			let failingSwitcher = try makeFileSwitcher(
				parsing: [:],
				store: store,
				loader: FailingFileSwitcherLoader()
			)

			let states = await failingSwitcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] == nil)
		}

		@Test("removes a left-out feature's state under the active filters only")
		func removesLeftOutStateUnderActiveFiltersOnly() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("enabled", for: UseOnboarding.self, filters: ["Debug"])
			store.persistState("disabled", for: UseOnboarding.self, filters: [])
			let switcher = try makeFileSwitcher(parsing: [:], filters: ["Debug"], store: store)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(store.loadState(for: UseOnboarding.self, filters: ["Debug"]) == nil)
			#expect(store.loadState(for: UseOnboarding.self, filters: []) == "disabled")
		}
	}

	// MARK: - Parser errors

	@Suite("Parser error forwarding")
	struct ParserErrorTests {

		@Test("restores the stored states when the parser cannot read the data")
		func restoresStoredStatesOnUnreadableData() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("enabled", for: UseOnboarding.self, filters: [])
			let parser = MockFileSwitcherParser()
			parser.result = .failure(FileSwitcherParserError.invalidData)

			let switcher = FileSwitcher(
				loader: StubFileSwitcherLoader(),
				parser: parser,
				options: try FileSwitcher.Options(filters: [], store: store, onError: { _ in })
			)

			let states = await switcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
		}

		@Test("reports the anomalies the parser finds")
		func reportsParserAnomalies() async throws {
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["UseOnboarding": .constant("enabled")],
				anomalies: [.unexpectedKey(path: "Relase")],
				errors: errors
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(errors.reported == [.unexpectedKey(path: "Relase")])
		}

		@Test("reports an identifier the parser returns for no registered feature")
		func reportsUnregisteredIdentifier() async throws {
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["DarkMode": .constant("enabled")],
				errors: errors
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(errors.reported == [.unregisteredFeature(identifier: "DarkMode")])
		}
	}

	// MARK: - Load failure recovery

	@Suite("Load failure recovery")
	struct LoadFailureRecoveryTests {

		@Test("recovers from the store when loader fails and recovery is allowed")
		func recoversFromStoreOnLoadFailure() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("enabled", for: UseOnboarding.self, filters: [])
			store.persistState("bottom", for: ProfilePosition.self, filters: [])

			let options = try FileSwitcher.Options(
				filters: [],
				store: store,
				allowLoadFailureRecovery: true,
				onError: { _ in }
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			let states = await switcher.generateState(
				for: [UseOnboarding.self, ProfilePosition.self]
			)

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
			#expect(states["ProfilePosition"] as? ProfilePosition.State == .bottom)
		}

		@Test("reports the load failure with the restored features")
		func reportsLoadFailureWithRestoredFeatures() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("enabled", for: UseOnboarding.self, filters: [])
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				store: store,
				errors: errors,
				loader: FailingFileSwitcherLoader()
			)

			_ = await switcher.generateState(for: [UseOnboarding.self, ProfilePosition.self])

			let reported = try #require(errors.all.first)
			guard case .loadFailed(let error, let restoredFeatures) = reported else {
				Issue.record("Expected a load failure, got \(reported)")
				return
			}
			#expect(error is FailingFileSwitcherLoader.LoadError)
			#expect(restoredFeatures == ["UseOnboarding"])
		}

		@Test("falls back to the default when loader fails and recovery is disabled")
		func fallsBackToDefaultWhenRecoveryDisabled() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("enabled", for: UseOnboarding.self, filters: [])
			let errors = ErrorCollector()
			let options = try FileSwitcher.Options(
				filters: [],
				store: store,
				allowLoadFailureRecovery: false,
				onError: { errors.collect($0) }
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			let states = await switcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] == nil)
			#expect(errors.reported == [.loadFailed(restoredFeatures: [])])
		}

		@Test("leaves the store untouched when the load fails")
		func leavesStoreUntouchedOnLoadFailure() async throws {
			let store = InMemorySwitcherStore()
			let switcher = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				store: store,
				loader: FailingFileSwitcherLoader()
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(store.loadBucket(for: UseOnboarding.self) == nil)
			#expect(store.loadState(for: UseOnboarding.self, filters: []) == nil)
		}

		@Test("returns partial state when some features are stored")
		func returnsPartialStateOnFailure() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("enabled", for: UseOnboarding.self, filters: [])
			// ProfilePosition is NOT stored

			let options = try FileSwitcher.Options(
				filters: [],
				store: store,
				allowLoadFailureRecovery: true,
				onError: { _ in }
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			let states = await switcher.generateState(
				for: [UseOnboarding.self, ProfilePosition.self]
			)

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
			#expect(states["ProfilePosition"] == nil)
		}

		@Test("restores the constant state resolved on the last successful load")
		func restoresConstantStateFromLastLoad() async throws {
			let store = InMemorySwitcherStore()
			_ = try await makeFileSwitcher(
				parsing: ["ProfilePosition": .constant("middle")],
				filters: ["Debug"],
				store: store
			).generateState(for: [ProfilePosition.self])
			let failingSwitcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug"],
				store: store,
				loader: FailingFileSwitcherLoader()
			)

			let states = await failingSwitcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] as? ProfilePosition.State == .middle)
		}

		@Test("restores the randomized state drawn on the last successful load")
		func restoresRandomizedStateFromLastLoad() async throws {
			let store = InMemorySwitcherStore()
			_ = try await makeFileSwitcher(
				parsing: ["ProfilePosition": .randomized(["top": 0.2, "middle": 0.2, "bottom": 0.6])],
				filters: ["Debug"],
				store: store,
				randomValue: 0.9
			).generateState(for: [ProfilePosition.self])
			let failingSwitcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug"],
				store: store,
				loader: FailingFileSwitcherLoader()
			)

			let states = await failingSwitcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] as? ProfilePosition.State == .bottom)
		}

		@Test("restores the state stored under its own filters")
		func restoresStateStoredUnderItsFilters() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("top", for: ProfilePosition.self, filters: [])
			store.persistState("middle", for: ProfilePosition.self, filters: ["Debug"])
			let failingSwitcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug"],
				store: store,
				loader: FailingFileSwitcherLoader()
			)

			let states = await failingSwitcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] as? ProfilePosition.State == .middle)
		}

		@Test("falls back to the default on a stored state the feature no longer has")
		func fallsBackOnUnknownStoredState() async throws {
			let store = InMemorySwitcherStore()
			store.persistState("left", for: ProfilePosition.self, filters: [])
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				store: store,
				errors: errors,
				loader: FailingFileSwitcherLoader()
			)

			let states = await switcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] == nil)
			#expect(errors.reported == [
				.unknownState(feature: "ProfilePosition", state: "left"),
				.loadFailed(restoredFeatures: [])
			])
		}

		@Test("falls back to the default when the store fails to restore a state")
		func fallsBackWhenStoreFailsToRestore() async throws {
			let store = FlakySwitcherStore()
			try store.persistState("enabled", for: UseOnboarding.self, filters: [])
			store.failsReads = true
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				store: store,
				errors: errors,
				loader: FailingFileSwitcherLoader()
			)

			let states = await switcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] == nil)
			#expect(errors.reported == [
				.storeFailed(feature: "UseOnboarding"),
				.loadFailed(restoredFeatures: [])
			])
		}
	}

	// MARK: - Store failures

	@Suite("Store failures")
	struct StoreFailureTests {

		@Test("falls back to the default when the store fails to keep a bucket")
		func fallsBackWhenStoreFailsToKeepBucket() async throws {
			let store = FlakySwitcherStore()
			store.failsReads = true
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: [
					"UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5]),
					"ProfilePosition": .constant("top")
				],
				store: store,
				errors: errors
			)

			let states = await switcher.generateState(for: [UseOnboarding.self, ProfilePosition.self])

			#expect(states["UseOnboarding"] == nil)
			#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
			#expect(errors.reported == [.storeFailed(feature: "UseOnboarding")])
		}

		@Test("keeps a resolved state when the store fails to save it")
		func keepsStateWhenStoreFailsToSaveIt() async throws {
			let store = FlakySwitcherStore()
			store.failsWrites = true
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["ProfilePosition": .constant("top")],
				store: store,
				errors: errors
			)

			let states = await switcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
			#expect(errors.reported == [.storeFailed(feature: "ProfilePosition")])
		}

		@Test("keeps the stored state of a feature whose bucket the store failed to keep")
		func keepsStoredStateWhenBucketFails() async throws {
			let store = FlakySwitcherStore()
			try store.persistState("enabled", for: UseOnboarding.self, filters: [])
			store.failsReads = true
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				store: store
			).generateState(for: [UseOnboarding.self])
			store.failsReads = false

			#expect(try store.loadState(for: UseOnboarding.self, filters: []) == "enabled")
		}

		@Test("reports a store failure to remove the state of a feature left out")
		func reportsStoreFailureToRemoveState() async throws {
			let store = FlakySwitcherStore()
			store.failsWrites = true
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				store: store,
				errors: errors
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(errors.reported == [.storeFailed(feature: "UseOnboarding")])
		}
	}

	// MARK: - Default error handler

	@Suite("Default error handler")
	struct DefaultErrorHandlerTests {

		@Test("tells configuration errors from store and transient load failures", arguments: [
			(FileSwitcherError.loadFailed(FailingFileSwitcherLoader.LoadError.simulatedFailure, restoredFeatures: []), true),
			(.loadFailed(FileSwitcherParserError.invalidData, restoredFeatures: []), true),
			(.loadFailed(FileSwitcherLoaderError.transient(URLError(.notConnectedToInternet)), restoredFeatures: []), false),
			(.unknownState(feature: "ProfilePosition", state: "left"), true),
			(.storeFailed(feature: "UseOnboarding", FlakySwitcherStore.StoreError.simulatedFailure), false),
			(.invalidBucket(feature: "UseOnboarding"), false),
			(.otherFilters(["Release"], .unknownState(feature: "ProfilePosition", state: "left")), true),
			(.otherFilters(["Release"], .invalidBucket(feature: "UseOnboarding")), false),
		])
		func tellsConfigurationErrors(error: FileSwitcherError, isConfigurationError: Bool) {
			#expect(error.isConfigurationError == isConfigurationError)
		}

		#if os(macOS) && DEBUG
		@Test("stops a Debug build on a configuration error")
		func stopsOnConfigurationError() async {
			await #expect(processExitsWith: .failure) {
				let switcher = FileSwitcher(
					loader: FailingFileSwitcherLoader(),
					parser: MockFileSwitcherParser(),
					options: try FileSwitcher.Options(filters: [], store: InMemorySwitcherStore())
				)
				_ = await switcher.generateState(for: [UseOnboarding.self])
			}
		}
		#endif
	}

	// MARK: - Validation under other filters

	#if DEBUG
	@Suite("Validation under other filters")
	struct OtherFiltersValidationTests {

		@Test("reports a value that does not hold under other filters, with those filters")
		func reportsValueUnderOtherFilters() async throws {
			let parser = MockFileSwitcherParser()
			parser.resultsByFilters = [["Release"]: .success(["ProfilePosition": .constant("left")])]
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: ["ProfilePosition": .constant("top")],
				filters: ["Debug"],
				categories: [.exclusive(["Debug", "Release"])],
				errors: errors,
				parser: parser
			)

			_ = await switcher.generateState(for: [ProfilePosition.self])

			#expect(errors.reported == [
				.otherFilters(["Release"], .unknownState(feature: "ProfilePosition", state: "left"))
			])
		}

		@Test("reports the parser's anomalies under other filters, with those filters")
		func reportsParserAnomaliesUnderOtherFilters() async throws {
			let errors = ErrorCollector()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				anomalies: [.unexpectedKey(path: "Relase")],
				filters: ["Debug"],
				categories: [.exclusive(["Debug", "Release"])],
				errors: errors
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(errors.reported == [
				.unexpectedKey(path: "Relase"),
				.otherFilters(["Release"], .unexpectedKey(path: "Relase"))
			])
		}

		@Test("reads each choice of the categories the active filters use, and no other")
		func readsChoicesOfUsedCategories() async throws {
			let parser = MockFileSwitcherParser()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug", "iOS"],
				categories: [.exclusive(["Debug", "Release"]), .exclusive(["iOS", "macOS"]), .exclusive(["Beta"])],
				parser: parser
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(parser.receivedFilters == [
				["Debug", "iOS"], ["Debug", "macOS"], ["Release", "iOS"], ["Release", "macOS"]
			])
		}

		@Test("reads the active filters only without categories")
		func readsActiveFiltersOnlyWithoutCategories() async throws {
			let parser = MockFileSwitcherParser()
			let switcher = try makeFileSwitcher(parsing: [:], filters: ["Debug"], parser: parser)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(parser.receivedFilters == [["Debug"]])
		}

		@Test("reads the loaded data under other filters without loading again")
		func readsLoadedDataUnderOtherFilters() async throws {
			let loader = SpyFileSwitcherLoader()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug"],
				categories: [.exclusive(["Debug", "Release"])],
				loader: loader
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(loader.receivedFilters == [["Debug"]])
		}

		@Test("keeps the active choice of a category whose filter chose the file")
		func keepsCategoryOfSelectingFilter() async throws {
			let parser = MockFileSwitcherParser()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug", "iOS"],
				categories: [.exclusive(["Debug", "Release"]), .exclusive(["iOS", "macOS"])],
				loader: StubFileSwitcherLoader(selectingFilters: ["iOS"]),
				parser: parser
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(parser.receivedFilters == [["Debug", "iOS"], ["Release", "iOS"]])
		}

		@Test("resolves nothing under other filters")
		func resolvesNothingUnderOtherFilters() async throws {
			let parser = MockFileSwitcherParser()
			parser.resultsByFilters = [["Release"]: .success(["UseOnboarding": .randomized(["enabled": 1])])]
			let store = InMemorySwitcherStore()
			let switcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug"],
				categories: [.exclusive(["Debug", "Release"])],
				store: store,
				parser: parser
			)

			_ = await switcher.generateState(for: [UseOnboarding.self])

			#expect(store.loadBucket(for: UseOnboarding.self) == nil)
			#expect(store.loadState(for: UseOnboarding.self, filters: ["Release"]) == nil)
		}
	}
	#endif
}
