//
//  LocalFileSwitcherLoaderTests.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Testing
import Foundation
import PyanFeatureSwitcher

@Suite("LocalFileSwitcherLoader")
struct LocalFileSwitcherLoaderTests {

	@Test("loads data from a valid local file URL")
	func loadsDataFromValidURL() async throws {
		let url = try #require(
			Bundle.module.url(forResource: "BasicFeatureStates", withExtension: "plist")
		)

		let loader = LocalFileSwitcherLoader(path: url)
		let data = try loader.load(filters: []).data

		#expect(!data.isEmpty)

		let filteredData = try loader.load(filters: ["Debug"]).data
		#expect(!filteredData.isEmpty)
	}

	@Test("reads the file the factory returns for the active filters")
	func readsFileFromFactory() throws {
		let url = try #require(
			Bundle.module.url(forResource: "BasicFeatureStates", withExtension: "plist")
		)
		let loader = LocalFileSwitcherLoader { filters in
			(url: filters == ["Debug"] ? url : URL(fileURLWithPath: "/nonexistent/path/file.plist"), selectingFilters: [])
		}

		let data = try loader.load(filters: ["Debug"]).data

		#expect(data == (try Data(contentsOf: url)))
	}

	@Test("names the filters the factory says chose the file")
	func namesSelectingFiltersFromFactory() throws {
		let url = try #require(
			Bundle.module.url(forResource: "BasicFeatureStates", withExtension: "plist")
		)
		let loader = LocalFileSwitcherLoader { _ in (url: url, selectingFilters: ["iOS"]) }

		let result = try loader.load(filters: ["Debug", "iOS"])

		#expect(result.selectingFilters == ["iOS"])
	}

	@Test("throws when file does not exist")
	func throwsForMissingFile() {
		let url = URL(fileURLWithPath: "/nonexistent/path/file.plist")
		let loader = LocalFileSwitcherLoader(path: url)

		#expect(throws: (any Error).self) {
			_ = try loader.load(filters: [])
		}
	}
}
