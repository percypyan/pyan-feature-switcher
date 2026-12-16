//
//  FeatureManager.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation
import Synchronization
import Logging

/// The central entry point for resolving feature states.
///
/// `FeatureManager` holds a set of registered features, delegates
/// state resolution to a ``FeatureSwitcher``, and caches the results
/// for the lifetime of the manager.
///
/// ```swift
/// let manager = FeatureManager(switcher: mySwitcher)
///     .register(DarkMode.self)
///     .register(OnboardingFlow.self)
///
/// await manager.bootstrap()
///
/// if manager.isEnabled(DarkMode.self) {
///     // apply dark theme
/// }
/// ```
///
/// > Important: Call ``bootstrap()`` exactly once, after registering every
/// feature and before querying state.
/// Requesting a feature state before bootstrap will cause a `precondition`
/// failure in every build, Release included. The call order does not change
/// from one launch to the next, so a Debug or QA run catches it.
@Observable
public final class FeatureManager: Sendable {
	/// The state resolved for each registered feature, `nil` for one the switcher left out.
	@ObservationIgnored
	nonisolated(unsafe) private var states: [ObjectIdentifier: (any FeatureState)?]? = nil

	@ObservationIgnored
	nonisolated(unsafe) internal private(set) var features: [any Feature.Type] = []

	/// The switcher responsible for resolving each registered feature's state during ``bootstrap()``.
	internal let switcher: FeatureSwitcher

	@ObservationIgnored
	@MainActor private var hasStartedBootstrap = false

	/// Indicates whether this manager is ready to use.
	@MainActor public private(set) var isReady: Bool = false
	/// Mirrors ``isReady`` so it can be read safely and quickly from outside the main thread.
	/// The duplication ensures both observability and fast thread-safety; the cost is worth it.
	private let __isReady: Atomic<Bool> = .init(false)

	/// Creates a manager that will use the given switcher to resolve feature states.
	/// - Parameter switcher: The ``FeatureSwitcher`` responsible for generating states.
	public init(switcher: FeatureSwitcher) {
		self.switcher = switcher
	}

	/// Resolves and caches the state of every registered feature.
	///
	/// Never fails: a feature the switcher leaves out takes its state's default.
	/// Must be called exactly once. Calling it again, even before the first call returns,
	/// triggers an assertion failure and does nothing.
	/// - Returns: `self`, for chaining.
	@discardableResult
	@MainActor
	public func bootstrap() async -> Self {
		guard !hasStartedBootstrap else {
			assertionFailure("FeatureManager bootstrap has already started")
			return self
		}
		hasStartedBootstrap = true
		complete(with: await switcher.generateState(for: features))
		return self
	}

	/// Registers a feature type so its state will be resolved during ``bootstrap()``.
	///
	/// Registering once bootstrap has started triggers an assertion failure and does nothing.
	/// - Parameter type: The ``Feature`` type to register.
	/// - Returns: `self`, for chaining.
	@discardableResult
	@MainActor
	public func register<F: Feature>(_ type: F.Type) -> Self {
		guard !hasStartedBootstrap else {
			assertionFailure("FeatureManager bootstrap has already started")
			return self
		}
		assert(
			!features.contains(where: { $0.identifier == F.identifier }),
			"Feature \(F.identifier) has already been registered"
		)
		features.append(type)
		return self
	}

	/// Returns the resolved state of the given feature, or its state's default if the switcher resolved none.
	/// - Parameter feature: The ``Feature`` type to query.
	/// - Returns: The resolved state, or the default one.
	public func state<F: Feature>(of feature: F.Type) -> F.State {
		precondition(__isReady.load(ordering: .acquiring), "FeatureManager has not been bootstrapped")
		guard let state = states?[ObjectIdentifier(feature)] else {
			assertionFailure("Feature \(F.identifier) has not been registered")
			return .default
		}
		return state as? F.State ?? .default
	}

	/// Convenience for boolean features: returns `true` when the state is ``BooleanState/enabled``.
	/// - Parameter featureType: A ``Feature`` whose state type is ``BooleanState``.
	public func isEnabled<F: Feature>(_ featureType: F.Type) -> Bool where F.State == BooleanState {
		return state(of: featureType) == .enabled
	}
}

extension FeatureManager {
	/// Lightweight log metadata containing each registered feature and its current state identifier.
	///
	/// Each entry maps a feature's ``Feature/identifier`` to the resolved state's
	/// ``FeatureState/identifier``, `"<none>"` when the switcher resolved no state for it,
	/// or `"<unknown>"` when the manager has not yet been bootstrapped.
	///
	/// > Info: Logging those metadata in a background thread at the same time the manager is being
	/// bootstrapped on the main thread is undefined behavior.
	public var logMetadata: Logger.Metadata {
		var metaFeatures: Logger.Metadata = [:]
		for feature in features {
			metaFeatures[feature.identifier] = .string(stateDescription(of: feature))
		}
		return metaFeatures
	}

	/// Comprehensive log metadata describing the full state of this manager.
	///
	/// Unlike ``logMetadata``, which only lists feature states, this property
	/// includes additional diagnostic information:
	/// - `isReady` – Whether ``bootstrap()`` has been called.
	/// - `switcher` – The concrete switcher type and its own ``FeatureSwitcher/logMetadata``.
	/// - `features` – Each registered feature's ``Feature/identifier`` mapped to
	///   its resolved ``FeatureState/identifier``, `"<none>"` when the switcher resolved
	///   no state for it, or `"<unknown>"` before bootstrapping.
	///
	/// > Info: Logging those metadata in a background thread at the same time the manager is being
	/// bootstrapped on the main thread is undefined behavior.
	public var logCompleteMetadata: Logger.Metadata {
		var metadata: Logger.Metadata = [
			"isReady": __isReady.load(ordering: .acquiring) ? "true" : "false"
		]

		metadata["switcher"] = .dictionary([
			"type": .string(String(describing: type(of: switcher)))
		].merging(switcher.logMetadata, uniquingKeysWith: { $1 }))

		metadata["features"] = .dictionary(logMetadata)

		return metadata
	}

	private func stateDescription(of feature: any Feature.Type) -> String {
		guard __isReady.load(ordering: .acquiring), let states else {
			return "<unknown>"
		}
		guard let state = states[ObjectIdentifier(feature)] ?? nil else {
			return "<none>"
		}
		return state.identifier
	}
}

extension FeatureManager {
	@MainActor
	internal func synchronousBootstrap() {
		guard !hasStartedBootstrap else {
			assertionFailure("FeatureManager bootstrap has already started")
			return
		}
		guard let switcher = switcher as? ConstantSwitcher else {
			assertionFailure("Unexpected switcher type for synchronous bootstrap")
			return
		}
		hasStartedBootstrap = true
		complete(with: switcher.generateState(for: features))
	}

	@MainActor
	private func complete(with resolvedStates: [String: any FeatureState]) {
		var states: [ObjectIdentifier: (any FeatureState)?] = [:]
		for feature in features {
			states.updateValue(resolvedStates[feature.identifier], forKey: ObjectIdentifier(feature))
		}
		self.states = states
		isReady = true
		__isReady.store(true, ordering: .releasing)
	}
}
