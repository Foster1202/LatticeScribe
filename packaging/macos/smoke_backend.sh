#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
BACKEND_DIR="${1:-${BACKEND_OUTPUT_DIR:-$REPOSITORY_ROOT/build/macos/backend/latticescribe_backend}}"
FRONTEND_DIR="${LATTICESCRIBE_FRONTEND_DIR:-$REPOSITORY_ROOT/frontend/dist}"
FFMPEG_PATH="${LATTICESCRIBE_FFMPEG_PATH:-$REPOSITORY_ROOT/build/macos/ffmpeg/ffmpeg}"
BACKEND_EXECUTABLE="$BACKEND_DIR/latticescribe_backend"
READINESS_TIMEOUT="${LATTICESCRIBE_SMOKE_STARTUP_TIMEOUT:-60}"
MODEL="${LATTICESCRIBE_SMOKE_MODEL:-base}"

fail() { echo "error: $*" >&2; exit 1; }

[[ -x "$BACKEND_EXECUTABLE" ]] || fail "backend executable is missing: $BACKEND_EXECUTABLE"
[[ -f "$FRONTEND_DIR/index.html" ]] || fail "desktop frontend is missing: $FRONTEND_DIR/index.html"
[[ -x "$FFMPEG_PATH" ]] || fail "FFmpeg is missing or not executable: $FFMPEG_PATH"
[[ "$READINESS_TIMEOUT" =~ ^[0-9]+$ ]] || fail "startup timeout must be an integer"

SMOKE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/LatticeScribe smoke.XXXXXX")"
LONG_COMPONENT="relocated-path-with-spaces-会议-$(printf '%0160d' 0)"
RELOCATED_ROOT="$SMOKE_ROOT/$LONG_COMPONENT"
BACKEND_COPY="$RELOCATED_ROOT/外部 Backend/latticescribe_backend"
FRONTEND_COPY="$RELOCATED_ROOT/资源 frontend"
FFMPEG_COPY="$RELOCATED_ROOT/ffmpeg bundle/ffmpeg"
RUNTIME_ROOT="$RELOCATED_ROOT/runtime 数据"
STDOUT_FILE="$RUNTIME_ROOT/backend.stdout"
STDERR_FILE="$RUNTIME_ROOT/backend.stderr"
PID=""

cleanup() {
    if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
        kill -TERM "$PID" 2>/dev/null || true
        local attempts=0
        while kill -0 "$PID" 2>/dev/null && (( attempts < 25 )); do
            sleep 0.2
            attempts=$((attempts + 1))
        done
        kill -KILL "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
    fi
    if [[ "${KEEP_SMOKE_ROOT:-0}" != "1" ]]; then
        /bin/rm -rf "$SMOKE_ROOT"
    else
        echo "Preserved smoke-test files: $SMOKE_ROOT"
    fi
}
trap cleanup EXIT

mkdir -p "$(dirname "$BACKEND_COPY")" "$FRONTEND_COPY" "$(dirname "$FFMPEG_COPY")" \
    "$RUNTIME_ROOT/home" "$RUNTIME_ROOT/outside working directory" \
    "$RUNTIME_ROOT/app support" "$RUNTIME_ROOT/cache" "$RUNTIME_ROOT/work" "$RUNTIME_ROOT/logs"
/usr/bin/ditto "$BACKEND_DIR" "$BACKEND_COPY"
/usr/bin/ditto "$FRONTEND_DIR" "$FRONTEND_COPY"
/usr/bin/ditto "$FFMPEG_PATH" "$FFMPEG_COPY"
chmod 755 "$FFMPEG_COPY" "$BACKEND_COPY/latticescribe_backend"

BACKEND_ENV=(
    HOME="$RUNTIME_ROOT/home"
    PATH="/usr/bin:/bin"
    LANG="en_US.UTF-8"
    LC_ALL="en_US.UTF-8"
    NUMBA_THREADING_LAYER="workqueue"
    LATTICESCRIBE_APP_SUPPORT_DIR="$RUNTIME_ROOT/app support"
    LATTICESCRIBE_CACHE_DIR="$RUNTIME_ROOT/cache"
    LATTICESCRIBE_MODELS_DIR="$RUNTIME_ROOT/app support/Models"
    LATTICESCRIBE_WORK_DIR="$RUNTIME_ROOT/work"
    TRANSCRIPTION_WORK_DIR="$RUNTIME_ROOT/work"
    LATTICESCRIBE_LOG_DIR="$RUNTIME_ROOT/logs"
    LATTICESCRIBE_LOG_FILE="$RUNTIME_ROOT/logs/LatticeScribe.log"
    LATTICESCRIBE_FRONTEND_DIR="$FRONTEND_COPY"
    LATTICESCRIBE_FFMPEG_PATH="$FFMPEG_COPY"
)
if [[ -n "${LATTICESCRIBE_SMOKE_HF_HOME:-}" ]]; then
    [[ -d "$LATTICESCRIBE_SMOKE_HF_HOME" ]] || fail "LATTICESCRIBE_SMOKE_HF_HOME is not a directory"
    case "$MODEL" in
        tiny|tiny.en|base|base.en|small|small.en|medium|medium.en)
            MODEL_REPOSITORY="mlx-community/whisper-$MODEL-mlx" ;;
        large|large-v3) MODEL_REPOSITORY="mlx-community/whisper-large-v3-mlx" ;;
        large-v2) MODEL_REPOSITORY="mlx-community/whisper-large-v2-mlx" ;;
        large-v3-turbo|turbo) MODEL_REPOSITORY="mlx-community/whisper-large-v3-turbo" ;;
        *) fail "cannot map smoke model to a cached MLX repository: $MODEL" ;;
    esac
    MODEL_CACHE_NAME="models--${MODEL_REPOSITORY//\//--}"
    MODEL_CACHE_SOURCE="$LATTICESCRIBE_SMOKE_HF_HOME/hub/$MODEL_CACHE_NAME"
    MODEL_CACHE_DESTINATION="$RUNTIME_ROOT/app support/Models/HuggingFace/hub/$MODEL_CACHE_NAME"
    [[ -d "$MODEL_CACHE_SOURCE/snapshots" ]] || fail "cached smoke model is missing: $MODEL_CACHE_SOURCE"
    mkdir -p "$(dirname "$MODEL_CACHE_DESTINATION")"
    /usr/bin/ditto "$MODEL_CACHE_SOURCE" "$MODEL_CACHE_DESTINATION"
fi
if [[ "${LATTICESCRIBE_SMOKE_OFFLINE:-0}" == "1" ]]; then
    BACKEND_ENV+=(HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1)
fi

cd "$RUNTIME_ROOT/outside working directory"
env -i "${BACKEND_ENV[@]}" "$BACKEND_COPY/latticescribe_backend" >"$STDOUT_FILE" 2>"$STDERR_FILE" &
PID=$!

PORT=""
DEADLINE=$((SECONDS + READINESS_TIMEOUT))
while (( SECONDS < DEADLINE )); do
    if [[ -s "$STDOUT_FILE" ]]; then
        PORT="$(sed -nE 's/.*"event":"ready".*"port":([0-9]+).*/\1/p' "$STDOUT_FILE" | tail -1)"
        [[ -n "$PORT" ]] && break
        grep -q '"event":"error"' "$STDOUT_FILE" && break
    fi
    kill -0 "$PID" 2>/dev/null || break
    sleep 0.125
done

if [[ -z "$PORT" ]]; then
    echo "backend stdout:" >&2; sed -n '1,160p' "$STDOUT_FILE" >&2 || true
    echo "backend stderr:" >&2; sed -n '1,160p' "$STDERR_FILE" >&2 || true
    fail "packaged backend did not emit readiness within $READINESS_TIMEOUT seconds"
fi

BASE_URL="http://127.0.0.1:$PORT"
HEALTH_JSON="$(/usr/bin/curl --fail --silent --show-error --max-time 5 "$BASE_URL/health")"
HARDWARE_JSON="$(/usr/bin/curl --fail --silent --show-error --max-time 5 "$BASE_URL/api/hardware")"
MODELS_JSON="$(/usr/bin/curl --fail --silent --show-error --max-time 5 "$BASE_URL/api/models")"
INDEX_HTML="$(/usr/bin/curl --fail --silent --show-error --max-time 5 "$BASE_URL/")"
[[ "$HEALTH_JSON" == *'"status":"ok"'* ]] || fail "unexpected /health response: $HEALTH_JSON"
[[ "$HARDWARE_JSON" == *'"is_apple_silicon":true'* ]] || fail "unexpected /api/hardware response: $HARDWARE_JSON"
[[ "$HARDWARE_JSON" == *'"selected_backend":"mlx-whisper"'* ]] || fail "MLX route was not selected: $HARDWARE_JSON"
[[ "$MODELS_JSON" == *'"models"'* ]] || fail "unexpected /api/models response: $MODELS_JSON"
[[ "$INDEX_HTML" == *'<div id="root">'* ]] || fail "desktop index was not served"

LISTENERS="$(/usr/sbin/lsof -nP -a -p "$PID" -iTCP -sTCP:LISTEN 2>/dev/null || true)"
[[ "$LISTENERS" == *"127.0.0.1:$PORT"* ]] || fail "backend listener is not the expected loopback socket: $LISTENERS"
[[ "$LISTENERS" != *"*:$PORT"* ]] || fail "backend exposed a wildcard listener: $LISTENERS"

if [[ -n "${LATTICESCRIBE_SMOKE_AUDIO:-}" ]]; then
    [[ -f "$LATTICESCRIBE_SMOKE_AUDIO" ]] || fail "real transcription fixture is missing: $LATTICESCRIBE_SMOKE_AUDIO"
    FIXTURE_COPY="$RUNTIME_ROOT/输入 media/$(basename "$LATTICESCRIBE_SMOKE_AUDIO")"
    mkdir -p "$(dirname "$FIXTURE_COPY")"
    /usr/bin/ditto "$LATTICESCRIBE_SMOKE_AUDIO" "$FIXTURE_COPY"
    SUBMIT_JSON="$(/usr/bin/curl --fail --silent --show-error --max-time 30 \
        -F "file=@$FIXTURE_COPY" -F "model_size=$MODEL" -F "language=auto" "$BASE_URL/api/transcribe")"
    TASK_ID="$(printf '%s' "$SUBMIT_JSON" | sed -nE 's/.*"task_id":"([^"]+)".*/\1/p')"
    [[ -n "$TASK_ID" ]] || fail "transcription response lacked task_id: $SUBMIT_JSON"
    TRANSCRIPTION_TIMEOUT="${LATTICESCRIBE_SMOKE_TRANSCRIPTION_TIMEOUT:-600}"
    DEADLINE=$((SECONDS + TRANSCRIPTION_TIMEOUT))
    STATUS=""
    TASK_JSON=""
    while (( SECONDS < DEADLINE )); do
        TASK_JSON="$(/usr/bin/curl --fail --silent --show-error --max-time 10 "$BASE_URL/api/tasks/$TASK_ID")"
        STATUS="$(printf '%s' "$TASK_JSON" | sed -nE 's/.*"status":"([^"]+)".*/\1/p' | tr '[:upper:]' '[:lower:]')"
        [[ "$STATUS" == "completed" || "$STATUS" == "failed" ]] && break
        sleep 1
    done
    [[ "$STATUS" == "completed" ]] || fail "real transcription did not complete successfully (status=$STATUS): $TASK_JSON"
    [[ "$TASK_JSON" == *'"backend":"mlx-whisper"'* ]] || fail "real transcription did not use MLX: $TASK_JSON"
    /usr/bin/curl --fail --silent --show-error --max-time 15 "$BASE_URL/api/download/$TASK_ID?format=srt" -o "$RUNTIME_ROOT/result.srt"
    /usr/bin/curl --fail --silent --show-error --max-time 15 "$BASE_URL/api/download/$TASK_ID?format=vtt" -o "$RUNTIME_ROOT/result.vtt"
    /usr/bin/curl --fail --silent --show-error --max-time 15 "$BASE_URL/api/media/$TASK_ID?kind=audio" -o "$RUNTIME_ROOT/preview.wav"
    [[ -s "$RUNTIME_ROOT/result.srt" && -s "$RUNTIME_ROOT/result.vtt" && -s "$RUNTIME_ROOT/preview.wav" ]] || fail "real transcription artifacts were empty"
    grep -q '^WEBVTT' "$RUNTIME_ROOT/result.vtt" || fail "VTT artifact is malformed"
    "$FFMPEG_COPY" -v error -i "$RUNTIME_ROOT/preview.wav" -f null -
    echo "  real MLX transcription: PASS (model $MODEL, task $TASK_ID)"
fi

kill -TERM "$PID"
DEADLINE=$((SECONDS + 15))
while kill -0 "$PID" 2>/dev/null && (( SECONDS < DEADLINE )); do sleep 0.2; done
if kill -0 "$PID" 2>/dev/null; then fail "backend did not stop after SIGTERM"; fi
set +e
wait "$PID"
EXIT_STATUS=$?
set -e
PID=""
[[ "$EXIT_STATUS" -eq 0 ]] || fail "SIGTERM shutdown returned $EXIT_STATUS instead of zero"

echo "Packaged backend smoke test passed."
echo "  relocated root: $RELOCATED_ROOT"
echo "  minimal PATH: /usr/bin:/bin"
echo "  loopback port: $PORT"
echo "  endpoints: /, /health, /api/hardware, /api/models"
echo "  SIGTERM: clean exit 0"
