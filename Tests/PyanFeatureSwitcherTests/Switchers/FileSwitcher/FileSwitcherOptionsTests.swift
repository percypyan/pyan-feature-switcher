//
//  FileSwitcherOptionsTests.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 05/03/2026.
//

import Testing
import Foundation
import PyanFeatureSwitcher

@Suite("FileSwitcher.Options")
struct FileSwitcherOptionsTests {

	// MARK: - Valid configurations

	@Test("succeeds with no filters and no categories")
	func succeedsWithEmptyFiltersNoCategories() {
		#expect(throws: Never.self) {
			_ = try FileSwitcher.Options(
				filters: [],
				store: InMemorySwitcherStore()
			)
		}
	}

	@Test("succeeds with filters and no categories")
	func succeedsWithFiltersNoCategories() {
		#expect(throws: Never.self) {
			_ = try FileSwitcher.Options(
				filters: ["Debug"],
				store: InMemorySwitcherStore()
			)
		}
	}

	@Test("succeeds with one filter per category")
	func succeedsWithOneFilterPerCategory() {
		#expect(throws: Never.self) {
			_ = try FileSwitcher.Options(
				filters: ["Debug", "iOS"],
				categories: [
					.exclusive(["Debug", "Release"]),
					.exclusive(["iOS", "tvOS"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	@Test("succeeds with fewer filters than categories")
	func succeedsWithFewerFiltersThanCategories() {
		#expect(throws: Never.self) {
			_ = try FileSwitcher.Options(
				filters: ["Debug"],
				categories: [
					.exclusive(["Debug", "Release"]),
					.exclusive(["iOS", "tvOS"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	@Test("succeeds with empty filters and categories provided")
	func succeedsWithEmptyFiltersAndCategories() {
		#expect(throws: Never.self) {
			_ = try FileSwitcher.Options(
				filters: [],
				categories: [
					.exclusive(["Debug", "Release"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	// MARK: - conflictingCategories

	@Test("throws conflictingCategories naming the choice two categories share")
	func throwsConflictingCategoriesSharedChoice() {
		#expect(throws: FileSwitcher.Options.OptionError.conflictingCategories(choice: "Debug")) {
			_ = try FileSwitcher.Options(
				filters: [],
				categories: [
					.exclusive(["Debug", "Release"]),
					.exclusive(["Debug", "Staging"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	@Test("throws conflictingCategories naming the lowest of several shared choices")
	func throwsConflictingCategoriesFullOverlap() {
		#expect(throws: FileSwitcher.Options.OptionError.conflictingCategories(choice: "A")) {
			_ = try FileSwitcher.Options(
				filters: [],
				categories: [
					.exclusive(["B", "A"]),
					.exclusive(["B", "A"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	// MARK: - conflictingFilters

	@Test("throws conflictingFilters naming both filters of a category")
	func throwsConflictingFiltersSameCategory() {
		#expect(throws: FileSwitcher.Options.OptionError.conflictingFilters("Debug", "Release")) {
			_ = try FileSwitcher.Options(
				filters: ["Debug", "Release"],
				categories: [
					.exclusive(["Debug", "Release"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	@Test("throws conflictingFilters with multiple categories when conflict is in one")
	func throwsConflictingFiltersMultipleCategories() {
		#expect(throws: FileSwitcher.Options.OptionError.conflictingFilters("iOS", "tvOS")) {
			_ = try FileSwitcher.Options(
				filters: ["iOS", "tvOS", "Debug"],
				categories: [
					.exclusive(["Debug", "Release"]),
					.exclusive(["iOS", "tvOS"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	// MARK: - unexpectedFilter

	@Test("throws unexpectedFilter when filter is not in any category")
	func throwsUnexpectedFilter() {
		#expect(throws: FileSwitcher.Options.OptionError.unexpectedFilter("Unknown")) {
			_ = try FileSwitcher.Options(
				filters: ["Unknown"],
				categories: [
					.exclusive(["Debug", "Release"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}

	@Test("throws unexpectedFilter when one filter is valid and another is not")
	func throwsUnexpectedFilterMixed() {
		#expect(throws: FileSwitcher.Options.OptionError.unexpectedFilter("Unknown")) {
			_ = try FileSwitcher.Options(
				filters: ["Debug", "Unknown"],
				categories: [
					.exclusive(["Debug", "Release"])
				],
				store: InMemorySwitcherStore()
			)
		}
	}
}
