//
//  FileSwitcherLoader.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 04/03/2026.
//

import Foundation

/// A type that loads raw configuration data.
///
/// Conform to this protocol to support custom data sources
/// (e.g. remote URLs, encrypted files). The library ships with
/// ``LocalFileSwitcherLoader`` for reading from the local filesystem.
public protocol FileSwitcherLoader: Sendable {
	/// Loads the content for the active filters.
	///
	/// Throw when no data can be provided: ``FileSwitcher`` then falls back
	/// on the states stored on the last successful load. Wrap a failure
	/// that may not happen on the next launch, such as a lost connection,
	/// in ``FileSwitcherLoaderError/transient(_:)``: any other is taken for
	/// a configuration error, which stops Debug builds by default.
	///
	/// When some of the filters chose which data to load, name them in
	/// ``FileSwitcherLoaderResult/selectingFilters``.
	func load(filters: Set<String>) async throws -> FileSwitcherLoaderResult
}

/// The data a ``FileSwitcherLoader`` loaded, with the filters that chose it.
public struct FileSwitcherLoaderResult: Sendable {
	/// The raw configuration data.
	public let data: Data
	/// The active filters that chose the data, such as the platform when each
	/// platform has a file of its own.
	///
	/// In Debug builds, ``FileSwitcher`` reads the data again under other
	/// filter sets to validate it. The category of each selecting filter keeps
	/// its active choice there, since the data was not chosen for the others.
	public let selectingFilters: Set<String>

	/// Creates a result from the loaded data.
	/// - Parameters:
	///   - data: The raw configuration data.
	///   - selectingFilters: The active filters that chose the data. Defaults to none,
	///     for data that holds the values of every filter.
	public init(data: Data, selectingFilters: Set<String> = []) {
		self.data = data
		self.selectingFilters = selectingFilters
	}
}

/// Errors thrown by ``FileSwitcherLoader`` implementations.
///
/// > Warning: Minor versions of the library may add cases: switch over
/// them with an `@unknown default` case.
public enum FileSwitcherLoaderError: Error {
	/// The data is out of reach for now, such as when the device is offline.
	/// The underlying error is the one the loader met.
	case transient(any Error)
}
