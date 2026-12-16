//
//  RandomSwitcher.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation
import Synchronization
import Logging

/// A switcher that assigns feature states randomly based on
/// configurable probabilities.
///
/// ```swift
/// let switcher = RandomSwitcher()
///     .probabilities(for: OnboardingFlow.self, [
///         .classic: 0.5,
///         .redesigned: 0.3,
///         .experimental: 0.2
///     ])
/// ```
///
/// States without explicit probabilities share the remaining
/// probability equally. When every state has one and they sum below
/// `1.0`, the rest resolves to the state's ``FeatureState/default``.
///
/// The first time a feature resolves, the switcher draws its **bucket**:
/// a number in `0..<1`, persisted in the ``SwitcherStore`` and never
/// drawn again. Every launch maps that bucket through the current
/// distribution, whose states take contiguous intervals laid end to end
/// in the case order of the feature's `State`. A user keeps their state
/// while the distribution holds, and changing a share only moves the
/// users whose bucket falls between the old and the new boundary.
///
/// Because the interval order is the case order:
/// - A transfer between two adjacent cases only moves the users at their
///   shared boundary; any other transfer shifts the cases in between.
///   Place the reservoir case, the one others take their share from,
///   next to the cases expected to grow: with three cases, in the middle.
///   With more, only the reservoir's two neighbours grow without shifting
///   others.
/// - Reordering cases moves users: append new cases at the end of the enum.
/// - Configure every state explicitly: otherwise adding a case changes the
///   share of the unconfigured ones, and moves their users.
///
/// A stored bucket outside `0..<1` is drawn again. When the store fails
/// to read or write a feature's bucket, the feature takes its default
/// state for the launch, and its stored bucket stays as it was.
public final class RandomSwitcher: FeatureSwitcher {
	/// How far above `1` a sum of probabilities may round.
	private static let probabilitySumTolerance = 1e-9

	private let store: SwitcherStore
	private let randomGenerator: @Sendable (Range<Double>) -> Double

	private let probabilitiesConfiguration = Mutex<[String: [String: Double]]>([:])

	/// Creates a random switcher.
	/// - Parameter store: The store that keeps each feature's bucket.
	///   Defaults to ``UserDefaultsSwitcherStore`` on Apple platforms.
	#if canImport(Darwin)
	public init(store: SwitcherStore = UserDefaultsSwitcherStore()) {
		self.store = store
		self.randomGenerator = Double.random
	}
	#else
	public init(store: SwitcherStore) {
		self.store = store
		self.randomGenerator = Double.random
	}
	#endif

	internal init(
		store: SwitcherStore = InMemorySwitcherStore(),
		randomGenerator: @escaping @Sendable (Range<Double>) -> Double
	) {
		self.store = store
		self.randomGenerator = randomGenerator
	}

	/// Configures the probability distribution for a feature's states.
	///
	/// Any remaining probability is distributed equally among unconfigured
	/// states. When every state is configured, the remaining range resolves
	/// to the state's ``FeatureState/default``.
	///
	/// > Important: Each probability must lie within `0...1`, and their sum
	/// must not exceed `1.0`. Otherwise an assertion fails in Debug, and the
	/// resolved states are unspecified in Release.
	///
	/// - Parameters:
	///   - featureType: The ``Feature`` type.
	///   - probabilities: A mapping from state to its probability (0...1).
	/// - Returns: `self`, for chaining.
	@discardableResult
	public func probabilities<F: Feature>(for featureType: F.Type, _ probabilities: [F.State: Double]) -> Self {
		var proba: [String: Double] = [:]
		for (key, value) in probabilities {
			proba[key.identifier] = value
		}
		return self.probabilities(for: featureType.identifier, proba)
	}

	public func generateState(for features: [any Feature.Type]) -> [String: any FeatureState] {
		var states: [String: any FeatureState] = [:]

		for featureType in features {
			states[featureType.identifier] = try? state(of: featureType)
		}

		return states
	}

	/// Resolves a feature through its bucket, or throws the error of a store that failed to keep it.
	/// - Parameter onInvalidBucket: Called when the stored bucket lies outside `0..<1`, before it is drawn again.
	func state(of featureType: any Feature.Type, onInvalidBucket: () -> Void = {}) throws -> any FeatureState {
		if let bucket = try store.loadBucket(for: featureType) {
			if (0..<1).contains(bucket) {
				return state(of: featureType, at: bucket)
			}
			onInvalidBucket()
		}
		return state(of: featureType, at: try drawBucket(for: featureType))
	}

	private func drawBucket(for featureType: any Feature.Type) throws -> Double {
		let bucket = randomGenerator(0..<1)
		try store.persistBucket(bucket, for: featureType)
		return bucket
	}

	private func state(of featureType: any Feature.Type, at bucket: Double) -> any FeatureState {
		let definedProba = probabilitiesConfiguration.withLock { $0[featureType.identifier] } ?? [:]
		let totalStateCount = featureType.stateType.allCases.count
		let totalDefinedProba = min(1, definedProba.values.sorted().reduce(0, +))
		let undefinedCount = totalStateCount - definedProba.count
		let defaultProbability = undefinedCount == 0 ? 0 : (1.0 - totalDefinedProba) / Double(undefinedCount)

		var threshold = 0.0
		for state in featureType.stateType.allCases {
			guard let state = state as? any FeatureState else { continue }
			threshold += definedProba[state.identifier] ?? defaultProbability
			if bucket < threshold {
				return state
			}
		}
		return featureType.stateType.default
	}
}

extension RandomSwitcher {
	@discardableResult
	func probabilities(for identifier: String, _ probabilities: [String: Double]) -> Self {
		assert(
			Self.isValidDistribution(probabilities),
			"Probabilities of \(identifier) must each lie within 0...1 and sum to at most 1"
		)
		probabilitiesConfiguration.withLock { $0[identifier] = probabilities }
		return self
	}

	static func isValidDistribution(_ probabilities: [String: Double]) -> Bool {
		let values = probabilities.values.sorted()
		return values.allSatisfy { (0...1).contains($0) }
			&& values.reduce(0, +) <= 1 + probabilitySumTolerance
	}
}

extension RandomSwitcher {
	public var logMetadata: Logger.Metadata {
		return [
			"store": .string(String(describing: type(of: store)))
		]
	}
}
