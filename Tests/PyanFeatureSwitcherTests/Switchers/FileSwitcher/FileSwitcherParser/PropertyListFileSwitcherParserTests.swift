//
//  PropertyListFileSwitcherParserTests.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Testing
import Foundation
import PyanFeatureSwitcher

@Suite("PropertyListFileSwitcherParser")
struct PropertyListFileSwitcherParserTests {

	private let parser = PropertyListFileSwitcherParser()

	private func loadPlistData(named name: String) throws -> Data {
		let url = try #require(
			Bundle.module.url(forResource: name, withExtension: "plist")
		)
		return try Data(contentsOf: url)
	}

	private func plistData(_ dictionaryContent: String) -> Data {
		return Data("""
		<?xml version="1.0" encoding="UTF-8"?>
		<plist version="1.0">
		<dict>
		\(dictionaryContent)
		</dict>
		</plist>
		""".utf8)
	}

	private let misspelledFilterBranch = """
	<key>ProfilePosition</key>
	<dict>
		<key>Debug</key>
		<string>top</string>
		<key>Relase</key>
		<string>bottom</string>
	</dict>
	"""

	private func expectConstant(
		_ descriptions: [String: FeatureStateDescription],
		key: String,
		value expected: String
	) {
		guard case .constant(let value) = descriptions[key] else {
			Issue.record("Expected .constant for \(key), got \(String(describing: descriptions[key]))")
			return
		}
		#expect(value == expected)
	}

	private func expectRandomized(
		_ descriptions: [String: FeatureStateDescription],
		key: String,
		distribution expected: [String: Double]
	) {
		guard case .randomized(let distribution) = descriptions[key] else {
			Issue.record("Expected .randomized for \(key), got \(String(describing: descriptions[key]))")
			return
		}
		#expect(distribution == expected)
	}

	// MARK: - Basic parsing

	@Test("parses constant boolean and string states")
	func parsesBasicStates() throws {
		let data = try loadPlistData(named: "BasicFeatureStates")

		let descriptions = try parser.extractStateDescription(
			from: data,
			for: [UseOnboarding.self, ProfilePosition.self],
			filters: [],
			categories: nil,
			onError: { _ in }
		)

		expectConstant(descriptions, key: "UseOnboarding", value: "enabled")
		expectConstant(descriptions, key: "ProfilePosition", value: "top")
	}

	// MARK: - Build configuration filtering

	@Test("resolves state for matching build config flag")
	func resolvesBuildConfigFlag() throws {
		let data = try loadPlistData(named: "BuildConfigFiltersFeatureStates")

		let descriptions = try parser.extractStateDescription(
			from: data,
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: nil,
			onError: { _ in }
		)

		expectConstant(descriptions, key: "ProfilePosition", value: "top")
	}

	@Test("resolves state for alternative build config flag")
	func resolvesAlternativeBuildConfigFlag() throws {
		let data = try loadPlistData(named: "BuildConfigFiltersFeatureStates")

		let descriptions = try parser.extractStateDescription(
			from: data,
			for: [ProfilePosition.self],
			filters: ["Release"],
			categories: nil,
			onError: { _ in }
		)

		expectConstant(descriptions, key: "ProfilePosition", value: "bottom")
	}

	@Test("resolves nested build config flags")
	func resolvesNestedBuildConfigFlags() throws {
		let data = try loadPlistData(named: "BuildConfigFiltersFeatureStates")

		let descriptions = try parser.extractStateDescription(
			from: data,
			for: [UseOnboarding.self],
			filters: ["tvOS", "Debug"],
			categories: nil,
			onError: { _ in }
		)

		expectConstant(descriptions, key: "UseOnboarding", value: "disabled")
	}

	@Test("gives a filtered value precedence whatever the key order", arguments: [
		("<key>Debug</key><true/><key>Release</key><false/>", "Debug", "enabled"),
		("<key>Debug</key><true/><key>Release</key><false/>", "Release", "disabled"),
		("<key>Release</key><false/><key>Debug</key><true/>", "Debug", "enabled"),
		("<key>Release</key><false/><key>Debug</key><true/>", "Release", "disabled")
	])
	func givesFilteredValuePrecedence(branches: String, filter: String, expected: String) throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData("<key>UseOnboarding</key><dict>\(branches)</dict>"),
			for: [UseOnboarding.self],
			filters: [filter],
			categories: [.exclusive(["Debug", "Release"])],
			onError: { _ in }
		)

		expectConstant(descriptions, key: "UseOnboarding", value: expected)
	}

	@Test("reads no probability from the Boolean of an inactive filter")
	func readsNoProbabilityFromInactiveFilterBoolean() throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData("<key>UseOnboarding</key><dict><key>Debug</key><true/></dict>"),
			for: [UseOnboarding.self],
			filters: [],
			categories: nil,
			onError: { _ in }
		)

		#expect(descriptions["UseOnboarding"] == nil)
	}

	@Test("lets a filtered branch override the root value")
	func letsFilteredBranchOverrideRootValue() throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>ProfilePosition</key><string>top</string>
			<key>Debug</key><dict><key>ProfilePosition</key><string>bottom</string></dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: nil,
			onError: { _ in }
		)

		expectConstant(descriptions, key: "ProfilePosition", value: "bottom")
	}

	@Test("lets a filtered value override a distribution")
	func letsFilteredValueOverrideDistribution() throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>ProfilePosition</key>
			<dict>
				<key>top</key><real>0.5</real>
				<key>bottom</key><real>0.5</real>
				<key>Debug</key><string>middle</string>
			</dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: nil,
			onError: { _ in }
		)

		expectConstant(descriptions, key: "ProfilePosition", value: "middle")
	}

	@Test("lets a filtered distribution replace the unfiltered one")
	func letsFilteredDistributionReplaceUnfilteredOne() throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>ProfilePosition</key>
			<dict>
				<key>top</key><real>0.5</real>
				<key>bottom</key><real>0.5</real>
				<key>Debug</key><dict><key>middle</key><real>1</real></dict>
			</dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: nil,
			onError: { _ in }
		)

		expectRandomized(descriptions, key: "ProfilePosition", distribution: ["middle": 1])
	}

	// MARK: - Conflicts

	@Test("rejects a feature given two values under the same filters")
	func rejectsTwoValuesUnderSameFilters() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>ProfilePosition</key><dict><key>Debug</key><string>top</string></dict>
			<key>Debug</key><dict><key>ProfilePosition</key><string>bottom</string></dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["ProfilePosition"] == nil)
		#expect(reported == [
			.conflictingValues(feature: "ProfilePosition", paths: ["Debug.ProfilePosition", "ProfilePosition.Debug"])
		])
	}

	@Test("rejects a feature given values under two active filters at the same level")
	func rejectsValuesUnderTwoActiveFiltersAtSameLevel() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>ProfilePosition</key>
			<dict><key>Debug</key><string>top</string><key>iOS</key><string>bottom</string></dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug", "iOS"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["ProfilePosition"] == nil)
		#expect(reported == [
			.conflictingValues(feature: "ProfilePosition", paths: ["ProfilePosition.Debug", "ProfilePosition.iOS"])
		])
	}

	@Test("rejects a feature mixing the filters of two categories at the same level")
	func rejectsFeatureMixingCategoriesAtSameLevel() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>ProfilePosition</key>
			<dict><key>Debug</key><string>top</string><key>iOS</key><string>bottom</string></dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: [.exclusive(["Debug", "Release"]), .exclusive(["iOS", "tvOS"])],
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["ProfilePosition"] == nil)
		#expect(reported == [
			.conflictingValues(feature: "ProfilePosition", paths: ["ProfilePosition.Debug", "ProfilePosition.iOS"])
		])
	}

	@Test("rejects a value whose filters do not include the other value's, whatever their count")
	func rejectsMoreFilteredValueNotIncludingOther() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>Debug</key><dict><key>iOS</key><dict><key>ProfilePosition</key><string>top</string></dict></dict>
			<key>Beta</key><dict><key>ProfilePosition</key><string>bottom</string></dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug", "iOS", "Beta"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["ProfilePosition"] == nil)
		#expect(reported == [
			.conflictingValues(feature: "ProfilePosition", paths: ["Beta.ProfilePosition", "Debug.iOS.ProfilePosition"])
		])
	}

	@Test("rejects two values under the same filters even when a more specific value overrides them")
	func rejectsSameFilterValuesUnderMoreSpecificOne() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>ProfilePosition</key><dict><key>Debug</key><string>top</string></dict>
			<key>Debug</key>
			<dict>
			<key>ProfilePosition</key><string>bottom</string>
			<key>iOS</key><dict><key>ProfilePosition</key><string>middle</string></dict>
			</dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug", "iOS"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["ProfilePosition"] == nil)
		#expect(reported == [
			.conflictingValues(feature: "ProfilePosition", paths: ["Debug.ProfilePosition", "ProfilePosition.Debug"])
		])
	}

	@Test("leaves out a feature mixing categories even when another branch gives it a value")
	func leavesOutMixedCategoryFeatureGivenAnotherValue() throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>Debug</key><dict><key>ProfilePosition</key><string>middle</string></dict>
			<key>ProfilePosition</key>
			<dict><key>Debug</key><string>top</string><key>iOS</key><string>bottom</string></dict>
			"""),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: [.exclusive(["Debug", "Release"]), .exclusive(["iOS", "tvOS"])],
			onError: { _ in }
		)

		#expect(descriptions["ProfilePosition"] == nil)
	}

	// MARK: - Keys out of place

	@Test("rejects a feature nested in a feature", arguments: [
		(
			"<key>UseOnboarding</key><dict><key>ProfilePosition</key><string>top</string></dict>",
			"UseOnboarding.ProfilePosition"
		),
		(
			"<key>UseOnboarding</key><dict><key>Debug</key><dict><key>UseOnboarding</key><true/></dict></dict>",
			"UseOnboarding.Debug.UseOnboarding"
		)
	])
	func rejectsFeatureNestedInFeature(content: String, path: String) throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData(content),
			for: [UseOnboarding.self, ProfilePosition.self],
			filters: ["Debug"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions.isEmpty)
		#expect(reported == [.unexpectedKey(path: path)])
	}

	@Test("rejects a filter repeated on its path", arguments: [
		(
			"<key>Debug</key><dict><key>UseOnboarding</key><dict><key>Debug</key><true/></dict></dict>",
			"Debug.UseOnboarding.Debug"
		),
		(
			"<key>UseOnboarding</key><dict><key>Debug</key><dict><key>Debug</key><true/></dict></dict>",
			"UseOnboarding.Debug.Debug"
		)
	])
	func rejectsFilterRepeatedOnItsPath(content: String, path: String) throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData(content),
			for: [UseOnboarding.self],
			filters: ["Debug"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions.isEmpty)
		#expect(reported == [.unexpectedKey(path: path)])
	}

	@Test("rejects a filter repeated directly in its own branch")
	func rejectsFilterRepeatedInBranch() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("<key>Debug</key><dict><key>Debug</key><dict><key>UseOnboarding</key><true/></dict></dict>"),
			for: [UseOnboarding.self],
			filters: ["Debug"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions.isEmpty)
		#expect(reported == [.unexpectedKey(path: "Debug.Debug")])
	}

	@Test("rejects another choice of a filter's category on the filter's path")
	func rejectsOtherChoiceOfUsedCategory() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("""
			<key>UseOnboarding</key>
			<dict>
			<key>tvOS</key><dict><key>iOS</key><string>disabled</string><key>Release</key><string>enabled</string></dict>
			</dict>
			"""),
			for: [UseOnboarding.self],
			filters: ["tvOS", "Release"],
			categories: [.exclusive(["Debug", "Release"]), .exclusive(["iOS", "tvOS"])],
			onError: { reported.append(ReportedError($0)) }
		)

		expectConstant(descriptions, key: "UseOnboarding", value: "enabled")
		#expect(reported == [.unexpectedKey(path: "UseOnboarding.tvOS.iOS")])
	}

	@Test("reads a key starting with @ as any other key")
	func readsKeyStartingWithAt() throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData("<key>ProfilePosition</key><dict><key>@top</key><real>0.5</real></dict>"),
			for: [ProfilePosition.self],
			filters: [],
			categories: nil,
			onError: { _ in }
		)

		expectRandomized(descriptions, key: "ProfilePosition", distribution: ["@top": 0.5])
	}

	// MARK: - Randomized states

	@Test("parses randomized state descriptions with probabilities")
	func parsesRandomizedStates() throws {
		let data = try loadPlistData(named: "RandomizedFeatureStates")

		let descriptions = try parser.extractStateDescription(
			from: data,
			for: [ProfilePosition.self],
			filters: [],
			categories: nil,
			onError: { _ in }
		)

		guard case .randomized(let config) = descriptions["ProfilePosition"] else {
			Issue.record("Expected randomized description for ProfilePosition")
			return
		}

		#expect(config["top"] == 0.2)
		#expect(config["bottom"] == 0.6)
		#expect(config["middle"] == 0.2)
	}

	@Test("parses partial randomized config")
	func parsesPartialRandomizedConfig() throws {
		let data = try loadPlistData(named: "RandomizedFeatureStates")

		let descriptions = try parser.extractStateDescription(
			from: data,
			for: [UseOnboarding.self],
			filters: [],
			categories: nil,
			onError: { _ in }
		)

		guard case .randomized(let config) = descriptions["UseOnboarding"] else {
			Issue.record("Expected randomized description for UseOnboarding")
			return
		}

		#expect(config["enabled"] == 0.2)
		#expect(config["disabled"] == nil)
	}

	// MARK: - Categories (allowed build configuration flags)

	@Test("reports a key outside the categories")
	func reportsKeyOutsideCategories() throws {
		var reported: [ReportedError] = []

		_ = try parser.extractStateDescription(
			from: plistData(misspelledFilterBranch),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: [.exclusive(["Debug", "Release"])],
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(reported == [.unexpectedKey(path: "ProfilePosition.Relase")])
	}

	@Test("reports a root key outside the categories")
	func reportsRootKeyOutsideCategories() throws {
		var reported: [ReportedError] = []

		_ = try parser.extractStateDescription(
			from: plistData("<key>Relase</key><dict><key>ProfilePosition</key><string>top</string></dict>"),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: [.exclusive(["Debug", "Release"])],
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(reported == [.unexpectedKey(path: "Relase")])
	}

	@Test("parses the rest of the file around a key outside the categories")
	func parsesAroundKeyOutsideCategories() throws {
		let descriptions = try parser.extractStateDescription(
			from: plistData(misspelledFilterBranch),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: [.exclusive(["Debug", "Release"])],
			onError: { _ in }
		)

		expectConstant(descriptions, key: "ProfilePosition", value: "top")
	}

	@Test("reports nothing when all keys are within categories")
	func reportsNothingWithValidCategories() throws {
		let data = try loadPlistData(named: "BuildConfigFiltersFeatureStates")
		var reported: [ReportedError] = []

		_ = try parser.extractStateDescription(
			from: data,
			for: [UseOnboarding.self, ProfilePosition.self],
			filters: ["Debug", "iOS"],
			categories: [
				.exclusive(["Debug", "Release"]),
				.exclusive(["iOS", "tvOS"])
			],
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(reported.isEmpty)
	}

	@Test("reports an active filter at the root holding no dictionary")
	func reportsRootFilterHoldingNoDictionary() throws {
		var reported: [ReportedError] = []

		_ = try parser.extractStateDescription(
			from: plistData("<key>Debug</key><string>top</string>"),
			for: [ProfilePosition.self],
			filters: ["Debug"],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(reported == [.invalidValue(path: "Debug")])
	}

	@Test("reports a number given to a Boolean feature")
	func reportsNumberGivenToBooleanFeature() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("<key>UseOnboarding</key><integer>1</integer>"),
			for: [UseOnboarding.self],
			filters: [],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["UseOnboarding"] == nil)
		#expect(reported == [.invalidValue(path: "UseOnboarding")])
	}

	@Test("reports a value of the wrong type")
	func reportsValueOfWrongType() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("<key>ProfilePosition</key><integer>3</integer>"),
			for: [ProfilePosition.self],
			filters: [],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["ProfilePosition"] == nil)
		#expect(reported == [.invalidValue(path: "ProfilePosition")])
	}

	@Test("reports a state given a value that is no probability")
	func reportsStateGivenNoProbability() throws {
		var reported: [ReportedError] = []

		let descriptions = try parser.extractStateDescription(
			from: plistData("<key>ProfilePosition</key><dict><key>top</key><string>often</string></dict>"),
			for: [ProfilePosition.self],
			filters: [],
			categories: nil,
			onError: { reported.append(ReportedError($0)) }
		)

		#expect(descriptions["ProfilePosition"] == nil)
		#expect(reported == [.invalidValue(path: "ProfilePosition.top")])
	}

	// MARK: - Invalid data

	@Test("throws invalidData for non-plist data")
	func throwsForInvalidData() {
		let invalidData = Data("not a plist".utf8)

		#expect(throws: FileSwitcherParserError.self) {
			_ = try parser.extractStateDescription(
				from: invalidData,
				for: [UseOnboarding.self],
				filters: [],
				categories: nil,
				onError: { _ in }
			)
		}
	}

	// MARK: - Empty features list

	@Test("returns empty descriptions when no features requested")
	func emptyFeaturesReturnsEmpty() throws {
		let data = try loadPlistData(named: "BasicFeatureStates")

		let descriptions = try parser.extractStateDescription(
			from: data,
			for: [],
			filters: [],
			categories: nil,
			onError: { _ in }
		)

		#expect(descriptions.isEmpty)
	}
}
