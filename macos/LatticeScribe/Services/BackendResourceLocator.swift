import Foundation

enum BackendResourceLocator {
    static let backendOverrideVariable = "LATTICESCRIBE_BACKEND_EXECUTABLE"
    static let ffmpegOverrideVariable = "LATTICESCRIBE_FFMPEG_PATH"

    static func backendCandidates(
        resourceURL: URL?,
        environment: [String: String]
    ) -> [URL] {
        var candidates: [URL] = []
        #if DEBUG
        if let override = environment[backendOverrideVariable], !override.isEmpty {
            candidates.append(URL(fileURLWithPath: override).standardizedFileURL)
        }
        #endif
        if let resources = resourceURL {
            candidates.append(
                resources.appendingPathComponent(
                    "backend/latticescribe_backend/latticescribe_backend",
                    isDirectory: false
                )
            )
            candidates.append(
                resources.appendingPathComponent("backend/latticescribe_backend", isDirectory: false)
            )
            candidates.append(
                resources.appendingPathComponent("backend/LatticeScribeBackend", isDirectory: false)
            )
            candidates.append(
                resources.appendingPathComponent(
                    "latticescribe_backend/latticescribe_backend",
                    isDirectory: false
                )
            )
            candidates.append(resources.appendingPathComponent("latticescribe_backend", isDirectory: false))
        }
        return candidates
    }

    static func ffmpegCandidates(
        resourceURL: URL?,
        environment: [String: String]
    ) -> [URL] {
        var candidates: [URL] = []
        #if DEBUG
        if let override = environment[ffmpegOverrideVariable], !override.isEmpty {
            candidates.append(URL(fileURLWithPath: override).standardizedFileURL)
        }
        #endif
        if let resources = resourceURL {
            candidates.append(resources.appendingPathComponent("ffmpeg/ffmpeg", isDirectory: false))
            candidates.append(resources.appendingPathComponent("ffmpeg", isDirectory: false))
        }
        return candidates
    }

    static func backendExecutable(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        firstExecutable(
            in: backendCandidates(resourceURL: bundle.resourceURL, environment: environment),
            fileManager: fileManager
        )
    }

    static func ffmpegExecutable(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        firstExecutable(
            in: ffmpegCandidates(resourceURL: bundle.resourceURL, environment: environment),
            fileManager: fileManager
        )
    }

    private static func firstExecutable(in candidates: [URL], fileManager: FileManager) -> URL? {
        candidates.first { candidate in
            var isDirectory: ObjCBool = false
            return fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory)
                && !isDirectory.boolValue
                && fileManager.isExecutableFile(atPath: candidate.path)
        }
    }
}
