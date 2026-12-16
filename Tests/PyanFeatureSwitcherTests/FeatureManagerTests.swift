//
//  FeatureManagerTests.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Testing
import PyanFeatureSwitcher

@Suite("FeatureManager")
struct FeatureManagerTests {

	// MARK: - Registration & bootstrap

	@Test("bootstrap passes registered features to switcher")
	func bootstrapPassesFeatures() async throws {
		let spy = SpyFeatureSwitcher()
		let manager = await FeatureManager(switcher: spy)
			.register(UseOnboarding.self)
			.register(ProfilePosition.self)

		await manager.bootstrap()

		#expect(spy.receivedIdentifiers == ["UseOnboarding", "ProfilePosition"])
	}

	// MARK: - State retrieval

	@Test("state(of:) returns matching state after bootstrap")
	func stateReturnsValue() async throws {
		let manager = await FeatureManager(
			switcher: ConstantSwitcher()
				.constant(UseOnboarding.self, enabled: true)
				.constant(ProfilePosition.self, state: .middle)
		)
		.register(UseOnboarding.self)
		.register(ProfilePosition.self)

		await manager.bootstrap()

		#expect(manager.state(of: UseOnboarding.self) == .enabled)
		#expect(manager.state(of: ProfilePosition.self) == .middle)
	}

	@Test("state(of:) returns the state resolved for a feature with its own identifier")
	func stateReturnsValueForCustomIdentifier() async throws {
		let manager = await FeatureManager(
			switcher: ConstantSwitcher().constant(DottedIdentifierFeature.self, enabled: true)
		)
		.register(DottedIdentifierFeature.self)

		await manager.bootstrap()

		#expect(manager.isEnabled(DottedIdentifierFeature.self))
	}

	// MARK: - Misuse

	// Exit tests are unavailable on the other Apple platforms.
	#if os(macOS)
	@Test("traps when bootstrap is called again while the first call is pending")
	func trapsOnBootstrapDuringBootstrap() async {
		await #expect(processExitsWith: .failure) {
			let manager = await FeatureManager(switcher: SuspendingSwitcher()).register(UseOnboarding.self)
			async let first: FeatureManager = manager.bootstrap()
			await Task.yield()
			await manager.bootstrap()
			_ = await first
		}
	}

	@Test("traps when a feature is registered once bootstrap has started")
	func trapsOnRegisterAfterBootstrap() async {
		await #expect(processExitsWith: .failure) {
			let manager = await FeatureManager(switcher: ConstantSwitcher()).bootstrap()
			await manager.register(UseOnboarding.self)
		}
	}

	@Test("traps when a feature identifier is registered twice")
	func trapsOnDuplicateRegistration() async {
		await #expect(processExitsWith: .failure) {
			await FeatureManager(switcher: ConstantSwitcher())
				.register(UseOnboarding.self)
				.register(UseOnboarding.self)
		}
	}
	#endif

	// MARK: - isEnabled

	@Test("isEnabled returns true when state is enabled")
	func isEnabledTrue() async throws {
		let manager = await FeatureManager(
			switcher: ConstantSwitcher()
				.constant(UseOnboarding.self, enabled: true)
		)
		.register(UseOnboarding.self)

		await manager.bootstrap()

		#expect(manager.isEnabled(UseOnboarding.self))
	}

	@Test("isEnabled returns false when state is disabled")
	func isEnabledFalse() async throws {
		let manager = await FeatureManager(
			switcher: ConstantSwitcher()
				.constant(UseOnboarding.self, enabled: false)
		)
		.register(UseOnboarding.self)

		await manager.bootstrap()

		#expect(!manager.isEnabled(UseOnboarding.self))
	}

	@Test("isEnabled returns false when feature has no state")
	func isEnabledFalseWhenMissing() async throws {
		let manager = await FeatureManager(
			switcher: ConstantSwitcher()
		)
		.register(UseOnboarding.self)

		await manager.bootstrap()

		#expect(!manager.isEnabled(UseOnboarding.self))
	}

	@Test("Generation of logMetadata")
	func metadataShouldReturnInfoAboutManagerState() async throws {
		let manager = FeatureManager(
			switcher: ConstantSwitcher()
				.constant(ProfilePosition.self, state: .top)
		)

		#expect(manager.logMetadata == [:])

		await manager
			.register(UseOnboarding.self)
			.register(ProfilePosition.self)

		#expect(manager.logMetadata == [
			"UseOnboarding": "<unknown>",
			"ProfilePosition": "<unknown>"
		])

		await manager.bootstrap()

		#expect(manager.logMetadata == [
			"UseOnboarding": "<none>",
			"ProfilePosition": "top"
		])
	}

	@Test("Generation of logCompleteMetadata")
	func completeMetadataShouldReturnInfoAboutManagerState() async throws {
		let manager = FeatureManager(
			switcher: ConstantSwitcher()
				.constant(ProfilePosition.self, state: .top)
		)

		#expect(manager.logCompleteMetadata == [
			"isReady": "false",
			"switcher": ["type": "ConstantSwitcher"],
			"features": [:]
		])

		await manager
			.register(UseOnboarding.self)
			.register(ProfilePosition.self)

		#expect(manager.logCompleteMetadata == [
			"isReady": "false",
			"switcher": ["type": "ConstantSwitcher"],
			"features": [
				"UseOnboarding": "<unknown>",
				"ProfilePosition": "<unknown>"
			]
		])

		await manager.bootstrap()

		#expect(manager.logCompleteMetadata == [
			"isReady": "true",
			"switcher": ["type": "ConstantSwitcher"],
			"features": [
				"UseOnboarding": "<none>",
				"ProfilePosition": "top"
			]
		])

		let switcher = RandomSwitcher()
		let manager2 = FeatureManager(switcher: switcher)
		#expect({
			if
				case .dictionary(let dict) = manager2.logCompleteMetadata["switcher"],
				case .string(let type) = dict["type"]
			{
				return type == "RandomSwitcher"
			}
			return false
		}())
	}
}

#if os(macOS)
/// Keeps bootstrap pending long enough for a second call to overlap it.
private struct SuspendingSwitcher: FeatureSwitcher {
	func generateState(for features: [any Feature.Type]) async -> [String: any FeatureState] {
		try? await Task.sleep(for: .seconds(1))
		return [:]
	}
}
#endif
