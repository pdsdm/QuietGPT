import Foundation
import os

nonisolated enum ShellAddress {
    private static let blockedSuffixes = [".localhost", ".local", ".internal", ".home.arpa", ".lan", ".home", ".intranet"]

    static func url(_ text: String) throws -> URL {
        let full = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased() else { throw ShellError("invalid URL '\(text.prefix(120))'", status: 3) }
        guard scheme == "https" else { throw ShellError("only https:// addresses are allowed", status: 1) }
        if let problem = problem(with: url) { throw ShellError(problem, status: 7) }
        return url
    }

    static func host(of url: URL) -> String {
        var host = (url.host(percentEncoded: false) ?? "").lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        return host
    }

    static func problem(with url: URL) -> String? {
        guard url.scheme?.lowercased() == "https" else { return "only https:// addresses are allowed" }
        guard url.user == nil, url.password == nil else { return "a user name or password in the URL is not allowed" }
        let host = host(of: url)
        guard !host.isEmpty, !host.contains("%") else { return "the URL has no valid host" }
        if let bytes = bytes(of: host) { return isPublic(bytes) ? nil : "\(host) is a local or private address" }
        guard host.contains("."), host != "localhost", !blockedSuffixes.contains(where: host.hasSuffix) else { return "\(host) is a local address" }
        return nil
    }

    static func bytes(of address: String) -> [UInt8]? {
        var v4 = in_addr()
        if inet_aton(address, &v4) != 0 {
            return withUnsafeBytes(of: &v4) { Array($0) }
        }
        var v6 = in6_addr()
        let plain = String(address.prefix { $0 != "%" })
        if inet_pton(AF_INET6, plain, &v6) == 1 {
            return withUnsafeBytes(of: &v6) { Array($0) }
        }
        return nil
    }

    static func isPublic(address: String) -> Bool {
        bytes(of: address).map(isPublic) ?? false
    }

    static func isPublic(_ bytes: [UInt8]) -> Bool {
        if bytes.count == 4 {
            let (a, b, c) = (bytes[0], bytes[1], bytes[2])
            switch a {
            case 0, 10, 127: return false
            case 100: return !(64...127).contains(b)
            case 169: return b != 254
            case 172: return !(16...31).contains(b)
            case 192: return !(b == 168 || (b == 0 && (c == 0 || c == 2)) || (b == 88 && c == 99))
            case 198: return !(b == 18 || b == 19 || (b == 51 && c == 100))
            case 203: return !(b == 0 && c == 113)
            default: return a < 224
            }
        }
        guard bytes.count == 16 else { return false }
        if Array(bytes[0..<12]) == [0, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0] {
            return isPublic(Array(bytes[12...]))
        }
        guard bytes[0] & 0xE0 == 0x20 else { return false }
        if bytes[0] == 0x20, bytes[1] == 0x02 { return false }
        if bytes[0] == 0x20, bytes[1] == 0x01, bytes[2] == 0x00, bytes[3] == 0x00 { return false }
        if bytes[0] == 0x20, bytes[1] == 0x01, bytes[2] == 0x0d, bytes[3] == 0xb8 { return false }
        return true
    }

    static func resolve(_ host: String) async -> [String] {
        await Task.detached {
            var hints = addrinfo()
            hints.ai_socktype = SOCK_STREAM
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [String]() }
            defer { freeaddrinfo(list) }
            var found: [String] = []
            var next = list
            while let info = next {
                var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 {
                    found.append(String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
                }
                next = info.pointee.ai_next
            }
            return found
        }.value
    }
}

nonisolated enum ShellHTTP {
    static let maximumBytes = 1_000_000

    static func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let collector = Collector(limit: maximumBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: collector, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                collector.start(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private final class Collector: NSObject, URLSessionDataDelegate, Sendable {
        private struct State {
            var data = Data()
            var response: URLResponse?
            var failure: ShellError?
            var continuation: CheckedContinuation<(Data, URLResponse), Error>?
        }

        private let limit: Int
        private let state = OSAllocatedUnfairLock(initialState: State())

        init(limit: Int) {
            self.limit = limit
        }

        func start(_ continuation: CheckedContinuation<(Data, URLResponse), Error>) {
            state.withLock { $0.continuation = continuation }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
            state.withLock { $0.response = response }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let tooLarge = state.withLock { state in
                guard state.data.count + data.count <= limit else {
                    state.failure = ShellError("the response is too large", status: 63)
                    return true
                }
                state.data.append(data)
                return false
            }
            if tooLarge { dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
            let isPrivate = metrics.transactionMetrics.contains { transaction in
                guard !transaction.isProxyConnection, let address = transaction.remoteAddress else { return false }
                return !ShellAddress.isPublic(address: address)
            }
            if isPrivate { state.withLock { $0.failure = ShellError("the server has a local or private address", status: 7) } }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let done = state.withLock { state in
                defer { state.continuation = nil }
                return (state.continuation, state.data, state.response, state.failure)
            }
            guard let continuation = done.0 else { return }
            if let failure = done.3 {
                continuation.resume(throwing: failure)
            } else if let error {
                continuation.resume(throwing: error)
            } else if let response = done.2 {
                continuation.resume(returning: (done.1, response))
            } else {
                continuation.resume(throwing: URLError(.badServerResponse))
            }
        }
    }
}

extension Shell {
    func bounded<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try check()
        let limit = deadline
        let (stream, continuation) = AsyncStream.makeStream(of: Result<Value, Error>.self)
        let job = Task {
            do {
                continuation.yield(.success(try await work()))
            } catch {
                continuation.yield(.failure(error))
            }
        }
        let timer = Task {
            try? await Task.sleep(until: limit, clock: .continuous)
            continuation.yield(.failure(ShellStop()))
        }
        defer {
            job.cancel()
            timer.cancel()
        }
        var iterator = stream.makeAsyncIterator()
        guard let result = await iterator.next() else { throw ShellStop() }
        try check()
        return try result.get()
    }

    func requireNetwork(_ host: String) throws {
        guard permissions.network else { throw ShellError("Permission denied, this run cannot use the network", status: 126) }
        if let hosts = permissions.hosts, !hosts.contains(host.lowercased()) {
            throw ShellError("Permission denied, \(host) is not an approved address", status: 126)
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw ShellError("invalid URL", status: 3) }
        if let problem = ShellAddress.problem(with: url) { throw ShellError(problem, status: 7) }
        let host = ShellAddress.host(of: url)
        try requireNetwork(host)
        let resolve = services.resolve
        let fetch = services.fetch
        let limit = workspace.limits.responseBytes
        do {
            return try await bounded {
                if ShellAddress.bytes(of: host) == nil {
                    let addresses = await resolve(host)
                    guard !addresses.isEmpty else { throw ShellError("could not resolve host \(host)", status: 6) }
                    guard addresses.allSatisfy(ShellAddress.isPublic(address:)) else {
                        throw ShellError("\(host) points to a local or private address", status: 7)
                    }
                }
                try Task.checkCancellation()
                let (data, response) = try await fetch(request)
                guard let http = response as? HTTPURLResponse else { throw ShellError("the server answer is not HTTP", status: 52) }
                guard data.count <= limit else { throw ShellError("the response is too large", status: 63) }
                return (data, http)
            }
        } catch let error as URLError {
            throw ShellError("could not connect to \(host): \(error.localizedDescription)", status: 7)
        }
    }

    func curl(_ arguments: [String], input: String?) async throws -> ShellStreams {
        let options = try ShellCurl.parse(arguments)
        var silent = options.silent
        do {
            var body: String?
            for item in options.data {
                var value = item
                if item.hasPrefix("@") {
                    let name = String(item.dropFirst())
                    value = name == "-" ? input ?? "" : try reading(name) { try workspace.read($0) }
                    value = value.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
                }
                body = body.map { $0 + "&" + value } ?? value
                guard body?.utf8.count ?? 0 <= workspace.limits.fileBytes else { throw ShellError("the data is too large") }
            }
            guard let address = options.urls.first, options.urls.count == 1 else { throw ShellError("give one URL. Try 'curl --help'", status: 2) }
            var url = try ShellAddress.url(address)
            var method = options.method ?? (body == nil ? "GET" : "POST")
            var headers = options.headers
            for redirect in 0...5 {
                var request = URLRequest(url: url, timeoutInterval: 15)
                request.httpMethod = method
                request.httpShouldHandleCookies = false
                request.setValue("QuietGPT", forHTTPHeaderField: "User-Agent")
                if let body {
                    request.httpBody = Data(body.utf8)
                    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                }
                for header in headers { request.setValue(header.value, forHTTPHeaderField: header.name) }
                let (data, response) = try await send(request)
                if (300..<400).contains(response.statusCode), let location = response.value(forHTTPHeaderField: "Location") {
                    guard let next = URL(string: location, relativeTo: url)?.absoluteURL else { throw ShellError("invalid redirect", status: 3) }
                    guard options.follows else {
                        return ShellStreams(out: String(decoding: data, as: UTF8.self), error: silent ? "" : "curl: redirect to \(next.absoluteString), use -L to follow it\n")
                    }
                    guard redirect < 5 else { throw ShellError("too many redirects", status: 47) }
                    url = try ShellAddress.url(next.absoluteString)
                    if ShellAddress.host(of: url) != ShellAddress.host(of: request.url ?? url) { headers = [] }
                    if [301, 302, 303].contains(response.statusCode) {
                        method = "GET"
                        body = nil
                    }
                    continue
                }
                guard let text = String(data: data, encoding: .utf8) else {
                    return .failure("curl: the response is not text (\(data.count) bytes)", status: 23)
                }
                silent = true
                return ShellStreams(out: text, error: text.isEmpty && response.statusCode >= 400 ? "curl: HTTP status \(response.statusCode)\n" : "")
            }
            throw ShellError("too many redirects", status: 47)
        } catch let error as ShellError {
            guard silent else { throw error }
            return ShellStreams(status: error.status)
        }
    }
}

nonisolated struct ShellCurl: Sendable {
    var silent = false
    var follows = false
    var method: String?
    var headers: [(name: String, value: String)] = []
    var data: [String] = []
    var urls: [String] = []

    private static let longNames = ["--silent": "-s", "--location": "-L", "--request": "-X", "--header": "-H", "--data": "-d", "--show-error": "-S"]

    static func parse(_ arguments: [String]) throws -> Self {
        let parsed = try ShellArguments.parse(arguments.map { longNames[$0] ?? $0 }, command: "curl", flags: "sLS", valued: "XHd")
        var options = Self()
        options.silent = parsed.flags.contains("s") && !parsed.flags.contains("S")
        options.follows = parsed.flags.contains("L")
        options.data = parsed.values["d"] ?? []
        options.urls = parsed.operands
        if let method = parsed.values["X"]?.last {
            guard ["GET", "POST"].contains(method.uppercased()) else { throw ShellError("curl: only GET and POST are supported", status: 2) }
            options.method = method.uppercased()
        }
        options.headers = try (parsed.values["H"] ?? []).map { header in
            guard let colon = header.firstIndex(of: ":"), !header.contains(where: \.isNewline) else { throw ShellError("curl: a header must look like 'Name: value'", status: 2) }
            let name = header[..<colon].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }) else {
                throw ShellError("curl: invalid header name", status: 2)
            }
            guard !["cookie", "host", "content-length", "connection", "proxy-authorization", "transfer-encoding"].contains(name.lowercased()) else {
                throw ShellError("curl: the header \(name) is not allowed", status: 2)
            }
            return (name, header[header.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        return options
    }
}
