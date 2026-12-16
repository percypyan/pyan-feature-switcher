//
//  FileSwitcherError.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 14/12/2026.
//

/// An anomaly ``FileSwitcher`` met while resolving features, with the
/// fallback it took.
///
/// None of them stops the resolution. ``FileSwitcher`` reports them
/// through the `onError` handler of its ``FileSwitcher/Options``, for
/// the app to log. The default handler stops Debug builds on each one
/// a developer can fix: all but store failures and load failures
/// marked ``FileSwitcherLoaderError/transient(_:)``.
///
/// > Warning: Minor versions of the library may add cases: switch over
/// them with an `@unknown default` case.
public enum FileSwitcherError: Error {
	/// The file could not be loaded or read. The listed features took the
	/// state stored on the last successful load; the others took their
	/// default.
	///
	/// The underlying error is the one the loader or the parser threw, as
	/// is: it may hold file paths or URLs.
	case loadFailed(any Error, restoredFeatures: [String])
	/// The file or the store names a state the feature does not have.
	/// The feature took its default.
	case unknownState(feature: String, state: String)
	/// The file gives a feature probabilities that do not each lie within
	/// `0...1`, or that sum above `1`. The feature took its default.
	case invalidDistribution(feature: String)
	/// The file gives a feature values that conflict, such as several values
	/// none of which overrides all the others. The feature took its default.
	case conflictingValues(feature: String, paths: [String])
	/// The file holds a key that matches no registered feature, state or
	/// declared filter, or a key out of place. The key was ignored.
	case unexpectedKey(path: String)
	/// The parser returned a feature that was not asked for. Its value was
	/// ignored.
	case unregisteredFeature(identifier: String)
	/// The file holds a value of the wrong type. The value was ignored.
	case invalidValue(path: String)
	/// The store failed for a feature. A bucket it failed to keep, or a
	/// state it failed to restore, left the feature at its default; a
	/// state it failed to save or remove only affects a later recovery.
	case storeFailed(feature: String, any Error)
	/// The store held a bucket outside `0..<1` for a randomized feature.
	/// The feature took a new draw, which replaced it.
	case invalidBucket(feature: String)
	/// The file reads wrong under other filters than the active ones. Debug
	/// builds only: ``FileSwitcher`` reads its data again under other filter
	/// sets, as ``FileSwitcher`` details, without resolving anything there,
	/// so no feature fell back. A ``loadFailed(_:restoredFeatures:)`` here
	/// means the parser could not read the data under those filters.
	indirect case otherFilters(Set<String>, FileSwitcherError)
}

extension FileSwitcherError {
	/// Whether the error comes from the configuration, which a developer can
	/// fix, rather than from the store or a transient load failure.
	var isConfigurationError: Bool {
		switch self {
		case .storeFailed, .invalidBucket:
			false
		case .loadFailed(let error, _):
			switch error as? FileSwitcherLoaderError {
			case .transient: false
			case nil: true
			}
		case .otherFilters(_, let error):
			error.isConfigurationError
		case .unknownState, .invalidDistribution, .conflictingValues, .unexpectedKey,
			.unregisteredFeature, .invalidValue:
			true
		}
	}
}
