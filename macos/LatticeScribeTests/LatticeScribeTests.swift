import Foundation
import XCTest
@testable import LatticeScribe

final class StartupProtocolTests: XCTestCase {
    func testReadinessAcceptsOnlyExplicitIPv4LoopbackPort() throws {
        let accepted = try JSONDecoder().decode(
            ReadinessEvent.self,
            from: Data(#"{"event":"ready","host":"127.0.0.1","port":54321}"#.utf8)
        )
        XCTAssertEqual(accepted.baseURL, URL(string: "http://127.0.0.1:54321"))

        let localhost = ReadinessEvent(event: "ready", host: "localhost", port: 54321)
        let wildcard = ReadinessEvent(event: "ready", host: "0.0.0.0", port: 54321)
        let invalidPort = ReadinessEvent(event: "ready", host: "127.0.0.1", port: 0)
        XCTAssertNil(localhost.baseURL)
        XCTAssertNil(wildcard.baseURL)
        XCTAssertNil(invalidPort.baseURL)
    }

    func testStartupPhaseReportsOnlyReadyCaseAsReady() {
        XCTAssertFalse(StartupPhase.idle.isReady)
        XCTAssertFalse(StartupPhase.starting(message: "Starting").isReady)
        XCTAssertFalse(
            StartupPhase.failed(
                BackendFailure(title: "Failure", summary: "Summary", diagnosticHint: nil)
            ).isReady
        )
        XCTAssertTrue(
            StartupPhase.ready(baseURL: URL(string: "http://127.0.0.1:9000")!).isReady
        )
    }
}

final class LoopbackSecurityTests: XCTestCase {
    private let baseURL = URL(string: "http://127.0.0.1:54321")!

    func testOriginRequiresExactSchemeHostAndPort() throws {
        let origin = try XCTUnwrap(LoopbackOrigin(baseURL: baseURL))
        XCTAssertTrue(origin.contains(URL(string: "http://127.0.0.1:54321/api/models")!))
        XCTAssertFalse(origin.contains(URL(string: "http://localhost:54321/api/models")!))
        XCTAssertFalse(origin.contains(URL(string: "http://127.0.0.1:54322/api/models")!))
        XCTAssertFalse(origin.contains(URL(string: "https://127.0.0.1:54321/api/models")!))
        XCTAssertFalse(origin.contains(URL(string: "http://user@127.0.0.1:54321/api/models")!))
    }

    func testSubtitleRequestStaysLocalAndSanitizesFilename() throws {
        let origin = try XCTUnwrap(LoopbackOrigin(baseURL: baseURL))
        let local = URL(
            string: "http://127.0.0.1:54321/api/download/task-123?format=srt"
        )!
        let request = try XCTUnwrap(
            SubtitleDownloadRequest(
                url: local,
                originalFilename: "My: Clip 中文.mov",
                origin: origin
            )
        )
        XCTAssertEqual(request.format, "srt")
        XCTAssertEqual(request.suggestedFilename, "My- Clip 中文.srt")

        XCTAssertNil(
            SubtitleDownloadRequest(
                url: URL(string: "http://127.0.0.1:54322/api/download/task?format=srt")!,
                originalFilename: nil,
                origin: origin
            )
        )
        XCTAssertNil(
            SubtitleDownloadRequest(
                url: URL(string: "http://127.0.0.1:54321/api/download/task?format=txt")!,
                originalFilename: nil,
                origin: origin
            )
        )
    }

    func testRedirectDelegateRejectsOriginChanges() throws {
        let origin = try XCTUnwrap(LoopbackOrigin(baseURL: baseURL))
        let delegate = ExactLoopbackRedirectDelegate(origin: origin)
        let configuration = URLSessionConfiguration.ephemeral
        let session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }

        let task = session.dataTask(with: baseURL)
        let response = try XCTUnwrap(
            HTTPURLResponse(
                url: baseURL,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": "/health"]
            )
        )

        var accepted: URLRequest?
        delegate.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: URLRequest(
                url: URL(string: "http://127.0.0.1:54321/health")!
            )
        ) { accepted = $0 }
        XCTAssertEqual(accepted?.url, URL(string: "http://127.0.0.1:54321/health"))

        var rejected: URLRequest?
        delegate.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: URL(string: "https://example.com/health")!)
        ) { rejected = $0 }
        XCTAssertNil(rejected)
    }
}

final class ResourceAndDirectoryTests: XCTestCase {
    @MainActor
    func testAppDelegateInstancesShareOneProcessSupervisor() {
        let first = AppDelegate()
        let second = AppDelegate()

        XCTAssertTrue(first.supervisor === second.supervisor)
    }

    @MainActor
    func testRepeatedStartWhileProcessIsRetainedLaunchesOnlyOneSidecar() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("LatticeScribeStartGuard-\(UUID().uuidString)", isDirectory: true)
        let launchCount = root.appendingPathComponent("launch-count.txt", isDirectory: false)
        let backend = root.appendingPathComponent("test-backend.sh", isDirectory: false)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try """
        #!/bin/sh
        printf 'launch\\n' >> "$LATTICESCRIBE_TEST_COUNT_FILE"
        sleep 5
        """.write(to: backend, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backend.path)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }

        let support = root.appendingPathComponent("Support", isDirectory: true)
        let models = support.appendingPathComponent("Models", isDirectory: true)
        let cache = root.appendingPathComponent("Cache", isDirectory: true)
        let work = cache.appendingPathComponent("Work", isDirectory: true)
        let logs = root.appendingPathComponent("Logs", isDirectory: true)
        let directories = AppDirectories(
            applicationSupport: support,
            models: models,
            cache: cache,
            huggingFaceCache: models.appendingPathComponent("HuggingFace", isDirectory: true),
            work: work,
            logs: logs,
            logFile: logs.appendingPathComponent("LatticeScribe.log", isDirectory: false),
            modelRegistry: support.appendingPathComponent("models.json", isDirectory: false)
        )
        let supervisor = BackendSupervisor(
            bundle: .main,
            environment: [
                BackendResourceLocator.backendOverrideVariable: backend.path,
                BackendResourceLocator.ffmpegOverrideVariable: backend.path,
                "LATTICESCRIBE_TEST_COUNT_FILE": launchCount.path,
            ],
            directories: directories
        )
        defer { supervisor.shutdownForApplicationTermination() }

        supervisor.startIfNeeded()
        supervisor.startIfNeeded()

        let deadline = Date().addingTimeInterval(2)
        while !FileManager.default.fileExists(atPath: launchCount.path), Date() < deadline {
            usleep(25_000)
        }

        let launches = try String(contentsOf: launchCount, encoding: .utf8)
            .split(separator: "\n")
        XCTAssertEqual(launches.count, 1)
    }

    func testStandardDirectoriesKeepPersistentModelsAndHuggingFaceCacheTogether() {
        let directories = AppDirectories.standard()
        XCTAssertEqual(
            directories.huggingFaceCache,
            directories.models.appendingPathComponent("HuggingFace", isDirectory: true)
        )
        XCTAssertTrue(directories.work.path.contains("/Library/Caches/LatticeScribe/Work"))
        XCTAssertEqual(
            directories.numbaCache,
            directories.cache.appendingPathComponent("Numba", isDirectory: true)
        )
        XCTAssertTrue(directories.logFile.path.contains("/Library/Logs/LatticeScribe/"))
    }

    func testResourceOverrideMustBeExecutable() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("LatticeScribeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }

        let backend = root.appendingPathComponent("backend", isDirectory: false)
        XCTAssertTrue(FileManager.default.createFile(atPath: backend.path, contents: Data()))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backend.path)

        let located = BackendResourceLocator.backendExecutable(
            bundle: .main,
            environment: [BackendResourceLocator.backendOverrideVariable: backend.path]
        )
        XCTAssertEqual(located, backend.standardizedFileURL)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backend.path)
        XCTAssertNil(
            BackendResourceLocator.backendExecutable(
                bundle: .main,
                environment: [BackendResourceLocator.backendOverrideVariable: backend.path]
            )
        )
    }

    @MainActor
    func testBackendEnvironmentUsesStableDesktopPathsAndValidFrontendOverride() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("LatticeScribeEnvironment-\(UUID().uuidString)", isDirectory: true)
        let support = root.appendingPathComponent("Support", isDirectory: true)
        let models = support.appendingPathComponent("Models", isDirectory: true)
        let cache = root.appendingPathComponent("Cache", isDirectory: true)
        let work = cache.appendingPathComponent("Work", isDirectory: true)
        let logs = root.appendingPathComponent("Logs", isDirectory: true)
        let frontend = root.appendingPathComponent("frontend", isDirectory: true)
        try FileManager.default.createDirectory(at: frontend, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(
            to: frontend.appendingPathComponent("index.html", isDirectory: false)
        )
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }

        let directories = AppDirectories(
            applicationSupport: support,
            models: models,
            cache: cache,
            huggingFaceCache: models.appendingPathComponent("HuggingFace", isDirectory: true),
            work: work,
            logs: logs,
            logFile: logs.appendingPathComponent("LatticeScribe.log", isDirectory: false),
            modelRegistry: support.appendingPathComponent("models.json", isDirectory: false)
        )
        let supervisor = BackendSupervisor(
            bundle: .main,
            environment: ["LATTICESCRIBE_FRONTEND_DIR": frontend.path],
            directories: directories
        )
        let environment = supervisor.backendEnvironment(
            ffmpegURL: root.appendingPathComponent("ffmpeg/ffmpeg", isDirectory: false)
        )

        XCTAssertEqual(environment["LATTICESCRIBE_DESKTOP_MODE"], "1")
        XCTAssertEqual(environment["LATTICESCRIBE_MODEL_DIR"], models.path)
        XCTAssertEqual(environment["LATTICESCRIBE_MODELS_DIR"], models.path)
        XCTAssertEqual(environment["HF_HOME"], directories.huggingFaceCache.path)
        XCTAssertEqual(environment["NUMBA_CACHE_DIR"], directories.numbaCache.path)
        XCTAssertEqual(environment["NUMBA_THREADING_LAYER"], "workqueue")
        XCTAssertEqual(environment["LATTICESCRIBE_FRONTEND_DIR"], frontend.path)
        XCTAssertEqual(
            environment["LATTICESCRIBE_RESOURCES_DIR"],
            Bundle.main.resourceURL?.path
        )
    }
}
