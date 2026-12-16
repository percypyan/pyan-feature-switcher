//
//  RandomSwitcherTests.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Testing
@testable import PyanFeatureSwitcher

@Suite("RandomSwitcher")
struct RandomSwitcherTests {

	// MARK: - Probability distribution

	@Test("selects first state when random is below its probability")
	func selectsFirstState() async throws {
		// BooleanState.allCases = [.enabled, .disabled]
		// With equal 0.5/0.5 split, random < 0.5 should select .enabled
		let switcher = RandomSwitcher(randomGenerator: { _ in 0.1 })
			.probabilities(for: UseOnboarding.self, [.enabled: 0.5, .disabled: 0.5])

		let states = switcher.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] as? BooleanState == .enabled)
	}

	@Test("selects second state when random exceeds first probability")
	func selectsSecondState() async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in 0.6 })
			.probabilities(for: UseOnboarding.self, [.enabled: 0.5, .disabled: 0.5])

		let states = switcher.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] as? BooleanState == .disabled)
	}

	@Test("selects top state for low random value")
	func selectsTopState() async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in 0.0 })
			.probabilities(
				for: ProfilePosition.self,
				[.top: 0.33, .middle: 0.34, .bottom: 0.33]
			)

		let states = switcher.generateState(for: [ProfilePosition.self])

		#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
	}

	@Test("selects middle state for mid random value")
	func selectsMiddleState() async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in 0.4 })
			.probabilities(
				for: ProfilePosition.self,
				[.top: 0.33, .middle: 0.34, .bottom: 0.33]
			)

		let states = switcher.generateState(for: [ProfilePosition.self])

		#expect(states["ProfilePosition"] as? ProfilePosition.State == .middle)
	}

	@Test("selects bottom state for high random value")
	func selectsBottomState() async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in 0.8 })
			.probabilities(
				for: ProfilePosition.self,
				[.top: 0.33, .middle: 0.34, .bottom: 0.33]
			)

		let states = switcher.generateState(for: [ProfilePosition.self])

		#expect(states["ProfilePosition"] as? ProfilePosition.State == .bottom)
	}

	// MARK: - Default probabilities

	@Test("shares the range equally when no probabilities are configured", arguments: [
		(0.49, BooleanState.enabled),
		(0.51, .disabled)
	])
	func sharesRangeEquallyWithoutProbabilities(bucket: Double, expected: BooleanState) async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in bucket })

		let states = switcher.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] as? BooleanState == expected)
	}

	// MARK: - Partial definition

	@Test("state without defined probability shares equally what remains", arguments: [
		(0.19, ProfilePosition.State.top),
		(0.21, .middle),
		(0.59, .middle),
		(0.61, .bottom)
	])
	func definedWithoutProbabilityShareEquallyRemains(
		generated: Double,
		expected: ProfilePosition.State
	) async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in generated })
			.probabilities(
				for: ProfilePosition.self,
				[.top: 0.20]
			)

		let states = switcher.generateState(for: [ProfilePosition.self])

		#expect(states["ProfilePosition"] as? ProfilePosition.State == expected)
	}

	@Test("resolves the rest of a distribution summing below 1 to the default state")
	func resolvesRestToDefaultState() async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in 0.7 })
			.probabilities(for: HomeLayout.self, [.grid: 0.2, .list: 0.2, .carousel: 0.2])

		let states = switcher.generateState(for: [HomeLayout.self])

		#expect(states["HomeLayout"] as? HomeLayout.State == .list)
	}

	@Test("accepts probabilities whose sum rounds above 1")
	func acceptsProbabilitiesRoundingAboveOne() async throws {
		let switcher = RandomSwitcher(randomGenerator: { _ in 0.99 })
			.probabilities(for: DayTheme.self, [
				.monday: 0.06, .tuesday: 0.07, .wednesday: 0.08, .thursday: 0.1,
				.friday: 0.15, .saturday: 0.2, .sunday: 0.34
			])

		let states = switcher.generateState(for: [DayTheme.self])

		#expect(states["DayTheme"] as? DayTheme.State == .sunday)
	}

	// MARK: - Bucket

	@Test("keeps a randomized state on the next launch under the same distribution")
	func keepsStateUnderSameDistribution() async throws {
		let store = InMemorySwitcherStore()
		_ = RandomSwitcher(store: store, randomGenerator: { _ in 0.1 })
			.probabilities(for: UseOnboarding.self, [.enabled: 0.5, .disabled: 0.5])
			.generateState(for: [UseOnboarding.self])
		let nextLaunch = RandomSwitcher(store: store, randomGenerator: { _ in 0.9 })
			.probabilities(for: UseOnboarding.self, [.enabled: 0.5, .disabled: 0.5])

		let states = nextLaunch.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] as? BooleanState == .enabled)
	}

	@Test("raising a share moves in only the users between the old and the new boundary", arguments: [
		(0.2, 0.25, BooleanState.disabled),
		(0.3, 0.25, .enabled),
		(0.3, 0.35, .disabled)
	])
	func raisingShareMovesUsersBetweenBoundaries(
		enabledShare: Double,
		bucket: Double,
		expected: BooleanState
	) async throws {
		let store = InMemorySwitcherStore()
		_ = RandomSwitcher(store: store, randomGenerator: { _ in bucket })
			.probabilities(for: UseOnboarding.self, [.enabled: 0.2, .disabled: 0.8])
			.generateState(for: [UseOnboarding.self])
		let nextLaunch = RandomSwitcher(store: store, randomGenerator: { _ in 0.99 })
			.probabilities(for: UseOnboarding.self, [.enabled: enabledShare, .disabled: 1 - enabledShare])

		let states = nextLaunch.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] as? BooleanState == expected)
	}

	@Test("growing an end case from the middle reservoir keeps the other end's users", arguments: [
		([ProfilePosition.State.top: 0.3, .middle: 0.5, .bottom: 0.2], 0.81, ProfilePosition.State.bottom),
		([.top: 0.2, .middle: 0.5, .bottom: 0.3], 0.19, .top)
	])
	func growingEndFromMiddleReservoirKeepsOtherEnd(
		grownDistribution: [ProfilePosition.State: Double],
		bucket: Double,
		expected: ProfilePosition.State
	) async throws {
		let store = InMemorySwitcherStore()
		_ = RandomSwitcher(store: store, randomGenerator: { _ in bucket })
			.probabilities(for: ProfilePosition.self, [.top: 0.2, .middle: 0.6, .bottom: 0.2])
			.generateState(for: [ProfilePosition.self])
		let nextLaunch = RandomSwitcher(store: store, randomGenerator: { _ in 0.5 })
			.probabilities(for: ProfilePosition.self, grownDistribution)

		let states = nextLaunch.generateState(for: [ProfilePosition.self])

		#expect(states["ProfilePosition"] as? ProfilePosition.State == expected)
	}

	@Test("draws a bucket per feature")
	func drawsBucketPerFeature() async throws {
		let store = InMemorySwitcherStore()
		_ = RandomSwitcher(store: store, randomGenerator: { _ in 0.9 })
			.generateState(for: [UseOnboarding.self])
		let nextLaunch = RandomSwitcher(store: store, randomGenerator: { _ in 0.0 })

		let states = nextLaunch.generateState(for: [UseOnboarding.self, ProfilePosition.self])

		#expect(states["UseOnboarding"] as? BooleanState == .disabled)
		#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
	}

	@Test("ignores a state stored for the feature")
	func ignoresStoredState() async throws {
		let store = InMemorySwitcherStore()
		store.persistState("middle", for: ProfilePosition.self, filters: [])
		let switcher = RandomSwitcher(store: store, randomGenerator: { _ in 0.0 })
			.probabilities(for: ProfilePosition.self, [.top: 0.5, .bottom: 0.5])

		let states = switcher.generateState(for: [ProfilePosition.self])

		#expect(states["ProfilePosition"] as? ProfilePosition.State == .top)
	}

	@Test("replaces a stored bucket outside 0..<1 with a new draw", arguments: [1.0, 1.5, -0.1, .nan])
	func replacesBucketOutOfRange(storedBucket: Double) async throws {
		let store = InMemorySwitcherStore()
		store.persistBucket(storedBucket, for: ProfilePosition.self)
		let switcher = RandomSwitcher(store: store, randomGenerator: { _ in 0.5 })

		let states = switcher.generateState(for: [ProfilePosition.self])

		#expect(states["ProfilePosition"] as? ProfilePosition.State == .middle)
		#expect(store.loadBucket(for: ProfilePosition.self) == 0.5)
	}

	// MARK: - Store failures

	@Test("resolves no state when the store fails to read the bucket")
	func resolvesNoStateWhenBucketReadFails() async throws {
		let store = FlakySwitcherStore()
		store.failsReads = true
		let switcher = RandomSwitcher(store: store, randomGenerator: { _ in 0.1 })

		let states = switcher.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] == nil)
	}

	@Test("keeps the stored bucket when a read fails")
	func keepsStoredBucketWhenReadFails() async throws {
		let store = FlakySwitcherStore()
		_ = RandomSwitcher(store: store, randomGenerator: { _ in 0.9 })
			.generateState(for: [UseOnboarding.self])
		store.failsReads = true
		_ = RandomSwitcher(store: store, randomGenerator: { _ in 0.1 })
			.generateState(for: [UseOnboarding.self])
		store.failsReads = false
		let nextLaunch = RandomSwitcher(store: store, randomGenerator: { _ in 0.1 })

		let states = nextLaunch.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] as? BooleanState == .disabled)
	}

	@Test("resolves no state when the store fails to keep a new bucket")
	func resolvesNoStateWhenBucketWriteFails() async throws {
		let store = FlakySwitcherStore()
		store.failsWrites = true
		let switcher = RandomSwitcher(store: store, randomGenerator: { _ in 0.1 })

		let states = switcher.generateState(for: [UseOnboarding.self])

		#expect(states["UseOnboarding"] == nil)
	}
}
