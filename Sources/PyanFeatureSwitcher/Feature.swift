//
//  Feature.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation

/// A type that represents a feature flag in your application.
///
/// Conform to this protocol to define a feature that can be toggled
/// between different states. The default ``State`` is ``BooleanState``,
/// which provides simple enabled/disabled toggling.
///
/// ```swift
/// enum DarkMode: Feature {}
///
/// enum OnboardingFlow: Feature {
///     typealias State = OnboardingVariant
/// }
/// ```
///
/// The ``identifier`` names the feature in resolved states,
/// configuration files and ``SwitcherStore`` keys. It defaults to the
/// type name, so renaming the type loses what the store kept for the
/// feature, such as the bucket that assigns each user their state. Nested
/// types such as `Checkout.NewFlow` and `Onboarding.NewFlow` also share
/// the default. Declare the identifier to keep it apart and stable:
///
/// ```swift
/// enum NewCheckoutFlow: Feature {
///     static let identifier = "NewCheckoutFlow"
/// }
/// ```
public protocol Feature: Sendable {
	/// The type of state this feature can be in.
	associatedtype State: FeatureState = BooleanState

	/// A string identifying this feature, unique among the features of a
	/// manager and stable across releases.
	static var identifier: String { get }
}

public extension Feature {
	/// The type name, used as the default identifier.
	static var identifier: String { String(describing: self) }

	/// The metatype of the feature's state, used by switchers to resolve it.
	static var stateType: State.Type { State.self }
}

extension Feature {
	/// The identifiers of the feature's states.
	static var stateIdentifiers: [String] { State.allCases.map(\.identifier) }
}
