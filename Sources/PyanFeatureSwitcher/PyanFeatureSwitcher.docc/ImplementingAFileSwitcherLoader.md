# Implementing a FileSwitcherLoader

Load configuration data from any source by conforming to ``FileSwitcherLoader``.

## Overview

``FileSwitcher`` delegates data retrieval to a ``FileSwitcherLoader``.
The library ships with ``LocalFileSwitcherLoader`` for the local
filesystem, but you can load data from a remote server, a database,
an encrypted store, or any other source by implementing this protocol.

## The Protocol

``FileSwitcherLoader`` has a single requirement:

```swift
public protocol FileSwitcherLoader: Sendable {
    func load(filters: Set<String>) async throws -> FileSwitcherLoaderResult
}
```

The `filters` parameter contains the active filter keys configured in
``FileSwitcher/Options`` (e.g. `"Debug"`, `"Release"`). This allows
your loader to fetch data that is already scoped to the current
context, rather than returning a single monolithic payload that the
parser must then filter.

If filters are not relevant to your data source, you can ignore the
parameter and return `FileSwitcherLoaderResult(data: data)`.

When some filters choose which data to load, such as the platform
picking a file of its own, name them in
``FileSwitcherLoaderResult/selectingFilters``. Debug builds validate the
data under other filter sets, and keep the active choice of each
selecting filter's category there: data chosen for iOS is not checked
against macOS values it was never meant to hold.

## Example: Remote Loader

The following loader fetches configuration data from a URL, appending
the active filters as query parameters:

```swift
import Foundation

struct RemoteFileSwitcherLoader: FileSwitcherLoader {
    let baseURL: URL
    let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 5
        self.session = URLSession(configuration: configuration)
    }

    func load(filters: Set<String>) async throws -> FileSwitcherLoaderResult {
        var components = URLComponents(
            url: baseURL,
            resolvingAgainstBaseURL: false
        )!
        if !filters.isEmpty {
            components.queryItems = filters.sorted().map {
                URLQueryItem(name: "filter", value: $0)
            }
        }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(from: components.url!)
        } catch let error as URLError where error.isTransient {
            throw FileSwitcherLoaderError.transient(error)
        }
        guard let response = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200..<300).contains(response.statusCode) else {
            let error = URLError(.badServerResponse)
            let isTransient = [408, 429].contains(response.statusCode) || response.statusCode >= 500
            throw isTransient ? FileSwitcherLoaderError.transient(error) : error
        }
        // The server scopes the data to every active filter
        return FileSwitcherLoaderResult(data: data, selectingFilters: filters)
    }
}

private extension URLError {
    var isTransient: Bool {
        let transientCodes: Set<URLError.Code> = [
            .notConnectedToInternet, .networkConnectionLost, .timedOut,
            .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
            .dataNotAllowed, .internationalRoamingOff, .cancelled
        ]
        return transientCodes.contains(code)
    }
}
```

Bootstrap waits for the loader, so bound the whole load:
`timeoutIntervalForResource` does, where a request's timeout only bounds
the wait for each packet. Treat what the server sends as untrusted: its
anomalies only cost the features they concern, but the parser reads all
of it, so cap its size when the server is not yours.

## Failing to Load

Throw when the loader cannot provide data, such as an unreachable
server or a missing file. ``FileSwitcher`` then gives each feature the
state it stored on the last successful load, or its default, and
reports ``FileSwitcherError/loadFailed(_:restoredFeatures:)`` with your
error as is. Keep secrets out of what the error describes, such as the
URL it failed on.

Wrap a failure the next launch may not meet, such as a device offline
or a server down, in ``FileSwitcherLoaderError/transient(_:)``. Any
other error is a configuration error, which the default `onError`
handler stops Debug builds on: a file missing from the bundle, a
malformed URL or a page the server does not have shows before
shipping, not after.

In Debug builds, ``FileSwitcher`` also reads the data your loader
returned under other filter sets, to validate it there, without loading
it again. The categories of the selecting filters keep their active
choice: the remote loader above names every filter, so its data is
validated under the active filters only.

To read a file bundled with the app when the remote one is out of
reach, chain two loaders:

```swift
struct FallbackFileSwitcherLoader: FileSwitcherLoader {
    let primary: FileSwitcherLoader
    let fallback: FileSwitcherLoader

    func load(filters: Set<String>) async throws -> FileSwitcherLoaderResult {
        do {
            return try await primary.load(filters: filters)
        } catch {
            return try await fallback.load(filters: filters)
        }
    }
}
```

## Plugging It In

Pass your loader to ``FileSwitcher/init(loader:parser:options:)``
alongside any ``FileSwitcherParser``:

```swift
let switcher = FileSwitcher(
    loader: RemoteFileSwitcherLoader(baseURL: configURL),
    parser: PropertyListFileSwitcherParser()
)
```
