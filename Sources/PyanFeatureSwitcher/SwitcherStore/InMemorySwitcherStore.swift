//
//  InMemorySwitcherStore.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 05/03/2026.
//

import Synchronization

/// A ``SwitcherStore`` that keeps state identifiers and buckets in memory.
///
/// Values are lost when the process terminates. Useful for testing
/// or when persistence across launches is not needed.
public final class InMemorySwitcherStore: SwitcherStore {
	private struct StateKey: Hashable {
		let feature: String
		let filters: Set<String>
	}

	private let states = Mutex<[StateKey: String]>([:])
	private let buckets = Mutex<[String: Double]>([:])

	public init() {}

	public func persistState(_ identifier: String, for feature: any Feature.Type, filters: Set<String>) {
		states.withLock {
			$0[StateKey(feature: feature.identifier, filters: filters)] = identifier
		}
	}

	public func loadState(for feature: any Feature.Type, filters: Set<String>) -> String? {
		return states.withLock {
			$0[StateKey(feature: feature.identifier, filters: filters)]
		}
	}

	public func removeState(for feature: any Feature.Type, filters: Set<String>) {
		states.withLock {
			$0[StateKey(feature: feature.identifier, filters: filters)] = nil
		}
	}

	public func persistBucket(_ bucket: Double, for feature: any Feature.Type) {
		buckets.withLock {
			$0[feature.identifier] = bucket
		}
	}

	public func loadBucket(for feature: any Feature.Type) -> Double? {
		return buckets.withLock {
			$0[feature.identifier]
		}
	}
}
