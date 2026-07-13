import AppKit
import Darwin
import Foundation

@MainActor
final class BackendSupervisor: ObservableObject {
    @Published private(set) var phase: StartupPhase = .idle

    let directories: AppDirectories

    private let bundle: Bundle
    private let sourceEnvironment: [String: String]
    private var logger: AppLogger?
    private var process: Process?
    private var currentGeneration: UUID?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var stdoutBuffer = Data()
    private var stderrBuffer = Data()
    private var diagnosticTail: [String] = []
    private var startupTimeoutTask: Task<Void, Never>?
    private var healthTask: Task<Void, Never>?
    private var isRetrying = false

    init(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        directories: AppDirectories = .standard()
    ) {
        self.bundle = bundle
        sourceEnvironment = environment
        self.directories = directories
    }

    var isReady: Bool { phase.isReady }

    func startIfNeeded() {
        guard !isRetrying else { return }
        // A freshly launched Process can briefly report isRunning == false even
        // though it is already retained and transitioning to the running state.
        // Treat any retained process as authoritative so AppDelegate startup and
        // the first SwiftUI onAppear cannot race into two sidecar launches.
        guard process == nil else { return }

        cleanupProcessReferences()
        phase = .starting(message: "Preparing your private local workspace…")
        diagnosticTail.removeAll(keepingCapacity: true)

        do {
            try directories.prepare()
        } catch {
            phase = .failed(
                BackendFailure(
                    title: "LatticeScribe could not prepare its folders.",
                    summary: "Check that your user Library folder is writable, then try again.",
                    diagnosticHint: error.localizedDescription
                )
            )
            return
        }

        let logger = AppLogger(fileURL: directories.logFile)
        self.logger = logger
        logger.write("Starting LatticeScribe desktop session (app PID \(ProcessInfo.processInfo.processIdentifier)).")

        guard let backendURL = BackendResourceLocator.backendExecutable(
            bundle: bundle,
            environment: sourceEnvironment
        ) else {
            failWithoutProcess(
                title: "The transcription service is missing.",
                summary: "This app bundle does not contain a runnable backend. Reinstall LatticeScribe from a complete release.",
                diagnostic: "Expected Contents/Resources/backend/latticescribe_backend/latticescribe_backend or \(BackendResourceLocator.backendOverrideVariable)."
            )
            return
        }

        guard let ffmpegURL = BackendResourceLocator.ffmpegExecutable(
            bundle: bundle,
            environment: sourceEnvironment
        ) else {
            failWithoutProcess(
                title: "The bundled media engine is missing.",
                summary: "LatticeScribe needs its bundled FFmpeg executable. Reinstall the application from a complete release.",
                diagnostic: "Expected Contents/Resources/ffmpeg/ffmpeg or \(BackendResourceLocator.ffmpegOverrideVariable)."
            )
            return
        }

        let generation = UUID()
        currentGeneration = generation
        phase = .starting(message: "Starting the local transcription engine…")

        let stdout = Pipe()
        let stderr = Pipe()
        stdoutPipe = stdout
        stderrPipe = stderr
        stdoutBuffer.removeAll(keepingCapacity: true)
        stderrBuffer.removeAll(keepingCapacity: true)

        let child = Process()
        child.executableURL = backendURL
        child.currentDirectoryURL = directories.work
        child.standardOutput = stdout
        child.standardError = stderr
        child.environment = backendEnvironment(ffmpegURL: ffmpegURL)

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor [weak self] in
                self?.consume(data, fromStandardError: false, generation: generation)
            }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor [weak self] in
                self?.consume(data, fromStandardError: true, generation: generation)
            }
        }
        child.terminationHandler = { [weak self] terminatedProcess in
            Task { @MainActor [weak self] in
                self?.processDidTerminate(terminatedProcess, generation: generation)
            }
        }

        process = child
        do {
            try child.run()
            logger.write("Backend sidecar launched (PID \(child.processIdentifier)).")
            scheduleStartupTimeout(for: generation)
        } catch {
            process = nil
            currentGeneration = nil
            cleanupPipes()
            failWithoutProcess(
                title: "The transcription service could not start.",
                summary: "LatticeScribe could not launch its local backend. Open the logs for technical details.",
                diagnostic: error.localizedDescription
            )
        }
    }

    func retry() {
        guard !isRetrying else { return }
        isRetrying = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.stopAndWait()
            self.isRetrying = false
            self.startIfNeeded()
        }
    }

    func openLogsFolder() {
        try? directories.prepare()
        NSWorkspace.shared.open(directories.logs)
    }

    func openApplicationSupportFolder() {
        try? directories.prepare()
        NSWorkspace.shared.open(directories.applicationSupport)
    }

    func shutdownForApplicationTermination() {
        startupTimeoutTask?.cancel()
        healthTask?.cancel()

        guard let process else {
            cleanupProcessReferences()
            logger?.flush()
            return
        }

        process.terminationHandler = nil
        if process.isRunning {
            logger?.write("Application is quitting; terminating backend PID \(process.processIdentifier).")
            process.terminate()
            let deadline = Date().addingTimeInterval(1.5)
            while process.isRunning && Date() < deadline {
                usleep(50_000)
            }
            if process.isRunning {
                logger?.write("Backend did not exit after SIGTERM; sending SIGKILL.", level: .error)
                Darwin.kill(process.processIdentifier, SIGKILL)
            }
            process.waitUntilExit()
        }

        if let generation = currentGeneration {
            drainAndFlushPipesAfterExit(generation: generation)
        }
        self.process = nil
        currentGeneration = nil
        cleanupPipes()
        logger?.write("Desktop session stopped cleanly.")
        logger?.flush()
    }

    func backendEnvironment(ffmpegURL: URL) -> [String: String] {
        var environment = sourceEnvironment
        let resources = bundle.resourceURL
        let bundledFrontend = resources?.appendingPathComponent("frontend", isDirectory: true)
        let sourceFrontend = sourceEnvironment["LATTICESCRIBE_FRONTEND_DIR"].flatMap {
            validatedFrontendDirectory(URL(fileURLWithPath: $0, isDirectory: true))
        }
        let frontend = sourceFrontend ?? bundledFrontend
        let ffmpegDirectory = ffmpegURL.deletingLastPathComponent().path

        environment["PATH"] = "\(ffmpegDirectory):/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PYTHONUNBUFFERED"] = "1"
        environment["LATTICESCRIBE_DESKTOP"] = "1"
        environment["LATTICESCRIBE_DESKTOP_MODE"] = "1"
        environment["LATTICESCRIBE_PARENT_PID"] = String(ProcessInfo.processInfo.processIdentifier)
        environment["LATTICESCRIBE_FFMPEG_PATH"] = ffmpegURL.path
        environment["LATTICESCRIBE_APP_SUPPORT_DIR"] = directories.applicationSupport.path
        environment["LATTICESCRIBE_MODELS_DIR"] = directories.models.path
        environment["LATTICESCRIBE_MODEL_DIR"] = directories.models.path
        environment["LATTICESCRIBE_CACHE_DIR"] = directories.cache.path
        environment["LATTICESCRIBE_WORK_DIR"] = directories.work.path
        environment["LATTICESCRIBE_LOG_DIR"] = directories.logs.path
        environment["LATTICESCRIBE_LOG_FILE"] = directories.logFile.path
        environment["TRANSCRIPTION_WORK_DIR"] = directories.work.path
        environment["TRANSCRIPTION_MODEL_REGISTRY_PATH"] = directories.modelRegistry.path
        environment["HF_HOME"] = directories.huggingFaceCache.path
        environment["HUGGINGFACE_HUB_CACHE"] = directories.huggingFaceCache
            .appendingPathComponent("hub", isDirectory: true).path
        environment["HF_HUB_CACHE"] = directories.huggingFaceCache
            .appendingPathComponent("hub", isDirectory: true).path
        environment["XDG_CACHE_HOME"] = directories.cache.path
        environment["NUMBA_CACHE_DIR"] = directories.numbaCache.path
        // The packaged runtime intentionally excludes Numba's OpenMP/TBB pools
        // and libomp. Never allow an inherited shell setting to select them.
        environment["NUMBA_THREADING_LAYER"] = "workqueue"
        environment["TMPDIR"] = directories.work.path
        environment.removeValue(forKey: "LATTICESCRIBE_FRONTEND_DIR")
        environment.removeValue(forKey: "LATTICESCRIBE_RESOURCES_DIR")
        if let frontend {
            environment["LATTICESCRIBE_FRONTEND_DIR"] = frontend.path
        }
        if let resources {
            environment["LATTICESCRIBE_RESOURCES_DIR"] = resources.path
        }
        return environment
    }

    private func validatedFrontendDirectory(_ candidate: URL) -> URL? {
        let standardized = candidate.standardizedFileURL
        let index = standardized.appendingPathComponent("index.html", isDirectory: false)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              FileManager.default.fileExists(atPath: index.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return nil
        }
        return standardized
    }

    private func scheduleStartupTimeout(for generation: UUID) {
        startupTimeoutTask?.cancel()
        startupTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, self.currentGeneration == generation else { return }
            self.failActiveProcess(
                title: "The transcription engine took too long to start.",
                summary: "LatticeScribe stopped waiting after 45 seconds. Retry, or open the logs to inspect the startup diagnostics.",
                diagnostic: self.recentDiagnostics
            )
        }
    }

    private func consume(_ data: Data, fromStandardError: Bool, generation: UUID) {
        guard generation == currentGeneration else { return }
        if fromStandardError {
            stderrBuffer.append(data)
            consumeCompleteLines(in: &stderrBuffer, isStandardError: true, generation: generation)
        } else {
            stdoutBuffer.append(data)
            consumeCompleteLines(in: &stdoutBuffer, isStandardError: false, generation: generation)
        }
    }

    private func consumeCompleteLines(
        in buffer: inout Data,
        isStandardError: Bool,
        generation: UUID
    ) {
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.prefix(upTo: newline)
            let next = buffer.index(after: newline)
            buffer.removeSubrange(..<next)
            guard var line = String(data: lineData, encoding: .utf8) else { continue }
            if line.last == "\r" { line.removeLast() }
            handleBackendLine(line, isStandardError: isStandardError, generation: generation)
        }
    }

    private func handleBackendLine(_ line: String, isStandardError: Bool, generation: UUID) {
        guard generation == currentGeneration else { return }
        guard !line.isEmpty else { return }

        logger?.write("backend \(isStandardError ? "stderr" : "stdout"): \(line)", level: isStandardError ? .error : .info)
        if isStandardError {
            diagnosticTail.append(line)
            if diagnosticTail.count > 24 {
                diagnosticTail.removeFirst(diagnosticTail.count - 24)
            }
        }

        guard !isStandardError,
              let data = line.data(using: .utf8),
              let readiness = try? JSONDecoder().decode(ReadinessEvent.self, from: data),
              readiness.event == "ready" else {
            return
        }

        guard let baseURL = readiness.baseURL else {
            failActiveProcess(
                title: "The transcription service reported an unsafe address.",
                summary: "For privacy, LatticeScribe only accepts a backend bound to 127.0.0.1.",
                diagnostic: line
            )
            return
        }
        beginHealthCheck(baseURL: baseURL, generation: generation)
    }

    private func beginHealthCheck(baseURL: URL, generation: UUID) {
        guard healthTask == nil, currentGeneration == generation else { return }
        phase = .starting(message: "Verifying the private local connection…")
        logger?.write("Backend readiness received at \(baseURL.absoluteString); checking /health.")

        guard let origin = LoopbackOrigin(baseURL: baseURL) else {
            failActiveProcess(
                title: "The transcription service reported an unsafe address.",
                summary: "For privacy, LatticeScribe only accepts a backend bound to 127.0.0.1.",
                diagnostic: baseURL.absoluteString
            )
            return
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 1.5
        configuration.timeoutIntervalForResource = 2
        let redirectDelegate = ExactLoopbackRedirectDelegate(origin: origin)
        let session = URLSession(
            configuration: configuration,
            delegate: redirectDelegate,
            delegateQueue: nil
        )

        healthTask = Task { @MainActor [weak self] in
            var lastError = "The health endpoint did not return status ok."
            for _ in 0..<32 {
                guard !Task.isCancelled, let self, self.currentGeneration == generation else {
                    session.invalidateAndCancel()
                    return
                }
                do {
                    let healthURL = baseURL.appendingPathComponent("health", isDirectory: false)
                    var request = URLRequest(url: healthURL)
                    request.httpMethod = "GET"
                    request.timeoutInterval = 1.5
                    let (data, response) = try await session.data(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw HealthCheckError.invalidResponse
                    }
                    guard let finalURL = http.url, origin.contains(finalURL) else {
                        throw HealthCheckError.redirectedAwayFromLoopback
                    }
                    let health = try JSONDecoder().decode(HealthResponse.self, from: data)
                    if http.statusCode == 200, health.status.lowercased() == "ok" {
                        session.finishTasksAndInvalidate()
                        self.markReady(baseURL: baseURL, generation: generation)
                        return
                    }
                    lastError = "Health check returned HTTP \(http.statusCode)."
                } catch {
                    lastError = error.localizedDescription
                }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            session.invalidateAndCancel()
            guard let self, self.currentGeneration == generation else { return }
            self.failActiveProcess(
                title: "The local transcription service did not become healthy.",
                summary: "LatticeScribe could not verify its private backend connection. Retry, or open the logs for details.",
                diagnostic: lastError
            )
        }
    }

    private func markReady(baseURL: URL, generation: UUID) {
        guard generation == currentGeneration else { return }
        startupTimeoutTask?.cancel()
        startupTimeoutTask = nil
        healthTask = nil
        phase = .ready(baseURL: baseURL)
        logger?.write("Backend health check succeeded; displaying the local interface.")
    }

    private func processDidTerminate(_ terminatedProcess: Process, generation: UUID) {
        guard generation == currentGeneration else { return }
        drainAndFlushPipesAfterExit(generation: generation)
        process = nil
        currentGeneration = nil
        startupTimeoutTask?.cancel()
        healthTask?.cancel()
        cleanupPipes()

        let status = terminatedProcess.terminationStatus
        logger?.write("Backend exited unexpectedly with status \(status).", level: .error)
        phase = .failed(
            BackendFailure(
                title: "The local transcription service stopped.",
                summary: "The interface was disconnected because the backend exited. Retry to start a fresh local session.",
                diagnosticHint: recentDiagnostics.isEmpty ? "Exit status \(status)" : recentDiagnostics
            )
        )
    }

    private func failWithoutProcess(title: String, summary: String, diagnostic: String?) {
        logger?.write("\(title) \(diagnostic ?? "")", level: .error)
        logger?.flush()
        phase = .failed(BackendFailure(title: title, summary: summary, diagnosticHint: diagnostic))
    }

    private func failActiveProcess(title: String, summary: String, diagnostic: String?) {
        logger?.write("\(title) \(diagnostic ?? "")", level: .error)
        phase = .failed(BackendFailure(title: title, summary: summary, diagnosticHint: diagnostic))
        startupTimeoutTask?.cancel()
        healthTask?.cancel()
        if let generation = currentGeneration {
            flushBufferedPartialLines(generation: generation)
        }
        let child = process
        process = nil
        currentGeneration = nil
        cleanupPipes()
        guard let child, child.isRunning else { return }
        child.terminate()
        forceKillLater(process: child)
        logger?.flush()
    }

    private func stopAndWait() async {
        startupTimeoutTask?.cancel()
        healthTask?.cancel()
        startupTimeoutTask = nil
        healthTask = nil
        currentGeneration = nil
        let child = process
        process = nil
        cleanupPipes()
        guard let child, child.isRunning else { return }

        child.terminationHandler = nil
        child.terminate()
        for _ in 0..<20 where child.isRunning {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if child.isRunning {
            Darwin.kill(child.processIdentifier, SIGKILL)
            for _ in 0..<10 where child.isRunning {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    private func forceKillLater(process: Process) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
            if process.isRunning {
                Darwin.kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    private func cleanupProcessReferences() {
        if let process, !process.isRunning {
            self.process = nil
        }
        startupTimeoutTask?.cancel()
        healthTask?.cancel()
        startupTimeoutTask = nil
        healthTask = nil
        currentGeneration = nil
        cleanupPipes()
    }

    private func cleanupPipes() {
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        stdoutPipe = nil
        stderrPipe = nil
        stdoutBuffer.removeAll(keepingCapacity: false)
        stderrBuffer.removeAll(keepingCapacity: false)
    }

    private func drainAndFlushPipesAfterExit(generation: UUID) {
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil

        if let handle = stdoutPipe?.fileHandleForReading {
            let remainder = handle.readDataToEndOfFile()
            if !remainder.isEmpty {
                consume(remainder, fromStandardError: false, generation: generation)
            }
        }
        if let handle = stderrPipe?.fileHandleForReading {
            let remainder = handle.readDataToEndOfFile()
            if !remainder.isEmpty {
                consume(remainder, fromStandardError: true, generation: generation)
            }
        }
        flushBufferedPartialLines(generation: generation)
    }

    private func flushBufferedPartialLines(generation: UUID) {
        flushPartialLine(in: &stdoutBuffer, isStandardError: false, generation: generation)
        flushPartialLine(in: &stderrBuffer, isStandardError: true, generation: generation)
    }

    private func flushPartialLine(
        in buffer: inout Data,
        isStandardError: Bool,
        generation: UUID
    ) {
        guard !buffer.isEmpty else { return }
        let data = buffer
        buffer.removeAll(keepingCapacity: true)
        guard var line = String(data: data, encoding: .utf8) else { return }
        while line.last == "\n" || line.last == "\r" {
            line.removeLast()
        }
        handleBackendLine(line, isStandardError: isStandardError, generation: generation)
    }

    private var recentDiagnostics: String {
        diagnosticTail.suffix(8).joined(separator: "\n")
    }
}

private enum HealthCheckError: LocalizedError {
    case invalidResponse
    case redirectedAwayFromLoopback

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "The health endpoint returned an invalid response."
        case .redirectedAwayFromLoopback:
            return "The health check attempted to leave the loopback origin."
        }
    }
}
