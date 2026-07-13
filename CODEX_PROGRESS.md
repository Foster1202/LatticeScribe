# Codex Progress

## Overall objective

Implement, build, test, document, and package the additive native macOS `LatticeScribe.app` and arm64 DMG specified by `GOAL.md`, while preserving the existing React/Vite and FastAPI browser workflows and unrelated user changes.

## Repository state

- Actual repository root: `/Users/foster/LatticeScribe` (the supplied `/Users/foster/audio_transcription` workspace path does not exist).
- Current branch: `codex/native-macos-app`.
- Latest commit before this work: `f2907e0` (`Update README screenshots across all language variants`).
- Implementation commit created: `019894e` (`feat: add native macOS app distribution`); this handoff file is included in the subsequent HEAD amendment.
- Pre-existing user change: staged `.gitignore` modification; preserve it and exclude it from the release commit.

## Completed work

- Read and verified `GOAL.md`; inspected the repository, initial Git state/history, workflows, and toolchain; created `codex/native-macos-app`.
- Added a source/frozen desktop backend with loopback-only ephemeral binding, JSON readiness, health verification, parent-death/SIGTERM shutdown, duplicate locking, rotating logs, stable app directories, and explicit resources.
- Added explicit desktop static/SPA serving and same-origin API selection while preserving browser development and custom API overrides.
- Added ordered FFmpeg resolution and a verified static LGPL-only arm64 FFmpeg 8.1.2 build.
- Added the SwiftUI/AppKit/WebKit application, exact-origin policy, shared process-wide backend supervisor, native open/save panels, menus, lifecycle/error UI, diagnostics, and complete AppIcon assets.
- Added pinned PyInstaller packaging using repository-local verified Python.org 3.12.10. The final MLX-only sidecar excludes Torch, CTranslate2, models, OpenMP/TBB pools, Node, Homebrew, and developer dependencies.
- Added license collection, explicit nested signing, strict bundle verification, optional Developer ID/notarization support, DMG/checksum creation, and the canonical release orchestrator.
- Completed the canonical release after fixing a duplicate startup path: `AppDelegate.applicationDidFinishLaunching` is the sole startup owner and instances share one supervisor.
- Exercised the packaged app through Launch Services: native/React UI rendered, one loopback backend launched, quit left no orphan, relaunch retained the model cache, and native Open Panel accepted a Unicode/space AIFF.
- Completed real offline MLX transcription through the final app backend, producing valid SRT, VTT, and WAV preview outputs.
- Mounted/audited the DMG, verified its Applications symlink and mounted app signature, and detached it cleanly.
- Updated English, Simplified Chinese, and Traditional Chinese READMEs plus `docs/macos-app.md`.
- Committed all task-owned source, tests, packaging, and documentation without absorbing the staged `.gitignore` change.

## Files created and modified

- Handoff: `CODEX_PROGRESS.md`, `CODEX_TASKS.md`.
- Runtime/backend: `desktop/`, `app/main.py`, `app/api/endpoints.py`, `app/core/engine.py`, `app/utils/ffmpeg.py`.
- Frontend: `frontend/.env.desktop`, `frontend/src/lib/apiBase.ts`, `frontend/src/lib/api.ts`, `frontend/tests/`, `frontend/package.json`.
- Native app: complete `macos/` Xcode project, app/services/views/tests, plists, entitlements, and icons.
- Release: `packaging/macos/`, `scripts/build_macos_app.sh`, `script/build_and_run.sh`, `script/source_backend_launcher.sh`, `THIRD_PARTY_NOTICES.md`.
- Tests/docs: `tests/`, `docs/macos-app.md`, three README variants, `.codex/environments/environment.toml`.
- Generated `build/macos/` and `dist/macos/` products are intentionally not committed.

## Important architecture decisions and reasons

- Use the required additive SwiftUI/AppKit shell plus bundled loopback FastAPI/PyInstaller sidecar; the existing React application remains the workflow UI and browser mode remains intact.
- Desktop behavior is enabled only by its entry point/build mode. FastAPI serves desktop assets for one dynamic exact-origin application.
- Use PSF Python 3.12.10 expanded inside the repository because CPython 3.12.0 plus PyInstaller corrupted rewritten bytecode; never depend on Conda/venv or install into `/Library`.
- Force Numba workqueue, exclude unused OpenMP/TBB pools, and include the private MLX helper required by the frozen runtime.
- Target arm64/macOS 26.0 because pinned MLX 0.31.2 native libraries require it; do not claim Universal 2.
- Keep model weights out of the DMG and use persistent Application Support/Hugging Face cache paths.
- Explicitly sign nested Mach-O code before the outer app; never use `codesign --deep`. Use empty outer entitlements and allow JIT only on the Python sidecar.
- Support Developer ID/notarization through environment credentials, while producing a strictly verified ad-hoc local artifact when credentials are absent.
- Preserve the pre-existing staged `.gitignore` as user-owned work and commit only task paths.

## Commands already run

- Complete repository/history/status/goal/handoff inspection with `git`, `rg`, `find`, and `sed`.
- Frontend tests/builds: `npm test`, `npm run build`, `npm run build:desktop`, and output-string audits.
- Python tests: `.venv/bin/python -m unittest discover -s tests -v`, including warnings-as-errors.
- Source backend launches/curls for health, hardware, models, root behavior, and clean shutdown.
- Native Debug/Release/test builds and XCTest with `xcodebuild`.
- Official Python checksum/signature/notarization checks, repository-local expansion, PyInstaller build, and relocated/minimal-environment smoke.
- Official FFmpeg checksum/integrity verification, LGPL-only arm64 build, minimal-environment smoke, and license capture.
- Canonical `LATTICESCRIBE_REUSE_COMPONENTS=1 ./scripts/build_macos_app.sh` release build.
- `codesign`, `file`, `lipo`, `otool`, path/content scans, and `packaging/macos/verify_bundle.sh`.
- DMG creation, `hdiutil verify`, mount/layout/signature inspection, and detach.
- Launch Services runtime/process/socket/log checks, Accessibility-driven Open Panel selection, quit/orphan/relaunch checks, and packaged MLX transcription.

## Test/build results

- Host: arm64 macOS 26.5.2; Xcode 26.6; SDK 26.5; Swift 6.3.3; Node 22.23.0; npm 10.9.8. Target: arm64 macOS 26.0.
- Python tests PASS 14/14 with warnings as errors; frontend API-base tests PASS 4/4.
- Browser Vite build PASS and retains `http://localhost:8000`; source FastAPI root remains 404 outside desktop mode.
- Desktop Vite build PASS with same-origin APIs and no localhost literal.
- Native XCTest PASS 10/10; Debug, Release, and test-host builds PASS.
- Packaged sidecar PASS outside the repository under `env -i PATH=/usr/bin:/bin`: Unicode/space/long paths, endpoints, loopback readiness, and SIGTERM exit 0.
- Real packaged offline MLX transcription PASS with valid SRT, VTT, and WAV preview.
- Final runtime PASS for native launch, embedded React UI, one app/child, loopback socket, clean quit/no orphan, relaunch/cache persistence, and Open Panel selection.
- Bundle verifier PASS: 191 thin-arm64 Mach-O files, strict signatures, expected entitlements, licenses/provenance, and forbidden-content/dependency exclusions.
- FFmpeg SHA-256: `2ee5db4d0b1413e351a3d0bf8737143138b34aaf4d928b3ba4e5ad86673d296b`.
- Final signed backend executable SHA-256: `8ba4d467086b34bdd6357891b59c8c2aa63b1c2fe11339d69d7e71ca55b3eb07`; bundled Python 3.12.10 has no external Python framework dependency.
- App size 412 MB. DMG size 149 MB (156,428,294 bytes). DMG SHA-256 `06949ad77513e4f799c2eb3de39966cc522e41c6dec6c3ff9524b5113a36442d`; sidecar checksum matches.
- DMG verification/layout/mounted signature PASS. `spctl --assess` rejected with exit 3 as expected for ad-hoc, non-notarized signing.
- Largest files: `mlx.metallib` 157,748,008 bytes; `libllvmlite` 115,634,512; `libmlx` 21,546,048; FFmpeg 21,152,800; backend 19,709,248; Python framework 7,950,560.

## Current errors or blockers

- No Developer ID Application identity or notarization credentials are installed. Public signing/notarization/Gatekeeper acceptance cannot be completed; scripts support them once credentials exist.
- GPG is unavailable, so the FFmpeg `.asc` was not checked; official HTTPS, pinned archive SHA-256 `464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c`, and archive integrity were verified.
- Open Panel was exercised. SRT/VTT save panels are implemented and covered by bridge/naming tests, and content was verified through the final backend, but click-level NSSavePanel automation was not completed.
- React drag/drop is preserved and WebKit prerequisites are enabled, but a final GUI drag gesture/long-path matrix was not automated.
- The native backend failure UI is implemented and structurally tested, but its full interactive failure-path UI was not exercised.
- Developer ID hardened-runtime MLX execution remains untested because no identity is available; ad-hoc MLX execution passed.

## Unfinished tasks in priority order

1. Provide the required 20-part final report and artifact paths.
2. Developer ID sign/notarize/staple only when the user supplies a valid identity and credentials.
3. Optionally complete click-level drag/drop, failure-screen, and NSSavePanel UI automation on a clean test Mac.

## Exact next command or action

Deliver the final 20-part implementation report with exact `.app`, `.dmg`, and checksum paths.

## Artifact paths

- App: `/Users/foster/LatticeScribe/dist/macos/LatticeScribe.app`
- DMG: `/Users/foster/LatticeScribe/dist/macos/LatticeScribe-0.1.0-arm64.dmg`
- Checksum: `/Users/foster/LatticeScribe/dist/macos/LatticeScribe-0.1.0-arm64.dmg.sha256`
- Screenshots: `/tmp/latticescribe-final.png`, `/tmp/latticescribe-file-selected-final.png`
- Final test outputs: `/tmp/LatticeScribe final app 会议.srt`, `/tmp/LatticeScribe final app 会议.vtt`, `/tmp/LatticeScribe final app 会议-preview.wav`

## Assumptions and known limitations

- `GOAL.md` is authoritative; this is arm64/macOS 26.0, not Universal 2 or Mac App Store distribution.
- Models are intentionally absent and download to persistent user storage on first use.
- Ad-hoc signing is for local verification, not public Gatekeeper distribution; public release requires Developer ID and notarization.
- The base model rendered the product name as “LatestScribe”; that is model accuracy, not a pipeline failure.
- Existing browser functionality, development commands, and installation scripts remain intact.
