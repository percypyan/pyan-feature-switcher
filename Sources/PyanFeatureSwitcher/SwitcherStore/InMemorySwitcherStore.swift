//
//  InMemorySwitcherStore.swift
//  PyanFeatureSwitcher
//
//  Created by Perceval Archimbaud on 05/03/2026.
//

import Synchronization

/// Values are lost when the process terminates. Useful for testing
/// or when persistence across launches is not needed.
public final class InMemorySwitcherStore: SwitcherStore {
	private struct StateKey: Hashable {
		let feature: String
		let filters: Set<String>
	}

	private let states = Mutex<[StateKey: String]>([:])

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
}
