# Codex Task Checklist

## Safety and baseline

- [x] Read all of `GOAL.md`.
- [x] Inspect initial Git status and recent commits.
- [x] Preserve the staged `.gitignore` user change.
- [x] Create a feature branch.
- [x] Inspect the complete repository and current architecture.
- [x] Run all existing tests before implementation (no repository-owned test suite exists).
- [x] Confirm existing FastAPI development server still starts.
- [x] Confirm existing Vite frontend still builds.
- [x] Confirm browser development keeps its API behavior and automated `http://localhost:8000` default test.

## Desktop backend and static frontend

- [x] Add dedicated source/frozen desktop backend entry point.
- [x] Bind only to `127.0.0.1` on a safely selected ephemeral port.
- [x] Emit machine-readable readiness JSON and retain `/health`.
- [x] Add clean SIGTERM/parent-death handling and useful file logging.
- [x] Resolve resources without relying on the current working directory.
- [x] Prevent duplicate unmanaged backend processes and report startup failures.
- [x] Serve built React assets and SPA fallback only in desktop mode.
- [x] Preserve `/api/*`, `/health`, browser root behavior, and frontend browser development behavior after changes.
- [x] Make desktop frontend API same-origin with explicit override support.
- [x] Add automated tests for frontend API configuration and desktop backend behavior.

## FFmpeg and licensing

- [x] Add ordered FFmpeg resolution: explicit argument, desktop env, frozen resource, system PATH.
- [x] Preserve existing CLI/development FFmpeg behavior.
- [x] Pin an architecture-compatible FFmpeg provider, version, checksum, source, and license.
- [x] Bundle executable FFmpeg with correct permissions and architecture.
- [x] Verify bundled FFmpeg inside the app with a minimal GUI-like `PATH`.
- [x] Sign bundled FFmpeg correctly.
- [x] Add and package `THIRD_PARTY_NOTICES.md` with required notices.

## Python sidecar packaging

- [x] Pin packaging-specific Python/backend/PyInstaller dependencies for the arm64 MLX profile.
- [x] Add and prove a reproducible, narrowed PyInstaller onedir spec/hooks build.
- [x] Include required FastAPI, MLX/Whisper, native libraries, tokenizer/CA assets, and app modules.
- [x] Exclude model checkpoints, Torch, faster-whisper/CTranslate2, and build-only content from arm64 output.
- [x] Package a proof backend independent of system Python, Conda, Homebrew, and project virtualenvs.
- [x] Configure persistent app support/model/cache/log/work directories.
- [x] Verify packaged backend from outside the repo with minimal `PATH`.
- [x] Smoke-test `/health`, `/api/hardware`, and `/api/models`.

## Native macOS app

- [x] Create proper Xcode macOS project under `macos/` targeting the verified macOS 26.0 minimum.
- [x] Add SwiftUI app entry point, loading/error views, WKWebView, and app menus.
- [x] Implement responsive native backend process supervisor.
- [x] Set backend environment, directories, cache paths, FFmpeg path, and logs.
- [x] Parse readiness, poll health with bounded timeout, support Retry/Open Logs/Quit.
- [x] Retain/terminate/escalate backend process cleanly without zombies or duplicates.
- [x] Handle normal quit, window close/reopen, activation, relaunch, and backend exit.
- [x] Restrict WKWebView internal navigation and redirects to the exact loopback app origin.
- [x] Open safe external links in the default browser and reject unsafe schemes.
- [x] Restrict developer tools to Debug builds.
- [x] Preserve drag-and-drop, media playback, and required JavaScript behavior.
- [x] Implement native `NSOpenPanel` media selection through WebKit.
- [x] Implement native `NSSavePanel` SRT/VTT saving with meaningful filenames.
- [x] Add File/View/Help/About menus and diagnostic folder actions.
- [x] Add user-facing first-model-download/offline-cache information.
- [x] Generate a proper multi-size macOS AppIcon asset catalog.
- [x] Add minimal Info.plist configuration and empty final entitlements with base injection disabled.

## Build, signing, notarization, and DMG

- [x] Add and successfully run a reproducible end-to-end macOS build script.
- [x] Add and verify the project-local build-and-run entry point and Codex Run action.
- [x] Verify host architecture and supported toolchains with clear failures.
- [x] Build frontend in desktop mode without shipping Node.js or `node_modules`.
- [x] Build/package backend and verify it before native app build.
- [x] Embed frontend, backend, FFmpeg, notices, and licenses in `.app` resources.
- [x] Verify nested architectures and dynamic library references.
- [x] Implement explicit nested signing plus outer app signing.
- [x] Support ad-hoc and environment-provided Developer ID signing.
- [x] Implement `notarytool` submission and stapling without committed credentials.
- [x] Create standard DMG containing app plus Applications symlink using `hdiutil`.
- [x] Produce host-architecture `LatticeScribe-<version>-<arch>.dmg` under `dist/macos/`.
- [x] Generate SHA-256 checksum and artifact summary.

## Acceptance testing

- [x] Packaged app opens without Terminal or separate browser.
- [x] Native loading view appears and React UI loads after backend health succeeds.
- [x] Backend listens only on loopback and no orphan remains after quit.
- [x] Retry and window lifecycle do not spawn duplicate backends.
- [ ] Backend failure shows native error actions.
- [ ] File selection and drag-and-drop work for spaces, Unicode, and long paths.
- [x] Complete a real source-mode local transcription using the Apple Silicon MLX route.
- [x] Verify packaged API upload, FFmpeg extraction, cached model loading, progress, WAV preview, transcript, SRT, and VTT.
- [ ] Verify SRT and VTT native save dialogs and saved content.
- [x] Verify cached models persist after relaunch and weights are absent from DMG.
- [x] Run `codesign --verify`, `spctl`, `file`/`lipo`, and `otool` checks (record expected ad-hoc Gatekeeper rejection).
- [x] Run notarization verification if credentials are available (credentials unavailable; prerequisite handling verified).
- [x] Report actual `.app` and `.dmg` sizes and largest bundle contents.
- [x] Remove safe build-only caches/tests/headers/metadata without breaking licenses or runtime.

## Documentation and completion

- [x] Add comprehensive `docs/macos-app.md`.
- [x] Add main README macOS app/install/first-run/architecture/build documentation additively.
- [x] Update translated READMEs where practical or record the remaining translation task.
- [x] Record exact Python, PyInstaller, Node, npm, Xcode, SDK, FFmpeg, architecture, and target versions.
- [x] Keep `CODEX_PROGRESS.md` accurate after every milestone/risky operation.
- [x] Commit completed work when safe without absorbing unrelated user changes.
- [x] Provide final 20-part report with exact `.app`/`.dmg` paths and honest limitations.
