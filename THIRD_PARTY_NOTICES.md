# Third-Party Notices

LatticeScribe is distributed with third-party software. This document is a notice and is not legal advice. The complete license texts collected from the exact build environment are included in `LatticeScribe.app/Contents/Resources/Licenses/`.

## FFmpeg 8.1.2

The macOS distribution includes a locally compiled, thin-arm64 FFmpeg executable built from the official FFmpeg source release.

- Upstream: https://ffmpeg.org/
- Source archive: https://ffmpeg.org/releases/ffmpeg-8.1.2.tar.xz
- Source archive SHA-256: `464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c`
- Target: Apple Silicon arm64, macOS 26.0 minimum
- License profile: GNU Lesser General Public License (LGPL); GPL, version-3-only, and nonfree components are disabled
- Build provenance and the exact configure command: `Contents/Resources/ffmpeg/BUILD-INFO.txt`
- Included license texts: `Contents/Resources/Licenses/FFmpeg/COPYING.LGPLv2.1` and `COPYING.LGPLv3`

FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project. LatticeScribe is not affiliated with the FFmpeg project. Corresponding source is available from the URL above; distributors should retain a copy or otherwise satisfy the applicable LGPL source-code offer requirements. FFmpeg is dynamically linked only to Apple system libraries and is built without external GPL/nonfree codec libraries.

## Python runtime and packages

The sidecar contains the python.org CPython 3.12.10 runtime under the Python Software Foundation License. The build uses the official signed and notarized `python-3.12.10-macos11.pkg` installer (SHA-256 `8373e58da4ea146b3eb1c1f9834f19a319440b6b679b06050b1f9ee3237aa8e4`), expanded into a repository-local build directory without modifying the host installation. It also includes PyInstaller 6.21.0 and the following runtime distributions, directly or transitively. Exact versions and copied upstream license texts are recorded in `Contents/Resources/Licenses/PYTHON_LICENSE_MANIFEST.tsv` and `Contents/Resources/Licenses/PythonPackages/`.

| Component | Principal license family |
| --- | --- |
| CPython | PSF License |
| PyInstaller bootloader | GPL-2.0-or-later with the PyInstaller bootloader exception |
| FastAPI, Starlette, Uvicorn, Pydantic, pydantic-core, python-multipart | MIT / BSD-3-Clause / Apache-2.0 as declared by each package |
| MLX, MLX Metal, MLX Whisper | MIT |
| NumPy, SciPy | BSD-3-Clause; bundled subcomponents carry their own notices |
| Numba, llvmlite | BSD-2-Clause |
| tiktoken, regex | MIT / Apache-2.0 AND CNRI-Python |
| Hugging Face Hub, hf-xet, filelock, fsspec | Apache-2.0 / BSD-3-Clause as declared by each package |
| Requests, urllib3, certifi, charset-normalizer, idna | Apache-2.0 / MIT / MPL-2.0 / BSD-3-Clause as declared by each package |
| HTTPX, httpcore, anyio, h11, click | BSD-3-Clause / MIT as declared by each package |
| Rich, markdown-it-py, mdurl, Pygments | MIT / BSD-2-Clause as declared by each package |
| tqdm, more-itertools, packaging, PyYAML | MPL-2.0 / MIT / Apache-2.0 as declared by each package |
| typer, shellingham, annotated-doc, annotated-types, typing-extensions, typing-inspection | MIT / Apache-2.0 / PSF-2.0 as declared by each package |

`altgraph`, `macholib`, and `pyinstaller-hooks-contrib` are build-environment tools and are not shipped as Python runtime packages. Package metadata and copied license files, rather than the abbreviated table above, are authoritative for individual packages. Model checkpoints are not distributed in the application; models downloaded later are governed by their respective upstream licenses.

## Web and native components

The production frontend is built from the repository's existing React/Vite application without Node.js or `node_modules`. Its redistributed production runtime includes React, React DOM, Scheduler, Axios, Lucide React, and their production transitive dependencies. The exact package names, versions, declared licenses, package manifests, and copied LICENSE/COPYING/NOTICE texts are included at `Contents/Resources/Licenses/Frontend/`; `FRONTEND_LICENSE_MANIFEST.tsv` is the authoritative inventory. Build-only frontend packages are not redistributed as standalone runtime packages.

The native application uses Apple SwiftUI, AppKit, and WebKit system frameworks; these frameworks are supplied by macOS and are not redistributed in the application.

## Source and relinking information

LatticeScribe source and packaging recipes identify the exact dependency versions, FFmpeg source checksum, and build configuration. The Python sidecar is an inspectable PyInstaller `onedir` distribution. No Whisper model weights, Homebrew runtime, Node.js runtime, or external cloud transcription service are included.
