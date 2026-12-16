//
//  FileSwitcher.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation
import Logging

/// A switcher that reads feature states from a configuration file.
///
/// `FileSwitcher` loads data through a ``FileSwitcherLoader``, parses
/// it with a ``FileSwitcherParser``, and resolves each feature the file
/// configures to either a constant state or a randomized distribution.
/// A feature the file does not configure gets no state, so
/// ``FeatureManager/state(of:)`` returns its state's default.
///
/// Use the convenience factory ``propertyList(path:options:)`` for
/// local property list files:
///
/// ```swift
/// let switcher = FileSwitcher.propertyList(
///     path: Bundle.main.url(forResource: "Features", withExtension: "plist")!
/// )
/// ```
///
/// A randomized feature resolves through ``RandomSwitcher``: its bucket
/// is drawn once, kept in the store of its ``Options``, and mapped through
/// the file's distribution on every launch. Every filter set shares that
/// bucket, so Debug and Release map the same number through their own
/// distribution. A constant state never reads or writes the bucket: a
/// feature that turns constant then randomized again maps its old bucket
/// through the distribution in force at that time.
///
/// After each successful load, it stores the state of every feature the
/// file resolves in the store of its ``Options``, under the options'
/// filters, and removes the stored state of the others: a later load
/// failure restores what that load resolved. A feature whose bucket the
/// store failed to keep is the exception: it keeps its older stored state.
///
/// Resolution never fails. When the file cannot be loaded or read, each
/// feature takes the state resolved on the last successful load, or its
/// default when it had none or load failure recovery is disabled. An
/// anomaly in an otherwise usable file, such as a state the feature does
/// not have, only leaves out what it concerns. Each of these fallbacks is
/// reported as a ``FileSwitcherError`` through the `onError` handler of
/// the ``Options``, which by default stops Debug builds on each error a
/// developer can fix.
///
/// In Debug builds, it also reads the data it loaded under other filter
/// sets, without resolving anything there, and reports what goes wrong as
/// ``FileSwitcherError/otherFilters(_:_:)``. Each category of its
/// ``Options`` that the active filters pick from takes each of its choices
/// in turn, but one whose filter chose the file, as its loader tells
/// through ``FileSwitcherLoaderResult/selectingFilters``, keeps its active
/// choice.
///
/// > Important: Give each file switcher a store of its own, such as a
/// ``UserDefaultsSwitcherStore`` on a suite of its own. Two file switchers
/// sharing a store overwrite each other's states, and a load failure then
/// restores the other file's.
public struct FileSwitcher: FeatureSwitcher {
	private let loader: FileSwitcherLoader
	private let parser: FileSwitcherParser

	private let options: Options
	private let randomGenerator: @Sendable (Range<Double>) -> Double

	/// Creates a file switcher with full control over loading and parsing.
	/// - Parameters:
	///   - loader: The loader used to get data.
	///   - parser: The parser used to interpret the file contents.
	///   - options: Configuration options. Defaults to ``Options/default`` on Apple platforms.
	#if canImport(Darwin)
	public init(
		loader: FileSwitcherLoader,
		parser: FileSwitcherParser,
		options: Options = .default
	) {
		self.init(loader: loader, parser: parser, options: options, randomGenerator: Double.random)
	}
	#else
	public init(
		loader: FileSwitcherLoader,
		parser: FileSwitcherParser,
		options: Options
	) {
		self.init(loader: loader, parser: parser, options: options, randomGenerator: Double.random)
	}
	#endif

	internal init(
		loader: FileSwitcherLoader,
		parser: FileSwitcherParser,
		options: Options,
		randomGenerator: @escaping @Sendable (Range<Double>) -> Double
	) {
		self.loader = loader
		self.parser = parser
		self.options = options
		self.randomGenerator = randomGenerator
	}

	public func generateState(for features: [any Feature.Type]) async -> [String : any FeatureState] {
		let loaded: FileSwitcherLoaderResult
		let stateDescriptions: [String: FeatureStateDescription]
		do {
			loaded = try await loader.load(filters: options.filters)
			stateDescriptions = try parser.extractStateDescription(
				from: loaded.data,
				for: features,
				filters: options.filters,
				categories: options.categories,
				onError: options.onError
			)
		} catch {
			let states = options.allowLoadFailureRecovery ? recoverFromStore(features) : [:]
			options.onError(.loadFailed(error, restoredFeatures: states.keys.sorted()))
			return states
		}

		let featuresByIdentifier = Dictionary(
			features.map { ($0.identifier, $0) },
			uniquingKeysWith: { first, _ in first }
		)
		let randomSwitcher = RandomSwitcher(store: options.store, randomGenerator: randomGenerator)
		var states: [String: any FeatureState] = [:]
		var featuresFailedByStore: Set<String> = []

		for (feature, value) in check(stateDescriptions, of: featuresByIdentifier, report: options.onError) {
			let identifier = feature.identifier
			switch value {
			case .constant(let state):
				states[identifier] = state
			case .randomized(let distribution):
				randomSwitcher.probabilities(for: identifier, distribution)
				do {
					states[identifier] = try randomSwitcher.state(of: feature) {
						options.onError(.invalidBucket(feature: identifier))
					}
				} catch {
					featuresFailedByStore.insert(identifier)
					options.onError(.storeFailed(feature: identifier, error))
				}
			}
		}

		for feature in features {
			let identifier = feature.identifier
			do {
				if let state = states[identifier] {
					try options.store.persistState(state.identifier, for: feature, filters: options.filters)
				} else if !featuresFailedByStore.contains(identifier) {
					try options.store.removeState(for: feature, filters: options.filters)
				}
			} catch {
				options.onError(.storeFailed(feature: identifier, error))
			}
		}

		#if DEBUG
		validateOtherFilterSets(of: loaded, for: features, featuresByIdentifier)
		#endif

		return states
	}

	/// A value of the file that holds for its feature.
	private enum CheckedValue {
		case constant(any FeatureState)
		case randomized([String: Double])
	}

	/// Keeps the values that hold for their feature, in identifier order, and reports the others.
	private func check(
		_ stateDescriptions: [String: FeatureStateDescription],
		of featuresByIdentifier: [String: any Feature.Type],
		report: (FileSwitcherError) -> Void
	) -> [(any Feature.Type, CheckedValue)] {
		var values: [(any Feature.Type, CheckedValue)] = []
		for (identifier, description) in stateDescriptions.sorted(by: { $0.key < $1.key }) {
			guard let feature = featuresByIdentifier[identifier] else {
				report(.unregisteredFeature(identifier: identifier))
				continue
			}

			switch description {
			case .constant(let stateIdentifier):
				if let state = state(of: feature, identifiedBy: stateIdentifier, report: report) {
					values.append((feature, .constant(state)))
				}
			case .randomized(let distribution):
				let unknownIdentifiers = distribution.keys.filter { !feature.stateIdentifiers.contains($0) }
				for stateIdentifier in unknownIdentifiers.sorted() {
					report(.unknownState(feature: identifier, state: stateIdentifier))
				}
				let isValid = RandomSwitcher.isValidDistribution(distribution)
				if !isValid {
					report(.invalidDistribution(feature: identifier))
				}
				if unknownIdentifiers.isEmpty && isValid {
					values.append((feature, .randomized(distribution)))
				}
			}
		}
		return values
	}

	private func state(
		of feature: any Feature.Type,
		identifiedBy identifier: String,
		report: (FileSwitcherError) -> Void
	) -> (any FeatureState)? {
		guard let state = feature.stateType.allCases.first(where: {
			($0 as? any FeatureState)?.identifier == identifier
		}) as? any FeatureState else {
			report(.unknownState(feature: feature.identifier, state: identifier))
			return nil
		}
		return state
	}

	#if DEBUG
	/// Reads the data again under other filter sets, and reports what does not hold
	/// there as ``FileSwitcherError/otherFilters(_:_:)``.
	///
	/// Each category the active filters pick from takes each of its choices in turn, but
	/// those of the selecting filters, which keep their active choice; the others stay
	/// unpicked. Without categories, there is no other filter set.
	private func validateOtherFilterSets(
		of loaded: FileSwitcherLoaderResult,
		for features: [any Feature.Type],
		_ featuresByIdentifier: [String: any Feature.Type]
	) {
		guard let categories = options.categories else { return }
		var filterSets: [[String]] = [[]]
		for category in categories where !category.choices.isDisjoint(with: options.filters) {
			let choices = category.choices.isDisjoint(with: loaded.selectingFilters)
				? category.choices
				: category.choices.intersection(options.filters)
			filterSets = filterSets.flatMap { filters in choices.sorted().map { filters + [$0] } }
		}

		for filters in filterSets.map({ $0.sorted() }).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
			let filterSet = Set(filters)
			guard filterSet != options.filters else { continue }
			let report = { (error: FileSwitcherError) in options.onError(.otherFilters(filterSet, error)) }
			do {
				let stateDescriptions = try parser.extractStateDescription(
					from: loaded.data,
					for: features,
					filters: filterSet,
					categories: categories,
					onError: report
				)
				_ = check(stateDescriptions, of: featuresByIdentifier, report: report)
			} catch {
				report(.loadFailed(error, restoredFeatures: []))
			}
		}
	}
	#endif

	private func recoverFromStore(_ features: [any Feature.Type]) -> [String : any FeatureState] {
		var states: [String : any FeatureState] = [:]
		for feature in features {
			do {
				guard let identifier = try options.store.loadState(for: feature, filters: options.filters) else {
					continue
				}
				states[feature.identifier] = state(of: feature, identifiedBy: identifier, report: options.onError)
			} catch {
				options.onError(.storeFailed(feature: feature.identifier, error))
			}
		}
		return states
	}
}

public extension FileSwitcher {
	/// Creates a file switcher preconfigured for property list files.
	/// - Parameters:
	///   - path: The path of the `.plist` file.
	///   - options: Configuration options.
	/// - Returns: A configured ``FileSwitcher``.
	#if canImport(Darwin)
	static func propertyList(
		path: URL,
		options: Options = .default
	) -> FileSwitcher {
		return FileSwitcher(
			loader: LocalFileSwitcherLoader(path: path),
			parser: PropertyListFileSwitcherParser(),
			options: options
		)
	}
	#else
	static func propertyList(
		path: URL,
		options: Options
	) -> FileSwitcher {
		return FileSwitcher(
			loader: LocalFileSwitcherLoader(path: path),
			parser: PropertyListFileSwitcherParser(),
			options: options
		)
	}
	#endif
}

public extension FileSwitcher {
	/// Configuration for a ``FileSwitcher``.
	struct Options: Sendable {
		/// Optional filter categories for the configuration file.
		let categories: [Category]?
		/// The active filter keys (e.g. `"Debug"`, `"Release"`).
		let filters: Set<String>
		/// The store that keeps resolved states and buckets, for this switcher alone.
		let store: SwitcherStore
		/// When `true`, a load failure falls back to the states stored on the last
		/// successful load; otherwise, to each state's default.
		let allowLoadFailureRecovery: Bool
		/// Receives each fallback taken while resolving features.
		let onError: @Sendable (FileSwitcherError) -> Void

		/// Creates options with the given configuration.
		/// - Parameters:
		///   - filters: Active filter keys to select the matching branch in the file.
		///   - categories: Optional category definitions that validate filter exclusivity.
		///   - store: The store that keeps resolved states and buckets. Give each file switcher
		///     a store of its own.
		///   - allowLoadFailureRecovery: Whether to recover from load failures using stored states.
		///   - onError: Receives each fallback taken while resolving features, for the app to log.
		///     By default, stops Debug builds on each error a developer can fix: all but store
		///     failures and load failures marked ``FileSwitcherLoaderError/transient(_:)``.
		/// - Throws: ``OptionError`` if the filters or categories are invalid.
		public init(
			filters: Set<String>,
			categories: [Category]? = nil,
			store: SwitcherStore,
			allowLoadFailureRecovery: Bool = true,
			onError: @escaping @Sendable (FileSwitcherError) -> Void = Self.assertOnConfigurationError
		) throws {
			// Ensure options are valid
			if let categories {
				var choiceCounts: [String: Int] = [:]
				for choice in categories.flatMap(\.choices) {
					choiceCounts[choice, default: 0] += 1
				}
				if let sharedChoice = choiceCounts.filter({ $0.value > 1 }).keys.min() {
					throw OptionError.conflictingCategories(choice: sharedChoice)
				}
				var chosenFilters: [Int: String] = [:]
				for filter in filters.sorted() {
					guard let index = categories.firstIndex(where: { $0.choices.contains(filter) }) else {
						throw OptionError.unexpectedFilter(filter)
					}
					if let chosenFilter = chosenFilters[index] {
						throw OptionError.conflictingFilters(chosenFilter, filter)
					}
					chosenFilters[index] = filter
				}
			}

			self.categories = categories
			self.filters = filters
			self.store = store
			self.allowLoadFailureRecovery = allowLoadFailureRecovery
			self.onError = onError
		}

		init(store: SwitcherStore) {
			self.categories = nil
			self.filters = []
			self.store = store
			self.allowLoadFailureRecovery = true
			self.onError = Self.assertOnConfigurationError
		}

		/// Stops Debug builds on an error a developer can fix in the file or its loading.
		@usableFromInline
		static func assertOnConfigurationError(_ error: FileSwitcherError) {
			if error.isConfigurationError {
				assertionFailure("FileSwitcher configuration error: \(error)")
			}
		}

		/// A group of mutually exclusive filter choices.
		///
		/// Use categories to declare that certain filter keys cannot
		/// appear together (e.g. `"Debug"` and `"Release"` are exclusive).
		public struct Category: Sendable {
			let choices: Set<String>

			/// Creates a category from a set of mutually exclusive choices.
			public static func exclusive(_ choices: Set<String>) -> Self {
				return .init(choices: choices)
			}
		}

		/// Errors thrown when ``Options`` validation fails.
		///
		/// > Warning: Minor versions of the library may add cases: switch over
		/// them with an `@unknown default` case.
		public enum OptionError: Error, Equatable {
			/// A filter does not belong to any declared category.
			case unexpectedFilter(String)
			/// Two filters from the same exclusive category were provided, given
			/// in `String` order.
			case conflictingFilters(String, String)
			/// Two categories share the given choice, the lowest in `String` order
			/// when they share several.
			case conflictingCategories(choice: String)
		}
	}
}

extension FileSwitcher.Options {
	public var logMetadata: Logger.Metadata {
		return [
			"categories": .array(categories?.map({ category in
				return .array(category.choices.map(Logger.MetadataValue.string))
			}) ?? []),
			"filters": .array(filters.map(Logger.MetadataValue.string)),
			"store": .string(String(describing: type(of: store))),
			"allowLoadFailureRecovery": .string(String(describing: allowLoadFailureRecovery))
		]
	}
}


#if os(macOS) || os(iOS) || os(watchOS) || os(tvOS) || os(visionOS)
public extension FileSwitcher.Options {
	static var `default`: Self {
		return .init(store: UserDefaultsSwitcherStore())
	}
}
#endif

extension FileSwitcher {
	public var logMetadata: Logger.Metadata {
		return [
			"loader": .string(String(describing: type(of: loader))),
			"parser": .string(String(describing: type(of: parser))),
			"options": .dictionary(options.logMetadata)
		]
	}
}
