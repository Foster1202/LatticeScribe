<div align="center">
  <img src="./images/logo.jpeg" alt="LatticeScribe logo" width="260">

# LatticeScribe

**私有、本地優先的音訊／影片轉錄工具，支援硬體感知的 Whisper 路由。**

![License: MIT](https://img.shields.io/badge/license-MIT-green)
![Platform: macOS | Linux | Windows](https://img.shields.io/badge/platform-macOS%20%7C%20Linux%20%7C%20Windows-blue)
![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)
![Backend: FastAPI](https://img.shields.io/badge/backend-FastAPI-009688)
![Frontend: React](https://img.shields.io/badge/frontend-React%20%2B%20Vite-61DAFB)

**語言：** [English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md)

</div>

---

## 1. Intro

**LatticeScribe** 是一個完全本地執行、重視隱私的轉錄工具，可將音訊和影片檔案轉換為高精度字幕檔。它結合 FastAPI 後端與現代 React 前端，並會自動將轉錄任務路由到目前機器上最合適的本地引擎：

- **Apple Silicon macOS：** 使用具備 MLX 加速的 `mlx-whisper`。
- **配備 NVIDIA GPU 的 Linux / Windows：** 使用基於 CTranslate2 和 CUDA 的 `faster-whisper`。
- **通用備援方案：** 在 CPU 上執行 `faster-whisper`。

> LatticeScribe 的設計目標是讓你的媒體檔案始終留在本機。音訊、影片、轉錄文字或字幕資料都不會上傳到雲端轉錄 API。

---

## macOS 應用程式（DMG）

倉庫還包含一個附加的原生 macOS 發佈目標：SwiftUI/AppKit 應用程式在受限的 `WKWebView` 中顯示現有 React 工作流程，並管理僅監聽本機迴環位址的內建 FastAPI 服務。

使用預設的 0.1.0 arm64 發行版時，開啟 `LatticeScribe-0.1.0-arm64.dmg`，將 `LatticeScribe.app` 拖入「應用程式」，然後正常開啟。無需終端機、獨立瀏覽器、使用者安裝的 Python/Node.js、Homebrew 或系統 FFmpeg；SRT/VTT 下載會顯示原生 macOS 儲存面板。

目前打包設定僅支援 **Apple Silicon（arm64）、macOS 26.0 或更新版本**，不宣稱支援 Intel 或 Universal 2。DMG 不包含 Whisper 模型權重，因此首次使用每個模型時需要連線且可能較慢；下載完成的模型會持久保留，之後可離線重複使用。

下方原有瀏覽器工作流程仍完整支援。原始碼開發仍需在 `PATH` 中提供 FFmpeg；僅打包後的應用程式內建 FFmpeg。架構、Codex Run、本機建置、簽署/公證、資料路徑、測試與疑難排解請參閱 [macOS 應用程式文件](./docs/macos-app.md)。

---

## 2. 核心功能

### 🔒 100% 本地執行與隱私優先

- 轉錄敏感音訊和影片時，無需將媒體傳送給外部服務。
- 產生的轉錄文字、字幕匯出檔案和暫存處理產物都保留在本地。
- 在依賴套件和模型權重已安裝或已快取到本地後，可完全離線執行。

### ⚡ 硬體最佳化轉錄

- 透過 **MLX** 和 `mlx-whisper` 原生支援 Apple Silicon。
- 透過 **CUDA**、CTranslate2 和 `faster-whisper` 支援 NVIDIA GPU 加速。
- 在沒有 MLX 或 CUDA 的機器上自動備援到 CPU。
- 提供量化控制，用於平衡速度、記憶體用量和準確率。

### 🎬 智慧媒體處理

- 透過 FFmpeg 從常見媒體格式中擷取音訊，包括 `.mp4`、`.mkv`、`.mov`、`.mp3`、`.m4a`、`.wav` 等。
- 自動轉換為 Whisper 適用的音訊格式：**16 kHz**、**mono**、**16-bit PCM WAV**。
- 在所選 Whisper 後端支援的情況下，提供自動語音活動偵測（VAD）支援。
- 匯出清晰、帶時間戳的 **SRT** 或 **WebVTT** 字幕。

### 🖥️ 現代使用者體驗

- 拖放式上傳流程。
- 顯示硬體偵測結果和目前路由狀態。
- 支援模型選擇、自訂模型引用、語言選擇和量化控制。
- 即時輪詢任務進度。
- 提供轉錄預覽、媒體預覽和一鍵字幕下載。

<p align="center">
  <img src="./images/homepage.png" alt="LatticeScribe homepage" width="48%">
  <img src="./images/example_result.png" alt="LatticeScribe example result" width="48%">
</p>

---

## 3. 技術棧

| 層級 | 技術 |
| --- | --- |
| **Backend** | Python, FastAPI, `mlx-whisper`, `faster-whisper`, CTranslate2 |
| **Frontend** | React, Vite, TypeScript, Tailwind CSS |
| **Core Tool** | FFmpeg |
| **Acceleration** | Apple MLX, NVIDIA CUDA, CPU fallback |
| **Subtitle Export** | SRT, WebVTT |

---

## 4. 前置條件

### 原始碼/瀏覽器開發必需

**必須安裝 FFmpeg**，並確保它可以透過 `PATH` 呼叫。

> 已安裝的 macOS `.app` 內含經過驗證的 FFmpeg 執行檔，不需要 Homebrew 或系統 FFmpeg。

#### macOS

可透過 Homebrew 安裝：

```bash
brew install ffmpeg
```

#### Linux

```bash
sudo apt install ffmpeg
```

### 建議

- Python 3.10+
- Node.js 18+
- 用於 MLX 加速的 Apple Silicon Mac，或用於加速 `faster-whisper` 的 NVIDIA CUDA GPU
- 足夠的 RAM / VRAM（建議 32GB 以上），以執行你選擇的 Whisper 模型大小

---

## 5. 安裝與快速開始

複製倉庫：

```bash
git clone https://github.com/Foster1202/LatticeScribe.git
cd LatticeScribe
```

### macOS - Apple Silicon / MLX

執行 macOS 安裝腳本：

```bash
chmod +x install_mac.sh
./install_mac.sh
```

啟動後端：

```bash
source .venv/bin/activate
uvicorn app.main:app --reload
```

在第二個終端機中啟動前端：

```bash
cd frontend
npm install
npm run dev
```

開啟應用：

```text
http://127.0.0.1:5173
```

後端執行地址：

```text
http://localhost:8000
```

### Linux / Windows - CUDA 或 CPU

執行 Linux 安裝腳本：

```bash
chmod +x install_linux.sh
./install_linux.sh
```

在 Windows 上，使用 WSL 或其他相容 shell 執行 `install_linux.sh`。如果使用原生 Windows Python 環境，請先安裝 FFmpeg 和 Python，然後參考下面的手動後端命令。

啟動後端：

```bash
source .venv/bin/activate
uvicorn app.main:app --reload
```

在第二個終端機中啟動前端：

```bash
cd frontend
npm install
npm run dev
```

### 手動啟動後端

如果你已經安裝依賴套件，或希望自行管理環境，可以使用類似以下命令：

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip wheel
python -m pip install -r requirements.txt
uvicorn app.main:app --reload
```

### 手動啟動前端

```bash
cd frontend
npm install
npm run dev
```

如果後端沒有執行在 `http://localhost:8000`，可以為前端指定自訂 API 地址：

```bash
VITE_API_BASE_URL=http://localhost:8000 npm run dev
```

---

## 6. API 架構（簡要概覽）

LatticeScribe 暴露了一組小型 REST API，針對長時間執行的本地轉錄任務進行了最佳化。

| Method | Endpoint | 用途 |
| --- | --- | --- |
| `GET` | `/api/hardware` | 偵測宿主機能力，包括 OS、CPU 架構、Apple Silicon / MLX 支援、CUDA 可用性以及所選後端路由。 |
| `POST` | `/api/transcribe` | 接收用於檔案上傳和模型設定的 multipart form-data payload，並立即回傳 `task_id`。 |
| `GET` | `/api/tasks/{task_id}` | 輪詢任務狀態、進度、訊息、錯誤和已完成的轉錄結果。 |
| `GET` | `/api/download/{task_id}` | 下載已完成的字幕匯出檔案，支援 `srt` 或 `vtt` 格式。 |

### 範例轉錄請求

```bash
curl -X POST http://localhost:8000/api/transcribe \
  -F "file=@sample.mp4" \
  -F "model_size=base" \
  -F "language=auto" \
  -F "quantization=float16"
```

### 輪詢任務進度

```bash
curl http://localhost:8000/api/tasks/<task_id>
```

### 下載字幕

```bash
curl -L "http://localhost:8000/api/download/<task_id>?format=srt" -o transcript.srt
curl -L "http://localhost:8000/api/download/<task_id>?format=vtt" -o transcript.vtt
```

> 其他專案端點包括透過 `/api/models` 和 `/api/models/import` 提供的模型列表與匯入支援，以及透過 `/api/media/{task_id}` 提供的已擷取音訊預覽。

---

## 7. 貢獻與授權

歡迎貢獻。如果你希望改進硬體路由、增強前端體驗、擴充字幕處理、強化任務持久化，或最佳化安裝流程，歡迎提交 issue 或 pull request。

### 貢獻方向

- 新增自動化後端和前端測試。
- 新增可在服務重新啟動後保留任務的持久化任務儲存。
- 新增打包為桌面應用的發佈工作流。
- 改進 Windows 原生安裝說明。
- 新增更多範例媒體流程和 benchmark 說明。

### 授權

LatticeScribe 基於 **MIT License** 發佈。

---

<div align="center">

**LatticeScribe - 本地轉錄，預設私有。**

</div>
