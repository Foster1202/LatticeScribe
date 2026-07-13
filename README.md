<div align="center">
  <img src="./images/logo.jpeg" alt="LatticeScribe logo" width="260">

# LatticeScribe

**Private, local-first audio/video transcription with hardware-aware Whisper routing.**

![License: MIT](https://img.shields.io/badge/license-MIT-green)
![Platform: macOS | Linux | Windows](https://img.shields.io/badge/platform-macOS%20%7C%20Linux%20%7C%20Windows-blue)
![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)
![Backend: FastAPI](https://img.shields.io/badge/backend-FastAPI-009688)
![Frontend: React](https://img.shields.io/badge/frontend-React%20%2B%20Vite-61DAFB)

**Language:** [English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md)

</div>

---

## 1. Introduction

**LatticeScribe** is a completely local, privacy-focused transcription tool for turning audio and video files into highly accurate subtitle files. It pairs a FastAPI backend with a modern React frontend and automatically routes transcription work to the best available local engine:

- **Apple Silicon macOS:** `mlx-whisper` with MLX acceleration.
- **Linux / Windows with NVIDIA GPU:** `faster-whisper` using CTranslate2 and CUDA.
- **General fallback:** `faster-whisper` on CPU.

> LatticeScribe is designed so your media stays on your machine. No audio, video, transcript, or subtitle data is uploaded to a cloud transcription API.

---

## macOS App (DMG)

The repository includes an additive native macOS distribution target: a SwiftUI/AppKit application that displays the existing React workflow in a restricted `WKWebView` and supervises a bundled, loopback-only FastAPI sidecar.

For the default 0.1.0 arm64 release, open `LatticeScribe-0.1.0-arm64.dmg`, drag `LatticeScribe.app` to Applications, and open it normally. The app needs no Terminal, separate browser, user-installed Python or Node.js, Homebrew, or system FFmpeg. Choose or drag media in the existing interface; SRT and VTT downloads use a native macOS save panel.

The current packaged profile is **Apple Silicon (arm64), macOS 26.0 or later**. It uses MLX and does not claim Intel or Universal 2 support. Whisper model weights are deliberately excluded from the DMG, so the first use of each model requires internet access and can take longer; completed model downloads persist for later offline use.

The original browser workflow below remains fully supported. Source development still needs FFmpeg on `PATH`; only the packaged app bundles FFmpeg. See [LatticeScribe for macOS](./docs/macos-app.md) for architecture, local/Codex Run commands, pinned toolchains, reproducible release packaging, signing/notarization, persistent paths, tests, cleanup, and troubleshooting.

---

## 2. Core Features

### 🔒 100% Local & Privacy-First

- Transcribe sensitive audio and video without sending media to external services.
- Keep generated transcripts, subtitle exports, and temporary processing artifacts local.
- Run fully offline once dependencies and model weights are installed or cached locally.

### ⚡ Hardware-Optimized Transcription

- Native Apple Silicon support through **MLX** and `mlx-whisper`.
- NVIDIA GPU acceleration through **CUDA**, CTranslate2, and `faster-whisper`.
- Automatic CPU fallback for machines without MLX or CUDA.
- Quantization controls for balancing speed, memory use, and accuracy.

### 🎬 Smart Media Processing

- FFmpeg-driven audio extraction from common media formats including `.mp4`, `.mkv`, `.mov`, `.mp3`, `.m4a`, `.wav`, and more.
- Automatic conversion to Whisper-ready audio: **16 kHz**, **mono**, **16-bit PCM WAV**.
- Automatic voice-activity detection (VAD) support through the selected Whisper backend where available.
- Export clean, timestamped subtitles as **SRT** or **WebVTT**.

### 🖥️ Modern User Experience

- Drag-and-drop upload flow.
- Hardware detection and routing visibility.
- Model selection, custom model references, language selection, and quantization controls.
- Live task progress polling.
- Transcript preview, media preview, and one-click subtitle downloads.

<p align="center">
  <img src="./images/homepage.png" alt="LatticeScribe homepage" width="48%">
  <img src="./images/example_result.png" alt="LatticeScribe example result" width="48%">
</p>

---

## 3. Tech Stack

| Layer | Technologies |
| --- | --- |
| **Backend** | Python, FastAPI, `mlx-whisper`, `faster-whisper`, CTranslate2 |
| **Frontend** | React, Vite, TypeScript, Tailwind CSS |
| **Core Tool** | FFmpeg |
| **Acceleration** | Apple MLX, NVIDIA CUDA, CPU fallback |
| **Subtitle Export** | SRT, WebVTT |

---

## 4. Prerequisites

### Required for source/browser development

**FFmpeg must be installed on the host system** and available on your `PATH`.

> The installed macOS `.app` bundles its verified FFmpeg executable and does not require Homebrew or a system FFmpeg installation.

#### macOS

```bash
brew install ffmpeg
```

#### Linux

```bash
sudo apt install ffmpeg
```

### Recommended

- Python 3.10+
- Node.js 18+
- Apple Silicon Mac for MLX acceleration, or an NVIDIA CUDA-capable GPU for accelerated `faster-whisper`
- Enough RAM or VRAM for your selected Whisper model size

---

## 5. Installation & Quick Start

Clone the repository:

```bash
git clone https://github.com/Foster1202/LatticeScribe.git
cd LatticeScribe
```

### macOS - Apple Silicon / MLX

Run the macOS installer:

```bash
chmod +x install_mac.sh
./install_mac.sh
```

Start the backend:

```bash
source .venv/bin/activate
uvicorn app.main:app --reload
```

Start the frontend in a second terminal:

```bash
cd frontend
npm install
npm run dev
```

Open the app:

```text
http://127.0.0.1:5173
```

The backend runs at:

```text
http://localhost:8000
```

### Linux / Windows - CUDA or CPU

Run the Linux installer:

```bash
chmod +x install_linux.sh
./install_linux.sh
```

On Windows, use WSL or another compatible shell for `install_linux.sh`. For a native Windows Python environment, use the manual backend commands below after installing FFmpeg and Python.

Start the backend:

```bash
source .venv/bin/activate
uvicorn app.main:app --reload
```

Start the frontend in a second terminal:

```bash
cd frontend
npm install
npm run dev
```

### Manual Backend Startup

Use these commands if you already have dependencies installed or want to manage the environment yourself:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip wheel
python -m pip install -r requirements.txt
uvicorn app.main:app --reload
```

### Manual Frontend Startup

```bash
cd frontend
npm install
npm run dev
```

If your backend is not running at `http://localhost:8000`, point the frontend to a custom API URL:

```bash
VITE_API_BASE_URL=http://localhost:8000 npm run dev
```

---

## 6. API Architecture (Brief Overview)

LatticeScribe exposes a small REST API optimized for long-running local transcription tasks.

| Method | Endpoint | Purpose |
| --- | --- | --- |
| `GET` | `/api/hardware` | Detects host capabilities, including OS, CPU architecture, Apple Silicon / MLX support, CUDA availability, and selected backend route. |
| `POST` | `/api/transcribe` | Accepts a multipart form-data payload for file upload and model configuration. Returns a `task_id` immediately. |
| `GET` | `/api/tasks/{task_id}` | Polls task status, progress, messages, errors, and completed transcription results. |
| `GET` | `/api/download/{task_id}` | Downloads completed subtitle exports in `srt` or `vtt` format. |

### Example Transcription Request

```bash
curl -X POST http://localhost:8000/api/transcribe \
  -F "file=@sample.mp4" \
  -F "model_size=base" \
  -F "language=auto" \
  -F "quantization=float16"
```

### Poll Task Progress

```bash
curl http://localhost:8000/api/tasks/<task_id>
```

### Download Subtitles

```bash
curl -L "http://localhost:8000/api/download/<task_id>?format=srt" -o transcript.srt
curl -L "http://localhost:8000/api/download/<task_id>?format=vtt" -o transcript.vtt
```

> Additional project endpoints include model listing/import support through `/api/models` and `/api/models/import`, plus extracted audio preview through `/api/media/{task_id}`.

---

## 7. Contributing & License

Contributions are welcome. If you want to improve hardware routing, add frontend polish, expand subtitle handling, harden task persistence, or improve installation paths, open an issue or pull request.

### Contribution Ideas

- Add automated backend and frontend tests.
- Add persistent task storage for restart-safe jobs.
- Add packaged desktop distribution workflows.
- Improve Windows-native setup instructions.
- Add more sample media workflows and benchmark notes.

### License

LatticeScribe is released under the **MIT License**.

---

<div align="center">

**LatticeScribe - local transcription, private by default.**

</div>
