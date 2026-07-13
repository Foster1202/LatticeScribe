<div align="center">
  <img src="./images/logo.jpeg" alt="LatticeScribe logo" width="260">

# LatticeScribe

**私有、本地优先的音视频转录工具，支持硬件感知的 Whisper 路由。**

![License: MIT](https://img.shields.io/badge/license-MIT-green)
![Platform: macOS | Linux | Windows](https://img.shields.io/badge/platform-macOS%20%7C%20Linux%20%7C%20Windows-blue)
![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)
![Backend: FastAPI](https://img.shields.io/badge/backend-FastAPI-009688)
![Frontend: React](https://img.shields.io/badge/frontend-React%20%2B%20Vite-61DAFB)

**语言：** [English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md)

</div>

---

## 1. Intro

**LatticeScribe** 是一个完全本地运行、注重隐私的转录工具，可将音频和视频文件转换为高精度字幕文件。它结合了 FastAPI 后端与现代 React 前端，并会自动将转录任务路由到当前机器上最合适的本地引擎：

- **Apple Silicon macOS：** 使用带 MLX 加速的 `mlx-whisper`。
- **带 NVIDIA GPU 的 Linux / Windows：** 使用基于 CTranslate2 和 CUDA 的 `faster-whisper`。
- **通用回退方案：** 在 CPU 上运行 `faster-whisper`。

> LatticeScribe 的设计目标是让你的媒体文件始终留在本机。音频、视频、转录文本或字幕数据都不会上传到云端转录 API。

---

## macOS 应用（DMG）

仓库还包含一个附加的原生 macOS 分发目标：SwiftUI/AppKit 应用在受限的 `WKWebView` 中显示现有 React 工作流，并管理仅监听本机回环地址的内置 FastAPI 服务。

使用默认的 0.1.0 arm64 发行版时，打开 `LatticeScribe-0.1.0-arm64.dmg`，将 `LatticeScribe.app` 拖入“应用程序”，然后正常打开。无需终端、独立浏览器、用户安装的 Python/Node.js、Homebrew 或系统 FFmpeg；SRT/VTT 下载会显示原生 macOS 保存面板。

当前打包配置仅支持 **Apple Silicon（arm64）、macOS 26.0 或更高版本**，不声明支持 Intel 或 Universal 2。DMG 不包含 Whisper 模型权重，因此首次使用每个模型时需要联网且可能较慢；下载完成的模型会持久保留，之后可离线复用。

下方原有浏览器工作流仍完整支持。源码开发仍需在 `PATH` 中提供 FFmpeg；仅打包后的应用内置 FFmpeg。架构、Codex Run、本地构建、签名/公证、数据路径、测试与故障排除请参阅 [macOS 应用文档](./docs/macos-app.md)。

---

## 2. 核心功能

### 🔒 100% 本地运行与隐私优先

- 转录敏感音频和视频时，无需将媒体发送给外部服务。
- 生成的转录文本、字幕导出文件和临时处理产物都保留在本地。
- 在依赖和模型权重已安装或已缓存到本地后，可完全离线运行。

### ⚡ 硬件优化转录

- 通过 **MLX** 和 `mlx-whisper` 原生支持 Apple Silicon。
- 通过 **CUDA**、CTranslate2 和 `faster-whisper` 支持 NVIDIA GPU 加速。
- 在没有 MLX 或 CUDA 的机器上自动回退到 CPU。
- 提供量化控制，用于平衡速度、内存占用和准确率。

### 🎬 智能媒体处理

- 通过 FFmpeg 从常见媒体格式中提取音频，包括 `.mp4`、`.mkv`、`.mov`、`.mp3`、`.m4a`、`.wav` 等。
- 自动转换为 Whisper 适用的音频格式：**16 kHz**、**mono**、**16-bit PCM WAV**。
- 在所选 Whisper 后端支持的情况下，提供自动语音活动检测（VAD）支持。
- 导出清晰、带时间戳的 **SRT** 或 **WebVTT** 字幕。

### 🖥️ 现代用户体验

- 拖放式上传流程。
- 显示硬件检测结果和当前路由状态。
- 支持模型选择、自定义模型引用、语言选择和量化控制。
- 实时轮询任务进度。
- 提供转录预览、媒体预览和一键字幕下载。

<p align="center">
  <img src="./images/homepage.png" alt="LatticeScribe homepage" width="48%">
  <img src="./images/example_result.png" alt="LatticeScribe example result" width="48%">
</p>

---

## 3. 技术栈

| 层级 | 技术 |
| --- | --- |
| **Backend** | Python, FastAPI, `mlx-whisper`, `faster-whisper`, CTranslate2 |
| **Frontend** | React, Vite, TypeScript, Tailwind CSS |
| **Core Tool** | FFmpeg |
| **Acceleration** | Apple MLX, NVIDIA CUDA, CPU fallback |
| **Subtitle Export** | SRT, WebVTT |

---

## 4. 前置条件

### 源码/浏览器开发必需

**必须安装 FFmpeg**，并确保它可以通过 `PATH` 调用。

> 已安装的 macOS `.app` 自带经过验证的 FFmpeg 可执行文件，不需要 Homebrew 或系统 FFmpeg。

#### macOS

可通过 Homebrew 安装：

```bash
brew install ffmpeg
```

#### Linux

```bash
sudo apt install ffmpeg
```

### 推荐

- Python 3.10+
- Node.js 18+
- 用于 MLX 加速的 Apple Silicon Mac，或用于加速 `faster-whisper` 的 NVIDIA CUDA GPU
- 够大 RAM / VRAM （推荐 32GB 以上），以运行你选择的 Whisper 模型大小

---

## 5. 安装与快速开始

克隆仓库：

```bash
git clone https://github.com/Foster1202/LatticeScribe.git
cd LatticeScribe
```

### macOS - Apple Silicon / MLX

运行 macOS 安装脚本：

```bash
chmod +x install_mac.sh
./install_mac.sh
```

启动后端：

```bash
source .venv/bin/activate
uvicorn app.main:app --reload
```

在第二个终端中启动前端：

```bash
cd frontend
npm install
npm run dev
```

打开应用：

```text
http://127.0.0.1:5173
```

后端运行地址：

```text
http://localhost:8000
```

### Linux / Windows - CUDA 或 CPU

运行 Linux 安装脚本：

```bash
chmod +x install_linux.sh
./install_linux.sh
```

在 Windows 上，使用 WSL 或其他兼容 shell 运行 `install_linux.sh`。如果使用原生 Windows Python 环境，请先安装 FFmpeg 和 Python，然后参考下面的手动后端命令。

启动后端：

```bash
source .venv/bin/activate
uvicorn app.main:app --reload
```

在第二个终端中启动前端：

```bash
cd frontend
npm install
npm run dev
```

### 手动启动后端

如果你已经安装依赖，或希望自行管理环境，可以使用类似以下命令：

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip wheel
python -m pip install -r requirements.txt
uvicorn app.main:app --reload
```

### 手动启动前端

```bash
cd frontend
npm install
npm run dev
```

如果后端没有运行在 `http://localhost:8000`，可以为前端指定自定义 API 地址：

```bash
VITE_API_BASE_URL=http://localhost:8000 npm run dev
```

---

## 6. API 架构（简要概览）

LatticeScribe 暴露了一组小型 REST API，针对长时间运行的本地转录任务进行了优化。

| Method | Endpoint | 用途 |
| --- | --- | --- |
| `GET` | `/api/hardware` | 检测宿主机能力，包括 OS、CPU 架构、Apple Silicon / MLX 支持、CUDA 可用性以及所选后端路由。 |
| `POST` | `/api/transcribe` | 接收用于文件上传和模型配置的 multipart form-data payload，并立即返回 `task_id`。 |
| `GET` | `/api/tasks/{task_id}` | 轮询任务状态、进度、消息、错误和已完成的转录结果。 |
| `GET` | `/api/download/{task_id}` | 下载已完成的字幕导出文件，支持 `srt` 或 `vtt` 格式。 |

### 示例转录请求

```bash
curl -X POST http://localhost:8000/api/transcribe \
  -F "file=@sample.mp4" \
  -F "model_size=base" \
  -F "language=auto" \
  -F "quantization=float16"
```

### 轮询任务进度

```bash
curl http://localhost:8000/api/tasks/<task_id>
```

### 下载字幕

```bash
curl -L "http://localhost:8000/api/download/<task_id>?format=srt" -o transcript.srt
curl -L "http://localhost:8000/api/download/<task_id>?format=vtt" -o transcript.vtt
```

> 其他项目端点包括通过 `/api/models` 和 `/api/models/import` 提供的模型列表与导入支持，以及通过 `/api/media/{task_id}` 提供的已提取音频预览。

---

## 7. 贡献与许可证

欢迎贡献。如果你希望改进硬件路由、增强前端体验、扩展字幕处理、强化任务持久化，或优化安装流程，欢迎提交 issue 或 pull request。

### 贡献方向

- 添加自动化后端和前端测试。
- 添加可在服务重启后保留任务的持久化任务存储。
- 添加打包为桌面应用的分发工作流。
- 改进 Windows 原生安装说明。
- 添加更多示例媒体流程和 benchmark 说明。

### 许可证

LatticeScribe 基于 **MIT License** 发布。

---

<div align="center">

**LatticeScribe - 本地转录，默认私有。**

</div>
