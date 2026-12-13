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
	filters: Set<String> = [],
	cache: SwitcherCache,
	randomValue: Double = 0.5,
	loader: FileSwitcherLoader = StubFileSwitcherLoader()
) throws -> FileSwitcher {
	let parser = MockFileSwitcherParser()
	parser.result = .success(descriptions)
	return FileSwitcher(
		loader: loader,
		parser: parser,
		options: try FileSwitcher.Options(filters: filters, cache: cache),
		randomGenerator: { _ in randomValue }
	)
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
				parser: parser
			)

			let states = try await switcher.generateState(
				for: [UseOnboarding.self, ProfilePosition.self]
			)

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
			#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
		}
	}

	// MARK: - Randomized states

	@Suite("Randomized states")
	struct RandomizedStateTests {

		@Test("generates randomized states from parser output")
		func generatesRandomizedStates() async throws {
			let parser = MockFileSwitcherParser()
			parser.result = .success([
				"UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5]),
				"ProfilePosition": .randomized(["top": 0.2, "middle": 0.2, "bottom": 0.6])
			])

			let switcher = FileSwitcher(
				loader: StubFileSwitcherLoader(),
				parser: parser
			)

			let states = try await switcher.generateState(
				for: [UseOnboarding.self, ProfilePosition.self]
			)

			#expect(states["UseOnboarding"] is BooleanState)
			#expect(states["ProfilePosition"] is ProfilePosition.State)
		}

		@Test("keeps a randomized state on the next launch under the same filters")
		func keepsRandomizedStateUnderSameFilters() async throws {
			let cache = InMemorySwitcherCache()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: ["Debug"],
				cache: cache,
				randomValue: 0.1
			).generateState(for: [UseOnboarding.self])
			let nextLaunch = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: ["Debug"],
				cache: cache,
				randomValue: 0.9
			)

			let states = try await nextLaunch.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
		}

		@Test("draws a randomized state again under another filter set")
		func drawsRandomizedStateAgainUnderOtherFilters() async throws {
			let cache = InMemorySwitcherCache()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: ["Debug"],
				cache: cache,
				randomValue: 0.1
			).generateState(for: [UseOnboarding.self])
			let releaseSwitcher = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: ["Release"],
				cache: cache,
				randomValue: 0.9
			)

			let states = try await releaseSwitcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .disabled)
		}

		@Test("draws a fresh state when a constant feature becomes randomized")
		func drawsFreshStateWhenConstantBecomesRandomized() async throws {
			let cache = InMemorySwitcherCache()
			_ = try await makeFileSwitcher(
				parsing: ["UseOnboarding": .constant("enabled")],
				filters: [],
				cache: cache
			).generateState(for: [UseOnboarding.self])
			let randomizedSwitcher = try makeFileSwitcher(
				parsing: ["UseOnboarding": .randomized(["enabled": 0.5, "disabled": 0.5])],
				filters: [],
				cache: cache,
				randomValue: 0.9
			)

			let states = try await randomizedSwitcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] as? BooleanState == .disabled)
		}
	}

	// MARK: - Unconfigured features

	@Suite("Unconfigured features")
	struct UnconfiguredFeatureTests {

		@Test("resolves no state for a feature absent from the file")
		func resolvesNoStateForAbsentFeature() async throws {
			let switcher = try makeFileSwitcher(
				parsing: [:],
				cache: InMemorySwitcherCache(),
				randomValue: 0.1
			)

			let states = try await switcher.generateState(for: [UseOnboarding.self])

			#expect(states["UseOnboarding"] == nil)
		}
	}

	// MARK: - Parser errors

	@Suite("Parser error forwarding")
	struct ParserErrorTests {

		@Test("throws parser error when parser fails")
		func throwsParserError() async throws {
			let parser = MockFileSwitcherParser()
			parser.result = .failure(FileSwitcherParserError.unexpectedKeyPath(path: "test"))

			let switcher = FileSwitcher(
				loader: StubFileSwitcherLoader(),
				parser: parser
			)

			await #expect(throws: FileSwitcherParserError.self) {
				_ = try await switcher.generateState(
					for: [UseOnboarding.self, ProfilePosition.self]
				)
			}
		}
	}

	// MARK: - Load failure recovery

	@Suite("Load failure recovery")
	struct LoadFailureRecoveryTests {

		@Test("recovers from cache when loader fails and recovery is allowed")
		func recoversFromCacheOnLoadFailure() async throws {
			let cache = InMemorySwitcherCache()
			cache.persist(BooleanState.enabled, key: UseOnboarding.self)
			cache.persist(ProfilePosition.State.bottom, key: ProfilePosition.self)

			let options = try FileSwitcher.Options(
				filters: [],
				cache: cache,
				allowLoadFailureRecovery: true
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			let states = try await switcher.generateState(
				for: [UseOnboarding.self, ProfilePosition.self]
			)

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
			#expect(states["ProfilePosition"] as? ProfilePosition.State == .bottom)
		}

		@Test("throws when loader fails and recovery is disabled")
		func throwsWhenRecoveryDisabled() async throws {
			let options = try FileSwitcher.Options(
				filters: [],
				cache: InMemorySwitcherCache(),
				allowLoadFailureRecovery: false
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			await #expect(throws: FailingFileSwitcherLoader.LoadError.self) {
				_ = try await switcher.generateState(
					for: [UseOnboarding.self]
				)
			}
		}

		@Test("throws when loader fails, recovery is allowed, but cache is empty")
		func throwsWhenRecoveryAllowedButCacheEmpty() async throws {
			let options = try FileSwitcher.Options(
				filters: [],
				cache: InMemorySwitcherCache(),
				allowLoadFailureRecovery: true
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			await #expect(throws: FailingFileSwitcherLoader.LoadError.self) {
				_ = try await switcher.generateState(
					for: [UseOnboarding.self]
				)
			}
		}

		@Test("succeeds when loader fails, recovery is allowed, and features list is empty")
		func succeedsWhenRecoveryAllowedAndNoFeatures() async throws {
			let options = try FileSwitcher.Options(
				filters: [],
				cache: InMemorySwitcherCache(),
				allowLoadFailureRecovery: true
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			let states = try await switcher.generateState(for: [])

			#expect(states.isEmpty)
		}

		@Test("returns partial cache when some features are cached")
		func returnsPartialCacheOnFailure() async throws {
			let cache = InMemorySwitcherCache()
			cache.persist(BooleanState.enabled, key: UseOnboarding.self)
			// ProfilePosition is NOT cached

			let options = try FileSwitcher.Options(
				filters: [],
				cache: cache,
				allowLoadFailureRecovery: true
			)

			let switcher = FileSwitcher(
				loader: FailingFileSwitcherLoader(),
				parser: MockFileSwitcherParser(),
				options: options
			)

			let states = try await switcher.generateState(
				for: [UseOnboarding.self, ProfilePosition.self]
			)

			#expect(states["UseOnboarding"] as? BooleanState == .enabled)
			#expect(states["ProfilePosition"] == nil)
		}

		@Test("restores the constant state resolved on the last successful load")
		func restoresConstantStateFromLastLoad() async throws {
			let cache = InMemorySwitcherCache()
			_ = try await makeFileSwitcher(
				parsing: ["ProfilePosition": .constant("middle")],
				filters: ["Debug"],
				cache: cache
			).generateState(for: [ProfilePosition.self])
			let failingSwitcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug"],
				cache: cache,
				loader: FailingFileSwitcherLoader()
			)

			let states = try await failingSwitcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] as? ProfilePosition.State == .middle)
		}

		@Test("restores the randomized state drawn on the last successful load")
		func restoresRandomizedStateFromLastLoad() async throws {
			let cache = InMemorySwitcherCache()
			_ = try await makeFileSwitcher(
				parsing: ["ProfilePosition": .randomized(["top": 0.2, "middle": 0.2, "bottom": 0.6])],
				filters: ["Debug"],
				cache: cache,
				randomValue: 0.9
			).generateState(for: [ProfilePosition.self])
			let failingSwitcher = try makeFileSwitcher(
				parsing: [:],
				filters: ["Debug"],
				cache: cache,
				loader: FailingFileSwitcherLoader()
			)

			let states = try await failingSwitcher.generateState(for: [ProfilePosition.self])

			#expect(states["ProfilePosition"] as? ProfilePosition.State == .bottom)
		}
	}

}
