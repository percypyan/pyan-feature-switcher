//
//  LocalFileSwitcherLoader.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation

/// A ``FileSwitcherLoader`` that reads data from the local filesystem.
public struct LocalFileSwitcherLoader: FileSwitcherLoader {
	private enum Source {
		case path(URL)
		case factory(@Sendable (Set<String>) throws -> (url: URL, selectingFilters: Set<String>))
	}

	private let source: Source

	/// Creates a loader that reads from the given file URL.
	/// - Parameter path: The local file URL to read from.
	public init(path: URL) {
		self.source = .path(path)
	}

	/// Creates a loader that reads from the file URL the factory returns for the active filters.
	///
	/// The filters that chose the file become the result's
	/// ``FileSwitcherLoaderResult/selectingFilters``: Debug validation then keeps their
	/// categories as they are, since the files of their other choices may not ship with
	/// this build.
	/// - Parameter factory: Returns the local file URL to read from for the given filters,
	///   with the filters among them that chose it. Throw when there is none: ``FileSwitcher``
	///   then falls back as when loading fails, and takes it for a configuration error.
	public init(factory: @escaping @Sendable (Set<String>) throws -> (url: URL, selectingFilters: Set<String>)) {
		self.source = .factory(factory)
	}

	public func load(filters: Set<String>) throws -> FileSwitcherLoaderResult {
		switch source {
		case .path(let url):
			return FileSwitcherLoaderResult(data: try Data(contentsOf: url))
		case .factory(let factory):
			let (url, selectingFilters) = try factory(filters)
			return FileSwitcherLoaderResult(data: try Data(contentsOf: url), selectingFilters: selectingFilters)
		}
	}
}
