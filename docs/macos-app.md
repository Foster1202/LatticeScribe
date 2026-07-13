# LatticeScribe for macOS

This document describes the additive native macOS distribution target. The existing FastAPI and React/Vite browser application remains supported and is not replaced by the desktop app.

## What the desktop app contains

The release is a normal macOS application bundle with no Electron, Chromium, Node.js, Homebrew, system Python, or system FFmpeg dependency:

```text
LatticeScribe.app
└── Contents
    ├── MacOS/LatticeScribe                 # SwiftUI/AppKit executable
    └── Resources
        ├── frontend/                       # Vite production output
        ├── backend/latticescribe_backend/  # PyInstaller onedir sidecar
        ├── ffmpeg/ffmpeg                   # pinned arm64 LGPL build
        ├── THIRD_PARTY_NOTICES.md
        └── Licenses/                       # Python/runtime and FFmpeg notices
```

At launch, the Swift app creates private per-user directories and starts the bundled backend with `Process`. The sidecar safely reserves an ephemeral port, binds only to `127.0.0.1`, prints a JSON readiness event, and serves both the existing `/api/*` API and the desktop Vite bundle. The app verifies `GET /health` before it replaces the native loading view with a `WKWebView` pointed at the exact loopback origin.

No remote page or cloud transcription API is involved. A model may be downloaded by Hugging Face on its first use, but media, transcripts, working audio, and subtitles stay on the Mac.

## Source layout

```text
app/                         existing FastAPI application and transcription logic
desktop/                     frozen/source desktop launcher and runtime paths
frontend/                    existing React/Vite UI plus desktop build mode
macos/
├── LatticeScribe.xcodeproj  native app and XCTest target
└── LatticeScribe/
    ├── App/                 SwiftUI entry point and AppDelegate
    ├── Models/              startup state
    ├── Services/            backend, paths, logging, and download coordination
    ├── Support/             native menu commands
    └── Views/               loading, error, and secure WKWebView surfaces
packaging/macos/             pinned backend, FFmpeg, signing, notarization, and DMG tools
script/
├── build_and_run.sh         Codex/local debug build and launch entry point
└── source_backend_launcher.sh
scripts/
└── build_macos_app.sh       canonical end-to-end arm64 release orchestrator
tests/                       desktop launcher and FFmpeg resolver tests
docs/macos-app.md            this document
```

Release products are written beneath `dist/macos/`; intermediate products and reports are beneath `build/macos/`.

## Desktop mode and the browser workflow

Desktop mode is explicit and does not change normal web development:

- `npm run dev` and `npm run build` retain `http://localhost:8000` as the browser API default.
- `VITE_API_BASE_URL` remains an explicit override.
- `npm run build:desktop` loads `.env.desktop`; `VITE_LATTICESCRIBE_DESKTOP=1` and an intentionally empty `VITE_API_BASE_URL` produce same-origin URLs such as `/api/hardware`.
- `LATTICESCRIBE_DESKTOP_MODE=1` makes FastAPI serve the built frontend and SPA fallback. Source mode without that flag retains the existing API-only root behavior.
- The frontend path is passed explicitly as `LATTICESCRIBE_FRONTEND_DIR`; neither source nor frozen mode depends on the process working directory.

To run the original browser application:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
uvicorn app.main:app --reload
```

In a second terminal:

```bash
cd frontend
npm install
npm run dev
```

Source development still requires an FFmpeg executable on `PATH` (for example `brew install ffmpeg`). The installed `.app` does not: it uses its bundled FFmpeg.

## Native behavior and security

### Startup and lifecycle

`BackendSupervisor` owns exactly one retained child `Process`. It supplies the application paths, parent PID, frontend directory, FFmpeg location, and minimal GUI-safe `PATH`; consumes stdout and stderr asynchronously; recognizes the JSON readiness message; polls `/health` with bounded retries; and publishes startup state to SwiftUI.

The web workflow is not shown until the health check succeeds. A failed or timed-out launch displays a native explanation with Retry, Open Logs, and Quit actions while keeping detailed diagnostics in the log. Retry first stops and reaps the previous sidecar. Normal Quit sends `SIGTERM`, waits briefly, escalates to `SIGKILL` only if required, and waits for the child so it cannot become a zombie. The backend also exits when its recorded parent PID disappears and uses an application-support lock to reject a duplicate sidecar.

Closing the main window does not quit the app or interrupt an active transcription. Reopening or activating the app restores the window without launching another backend. `LSMultipleInstancesProhibited` asks Launch Services to keep a single app instance.

### WebKit origin policy

The production `WKWebView` accepts internal navigation only when scheme, host, and port exactly match its generated `http://127.0.0.1:<port>` origin. Safe external `http`, `https`, and `mailto` destinations open through macOS; other schemes are rejected. New-window requests follow the same policy. The Web Content process is reloaded if it terminates.

Web Inspector support is compiled only in Debug. Release builds do not enable inspectability. App Transport Security permits local networking; global WebKit security is not disabled, and the app has no App Sandbox or broad file-access entitlement.

The HTML file input is bridged through `WKUIDelegate` to `NSOpenPanel`, restricted to user-selected audio and movie files. Existing drag-and-drop remains in the React UI. Subtitle download requests are intercepted only from the trusted main frame and exact local origin; `DownloadCoordinator` fetches the local SRT/VTT response, derives a safe filename, and presents `NSSavePanel` instead of silently choosing a WebKit download folder.

### Menus and diagnostics

The native menu adds Open Media, Reload Interface, About, Open Logs Folder, Open Application Support Folder, and project/documentation links. Debug builds also expose Show Web Inspector. Reloading the interface reloads WebKit only; it does not create a backend.

## Persistent data

The app creates these locations with user-only permissions:

| Purpose | Path |
| --- | --- |
| Model registry (`models.json`) and durable support files | `~/Library/Application Support/LatticeScribe/` |
| Downloaded model/cache data | `~/Library/Application Support/LatticeScribe/Models/` |
| Hugging Face cache | `~/Library/Application Support/LatticeScribe/Models/HuggingFace/` |
| Temporary task work | `~/Library/Caches/LatticeScribe/Work/` |
| Numba and other disposable caches | `~/Library/Caches/LatticeScribe/` |
| Native and backend log | `~/Library/Logs/LatticeScribe/LatticeScribe.log` |

Models are intentionally absent from the app and DMG. The first transcription with a model therefore needs network access and can take longer; subsequent use can work offline when every required model file is cached. Quitting does not delete models. Startup conservatively deletes only stale child work directories older than seven days.

There is no separate repository-local desktop settings file. Model import/registry state lives in `models.json`; normal macOS window/restoration preferences are managed by the system for bundle identifier `com.foster1202.LatticeScribe`.

## Local source/Codex Run workflow

The repository provides one debug entry point and wires it to the Codex app Run action:

```bash
./script/build_and_run.sh
./script/build_and_run.sh --verify
./script/build_and_run.sh --logs
./script/build_and_run.sh --telemetry
./script/build_and_run.sh --debug
```

The script stops a previous `LatticeScribe` process, runs frontend tests and the desktop Vite build, builds the Xcode Debug target, injects frontend/backend/FFmpeg resources, ad-hoc signs the development app, and opens the actual `.app` bundle. If `build/macos/backend/latticescribe_backend/` is absent it uses the source-backend launcher for development only. If the pinned FFmpeg output is absent it may use a development FFmpeg from `PATH`; release packaging never does this.

`.codex/environments/environment.toml` maps the Run button to `./script/build_and_run.sh`.

## Verified arm64 toolchain

The current release profile was exercised on this exact host/toolchain:

| Component | Verified value |
| --- | --- |
| Host | Apple Silicon (`arm64`), macOS 26.5.2 (25F84) |
| Xcode | 26.6 (17F113) |
| macOS SDK | 26.5 |
| Swift | 6.3.3; project sources compile in Swift 5 language mode |
| Deployment target | macOS 26.0 |
| Packaging Python | python.org/PSF framework Python 3.12.10, official signed/notarized universal2 package executed as arm64 |
| PyInstaller | 6.21.0, `onedir` |
| Node.js / npm | 22.23.0 / 10.9.8 |
| Xcode project version | 0.1.0 (build 1) |
| Bundle identifier | `com.foster1202.LatticeScribe` |
| MLX profile | `mlx` 0.31.2, `mlx-metal` 0.31.2, `mlx-whisper` 0.4.3 |
| FFmpeg | 8.1.2, arm64, LGPL-only static configuration; macOS 26.0 minimum |

macOS 26.0 is not an arbitrary UI requirement: native libraries in the pinned MLX 0.31.2 wheels declare that minimum. Lowering only `MACOSX_DEPLOYMENT_TARGET` would create a bundle that advertises compatibility it does not have.

## Reproducible arm64 release

The canonical end-to-end command has no required positional arguments:

```bash
FFMPEG_SOURCE_ARCHIVE=/absolute/path/to/ffmpeg-8.1.2.tar.xz \
  ./scripts/build_macos_app.sh
```

`FFMPEG_SOURCE_ARCHIVE` is required when FFmpeg must be built. If both backend and FFmpeg outputs already exist and have been verified, `LATTICESCRIBE_REUSE_COMPONENTS=1` reuses them. The orchestrator verifies tools and architecture; runs backend/frontend/native tests; creates the desktop Vite bundle; builds and smoke-tests the pinned PyInstaller sidecar; builds or validates the pinned FFmpeg; builds the Xcode Release app; embeds frontend, backend, FFmpeg, notices, and licenses; audits nested architecture and dynamic-library references; signs nested code and the app; verifies the bundle; creates the DMG and Applications symlink; and writes a SHA-256 file plus reports.

Supported release environment overrides are:

| Variable | Meaning |
| --- | --- |
| `LATTICESCRIBE_VERSION` or `APP_VERSION` | Artifact/release version; default `0.1.0` |
| `MACOSX_DEPLOYMENT_TARGET` | Native release target; default and only supported value for this profile is `26.0` |
| `MACOS_ARCH` | Artifact architecture; defaults to the host and this profile accepts only `arm64` |
| `FFMPEG_SOURCE_ARCHIVE` | Local official 8.1.2 source archive; not needed when a verified FFmpeg build is reused |
| `LATTICESCRIBE_REUSE_COMPONENTS` | Set to `1` to reuse existing verified backend and FFmpeg component outputs |
| `PYTHON_TEST_BIN` | Source Python used for the preflight unit suite; default `.venv/bin/python` |
| `MACOS_SIGNING_IDENTITY` | Developer ID Application identity; default `-` for an ad-hoc local artifact |
| `NOTARY_PROFILE` | Optional preconfigured `notarytool` Keychain profile used by the release orchestration |

With defaults, assembly targets these paths:

```text
dist/macos/LatticeScribe.app
dist/macos/LatticeScribe-0.1.0-arm64.dmg
dist/macos/LatticeScribe-0.1.0-arm64.dmg.sha256
```

Changing the filename is not proof of another architecture: the orchestrator rejects non-arm64 hosts for this locked profile. The component commands below remain useful for diagnosis, but `scripts/build_macos_app.sh` is the release source of truth.

## Python sidecar

`packaging/macos/prepare_python.sh` verifies the official Python.org 3.12.10 macOS installer against SHA-256 `8373e58da4ea146b3eb1c1f9834f19a319440b6b679b06050b1f9ee3237aa8e4`, checks the Python Software Foundation Developer ID Installer signature and Apple notarization status, and expands its framework beneath `build/macos/python/` without modifying `/Library`. `packaging/macos/build_backend.sh` creates a clean virtual environment from that repository-local framework, installs the fully pinned arm64 lock, runs the Torch exclusion audit, and invokes `latticescribe_backend.spec` in PyInstaller `onedir` mode. `onedir` avoids one-file extraction on every launch and keeps native dependencies inspectable and signable.

The spec explicitly collects the FastAPI/Uvicorn runtime, MLX native libraries and Metal assets, MLX-Whisper tokenizer assets, Hugging Face support, NumPy/Numba/llvmlite/SciPy, and package metadata. It excludes Torch, torchvision, torchaudio, `faster-whisper`, CTranslate2, model checkpoints, GUI/test packages, and build-only content. The arm64 release profile is therefore MLX-only; the existing source application still retains its cross-platform routing.

Build the sidecar directly with:

```bash
./packaging/macos/prepare_python.sh
./packaging/macos/build_backend.sh
```

Then test the relocated output from a Unicode/space-containing directory, minimal `PATH`, and non-repository working directory:

```bash
./packaging/macos/smoke_backend.sh
```

The smoke test requires `frontend/dist` and `build/macos/ffmpeg/ffmpeg`, checks the readiness protocol, `/health`, `/api/hardware`, `/api/models`, the MLX route, loopback-only listening, and clean `SIGTERM` exit.

## FFmpeg and licensing

Release builds compile FFmpeg 8.1.2 from the official [`ffmpeg-8.1.2.tar.xz`](https://ffmpeg.org/releases/ffmpeg-8.1.2.tar.xz) source archive for arm64. The expected archive SHA-256 is `464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c`. `build_ffmpeg.sh` verifies that value before extraction and checks archive integrity. This host did not have GPG installed, so the official `.asc` signature was not checked; the verified HTTPS source, pinned SHA-256, and archive-integrity check are the recorded provenance controls. The configure profile disables GPL, nonfree, autodetection, network access, documentation, debug facilities, `ffplay`, `ffprobe`, and input devices, producing a static command-line binary for the required local decode/WAV workflow under FFmpeg's LGPL terms. The final release binary is arm64 with a macOS 26.0 minimum and SHA-256 `2ee5db4d0b1413e351a3d0bf8737143138b34aaf4d928b3ba4e5ad86673d296b`. The release does not copy a Homebrew binary or silently accept an unverified third-party executable.

The default FFmpeg build is offline/reproducible and consumes an already downloaded archive from the packaging cache. Network retrieval is an explicit choice:

```bash
./packaging/macos/build_ffmpeg.sh --fetch
```

At runtime the backend resolves FFmpeg in this order: an explicit function argument, `LATTICESCRIBE_FFMPEG_PATH`, a frozen bundle resource, and finally the existing system `PATH` fallback. The supervisor passes the bundled path explicitly and prepends only its directory to a minimal system `PATH`, which also covers MLX-Whisper code that invokes the literal command `ffmpeg`.

`THIRD_PARTY_NOTICES.md`, FFmpeg license/source information, and collected Python/runtime license files are packaged into app Resources. Consult those files for the authoritative source URL, checksum, configure flags, and redistribution notices.

## Signing, notarization, and DMG

The packaging tools support three trust levels:

1. A local build uses ad-hoc identity `-`. It is suitable for testing on the build Mac but is not a trusted public release.
2. A direct-distribution build reads a Developer ID Application identity from `MACOS_SIGNING_IDENTITY` and enables the hardened runtime.
3. Notarization uses `xcrun notarytool` with either a preconfigured Keychain profile or credentials supplied through environment variables, then uses `xcrun stapler`. No certificate, password, API key, or Keychain export belongs in this repository.

Nested Mach-O files—including the PyInstaller executable and libraries plus FFmpeg—are signed explicitly before the outer app. The workflow does not use `codesign --deep` as a substitute for nested signing. The DMG is created with the system `hdiutil` and contains `LatticeScribe.app` plus an Applications symlink.

The component interfaces are:

```bash
# Verify architecture, dependencies, resources, and bundle invariants.
./packaging/macos/verify_bundle.sh dist/macos/LatticeScribe.app

# Defaults to MACOS_SIGNING_IDENTITY, or '-' for an ad-hoc local build.
./packaging/macos/sign_app.sh dist/macos/LatticeScribe.app

# Explicit output is optional; the default name is versioned and architecture-specific.
./packaging/macos/create_dmg.sh dist/macos/LatticeScribe.app \
  dist/macos/LatticeScribe-0.1.0-arm64.dmg

# Uses NOTARY_KEYCHAIN_PROFILE or supported notarytool API-key environment variables.
./packaging/macos/notarize_app.sh dist/macos/LatticeScribe-0.1.0-arm64.dmg
```

The notarization script must be run only for a correctly Developer ID-signed app/DMG. The current build host has neither a Developer ID Application identity nor notarization credentials, so only the ad-hoc path can be executed here; the notarization command is implemented for a credentialed release machine but its success must not be inferred from local script validation.

Before distribution, inspect the exact result:

```bash
codesign --verify --strict --verbose=2 dist/macos/LatticeScribe.app
codesign -dvvv --entitlements :- dist/macos/LatticeScribe.app
spctl --assess --type execute --verbose=4 dist/macos/LatticeScribe.app
file dist/macos/LatticeScribe.app/Contents/MacOS/LatticeScribe
lipo -archs dist/macos/LatticeScribe.app/Contents/MacOS/LatticeScribe
otool -L dist/macos/LatticeScribe.app/Contents/MacOS/LatticeScribe
```

An ad-hoc signature can pass strict `codesign` integrity checks while `spctl` correctly rejects it as an unidentified/not-notarized distribution. Notarization is not required for local Debug runs, and it cannot succeed without an available Developer ID identity and Apple notarization credentials.

## Tests and current evidence

The source tree includes:

- Python `unittest` coverage for loopback reservation/readiness, static/SPA routing, duplicate locking, parent death, graceful SIGTERM, startup-error redaction, persistent paths, stale-work cleanup, and FFmpeg precedence.
- Node tests for browser default, desktop empty same-origin base, explicit override, and URL normalization.
- XCTest coverage for native resource lookup, environment construction, origin restrictions, file/download naming, and supervisor state.
- Build and smoke scripts that inspect every nested Mach-O for architecture and non-relocatable Homebrew/home-directory dependencies, audit model and Torch exclusion, exercise the packaged API under a minimal environment, and verify code signatures.

The principal source checks are reproducible with:

```bash
PYTHONPYCACHEPREFIX=/tmp/latticescribe-pycache \
  .venv/bin/python -W error -m unittest discover -s tests -v

cd frontend
npm test
npm run build
npm run build:desktop
cd ..

xcodebuild \
  -project macos/LatticeScribe.xcodeproj \
  -scheme LatticeScribe \
  -destination 'platform=macOS,arch=arm64' \
  test
```

For a narrower compile-only native check when XCTest UI services are unavailable, use `xcodebuild ... build-for-testing`; this verifies compilation and test-host assembly but does not mean the XCTest assertions ran.

Verified during the implementation on the host above:

- Python desktop tests: 14/14 passed with warnings treated as errors.
- Frontend API-base tests: 4/4 passed.
- Browser and desktop Vite production builds passed; the desktop bundle contains no hard-coded `http://localhost:8000`.
- Native Debug, Release, and build-for-testing compilation passed; XCTest passed 10/10 and the Release executable is thin arm64.
- The final app contains 191 verified arm64 Mach-O files with no Torch, model weights, OpenMP/TBB pools, Homebrew, `/usr/local`, or user-home dylib references.
- A real packaged/live-app MLX transcription completed and produced valid preview WAV, SRT, and VTT outputs for a Unicode/space-containing filename; relaunch retained the model cache.

These checks do not imply Universal 2 or x86_64 compatibility. They also do not substitute for UI automation of every `NSOpenPanel`/`NSSavePanel` interaction, testing on a separate clean macOS installation, Developer ID trust assessment, or notarization when those facilities are unavailable.

## x86_64 status

There is no x86_64 DMG in this release profile. Do not run the arm64 scripts under Rosetta or relabel the artifact. An Intel build requires a separate native x86_64 host/toolchain and lock, replacement of the MLX route with pinned/tested `faster-whisper` and CTranslate2 wheels, an x86_64 FFmpeg build from the pinned source, a matching PyInstaller spec, and complete smoke/signing/transcription testing. Only after every executable and native library passes `file`/`lipo` and runtime checks should an x86_64 artifact be named or published. Universal 2 would require the same proof for every nested dependency and is not currently supported.

## Troubleshooting

### The app says the local service could not start

Use Help > Open Logs Folder and inspect:

```bash
tail -n 200 "$HOME/Library/Logs/LatticeScribe/LatticeScribe.log"
```

Do not launch the bundled sidecar by double-clicking it. A missing frontend, backend, or FFmpeg resource generally means the `.app` was copied before release assembly completed; rebuild or reinstall the complete bundle. Retry stops the previous process before starting another.

### First transcription appears slow or fails offline

The selected Whisper model is not in the DMG. Connect to the internet for its first use and keep sufficient free disk space in `~/Library/Application Support/LatticeScribe/Models/`. After a complete download, that model can be reused offline. A partial cache can be removed selectively from the Hugging Face directory, but do not delete the whole Models directory if you want to retain other cached models.

### Gatekeeper rejects the app

Inspect it before changing system security settings:

```bash
codesign --verify --strict --verbose=4 /Applications/LatticeScribe.app
spctl --assess --type execute --verbose=4 /Applications/LatticeScribe.app
xattr -lr /Applications/LatticeScribe.app
```

An ad-hoc build is expected to fail Developer ID/Gatekeeper assessment. A public build must be Developer ID signed, notarized, and stapled. Do not remove quarantine or bypass Gatekeeper for an artifact whose origin or checksum you do not trust.

### A source build cannot find FFmpeg

Install a development copy (`brew install ffmpeg`) or set `LATTICESCRIBE_FFMPEG_PATH` to an executable of the correct architecture. This requirement applies to source development only; release assembly always uses its verified pinned build.

### Inspect listeners or orphan processes

```bash
pgrep -fl 'LatticeScribe|latticescribe_backend'
lsof -nP -iTCP -sTCP:LISTEN | grep -E 'LatticeScribe|latticescribe_backend'
```

The sidecar must listen only on `127.0.0.1` and should disappear after the app quits. Save the log and process/listener output before terminating a suspected orphan so the lifecycle issue remains diagnosable.

## Cleaning and reproduction

Disposable project build output can be removed without touching installed models:

```bash
rm -rf build/macos dist/macos frontend/dist
```

The Run script regenerates its Debug products. The release scripts regenerate pinned backend, FFmpeg, app, reports, notices, signatures, DMG, and checksums. Never use `rm -rf` on paths under `~/Library/Application Support/LatticeScribe/Models/` unless you intentionally want to discard downloaded model data.

For a release reproduction, start from a clean checkout on the verified arm64 toolchain, retain the verified Python 3.12.10 installer and FFmpeg source archive in the build cache (or allow the scripts to retrieve them from their pinned HTTPS URLs), and use the Node/npm versions above. Run `./scripts/build_macos_app.sh` and retain `build/macos/reports/` beside the artifact checksum. Compare the recorded source commit, resolved Python lock report, Python/FFmpeg source checksums, FFmpeg configuration, Mach-O audit, signature identity, notarization result, application size, DMG size, and final SHA-256 before publishing.

## Known limits of the current profile

- The pinned MLX wheels make macOS 26.0 the honest minimum for this artifact.
- The output is arm64 only; Intel and Universal 2 are not claimed.
- Model weights are downloaded separately and require internet access on first use.
- A small model may misrecognize words even when the media-to-subtitle pipeline is correct.
- Developer ID signing and notarization require credentials that are not stored in the repository; an ad-hoc build is not a public trusted release.
- Automated tests cannot prove the appearance or every interaction of native open/save panels. Those require a human or permitted UI automation session.
- Validation on macOS 26.5.2 proves the current build host, not every macOS 26.x update or unrelated Mac configuration.
