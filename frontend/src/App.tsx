import { AxiosError } from "axios";
import { Play, RotateCcw } from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ConfigurationPanel } from "./components/ConfigurationPanel";
import { FileDropzone } from "./components/FileDropzone";
import { Header } from "./components/Header";
import { ProgressPanel } from "./components/ProgressPanel";
import { ResultsPanel } from "./components/ResultsPanel";
import { ToastMessage, ToastStack, ToastTone } from "./components/ToastStack";
import {
  fetchHardware,
  fetchModels,
  fetchTask,
  importModel,
  submitTranscription,
} from "./lib/api";
import type {
  HardwareProfile,
  ModelRecord,
  Quantization,
  TaskStatus,
  TranscriptionTask,
} from "./types/api";

function apiErrorMessage(error: unknown): string {
  if (error instanceof AxiosError) {
    const detail = error.response?.data?.detail;
    if (typeof detail === "string") {
      return detail;
    }
    return error.message;
  }
  if (error instanceof Error) {
    return error.message;
  }
  return "Unexpected frontend error.";
}

function isRunning(status: TaskStatus | undefined): boolean {
  return status === "PENDING" || status === "PROCESSING";
}

const LANGUAGE_INITIAL_PROMPTS: Record<string, string> = {
  "zh-tw": "这是一篇繁體中文的內容，使用台灣習慣用語、標點符號與字體。",
  "zh-cn": "这是一篇简体中文的内容，使用中国大陆习惯用语、标点符号与字体。",
};

const DEFAULT_MODELS: ModelRecord[] = ["tiny", "base", "small", "medium", "large-v3"].map(
  (name) => ({
    name,
    label: name.replace("-", " ").replace(".", " ").replace(/\b\w/g, (letter) =>
      letter.toUpperCase(),
    ),
    source: "builtin",
    model_reference: name,
    resolved_model: name,
    description: "Built-in Whisper model selector.",
    builtin: true,
    created_at: null,
  }),
);

export default function App() {
  const [hardware, setHardware] = useState<HardwareProfile | null>(null);
  const [isHardwareLoading, setIsHardwareLoading] = useState(false);
  const [models, setModels] = useState<ModelRecord[]>(DEFAULT_MODELS);
  const [isModelsLoading, setIsModelsLoading] = useState(false);
  const [customModelReference, setCustomModelReference] = useState("");
  const [customModelName, setCustomModelName] = useState("");
  const [customModelSource, setCustomModelSource] = useState<"local_path" | "api">(
    "local_path",
  );
  const [isImportingModel, setIsImportingModel] = useState(false);
  const [modelSize, setModelSize] = useState("base");
  const [language, setLanguage] = useState("auto");
  const [quantization, setQuantization] = useState<Quantization | "auto">("auto");
  const [file, setFile] = useState<File | null>(null);
  const [taskId, setTaskId] = useState<string | null>(null);
  const [task, setTask] = useState<TranscriptionTask | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [toasts, setToasts] = useState<ToastMessage[]>([]);
  const toastId = useRef(0);

  const taskRunning = isSubmitting || isRunning(task?.status);
  const canSubmit = Boolean(file) && !taskRunning;
  const mediaPreviewUrl = useMemo(() => {
    if (!file) {
      return null;
    }
    return URL.createObjectURL(file);
  }, [file]);

  useEffect(() => {
    return () => {
      if (mediaPreviewUrl) {
        URL.revokeObjectURL(mediaPreviewUrl);
      }
    };
  }, [mediaPreviewUrl]);

  const pushToast = useCallback(
    (tone: ToastTone, title: string, description?: string) => {
      toastId.current += 1;
      const id = toastId.current;
      setToasts((current) => [...current, { id, tone, title, description }]);
      window.setTimeout(() => {
        setToasts((current) => current.filter((toast) => toast.id !== id));
      }, tone === "error" ? 7000 : 4400);
    },
    [],
  );

  const loadHardware = useCallback(async () => {
    setIsHardwareLoading(true);
    try {
      setHardware(await fetchHardware());
    } catch (error) {
      pushToast("error", "Hardware detection failed", apiErrorMessage(error));
    } finally {
      setIsHardwareLoading(false);
    }
  }, [pushToast]);

  useEffect(() => {
    void loadHardware();
  }, [loadHardware]);

  const loadModels = useCallback(async () => {
    setIsModelsLoading(true);
    try {
      const response = await fetchModels();
      setModels(response.models.length > 0 ? response.models : DEFAULT_MODELS);
    } catch (error) {
      setModels(DEFAULT_MODELS);
      pushToast("error", "Model list failed", apiErrorMessage(error));
    } finally {
      setIsModelsLoading(false);
    }
  }, [pushToast]);

  useEffect(() => {
    void loadModels();
  }, [loadModels]);

  useEffect(() => {
    if (!taskId) {
      return undefined;
    }

    const activeTaskId = taskId;
    let cancelled = false;

    async function pollTask() {
      try {
        const nextTask = await fetchTask(activeTaskId);
        if (cancelled) {
          return;
        }
        setTask(nextTask);
        if (nextTask.status === "COMPLETED") {
          window.clearInterval(intervalId);
          pushToast("success", "Transcription complete", "Subtitle exports are ready.");
        }
        if (nextTask.status === "FAILED") {
          window.clearInterval(intervalId);
          pushToast("error", "Transcription failed", nextTask.error || nextTask.message);
        }
      } catch (error) {
        if (!cancelled) {
          pushToast("error", "Task polling failed", apiErrorMessage(error));
        }
      }
    }

    const intervalId = window.setInterval(() => {
      void pollTask();
    }, 2000);
    void pollTask();

    return () => {
      cancelled = true;
      window.clearInterval(intervalId);
    };
  }, [taskId, pushToast]);

  const resultTask = useMemo(
    () => (task?.status === "COMPLETED" ? task : null),
    [task],
  );

  async function handleSubmit() {
    if (!file) {
      pushToast("info", "Choose a media file first");
      return;
    }

    setIsSubmitting(true);
    setTask(null);
    setTaskId(null);

    try {
      const response = await submitTranscription({
        file,
        modelSize,
        language,
        quantization,
        initialPrompt: LANGUAGE_INITIAL_PROMPTS[language] ?? null,
      });
      setTaskId(response.task_id);
      setTask({
        task_id: response.task_id,
        status: response.status,
        progress: 0,
        message: "Task queued.",
        result: null,
        error: null,
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString(),
      });
      pushToast("success", "Task submitted", "Polling backend status every 2 seconds.");
    } catch (error) {
      pushToast("error", "Submission failed", apiErrorMessage(error));
    } finally {
      setIsSubmitting(false);
    }
  }

  function resetTask() {
    setTaskId(null);
    setTask(null);
    setFile(null);
  }

  function handleUseCustomModel() {
    const reference = customModelReference.trim();
    if (!reference) {
      pushToast("info", "Enter a model reference first");
      return;
    }
    setModelSize(reference);
    pushToast("success", "Custom model selected", reference);
  }

  async function handleImportCustomModel() {
    const reference = customModelReference.trim();
    if (!reference) {
      pushToast("info", "Enter a model reference first");
      return;
    }

    setIsImportingModel(true);
    try {
      const savedModel = await importModel({
        modelReference: reference,
        source: customModelSource,
        name: customModelName || null,
      });
      setModels((current) => [
        ...current.filter((model) => model.name !== savedModel.name),
        savedModel,
      ]);
      setModelSize(savedModel.name);
      setCustomModelReference("");
      setCustomModelName("");
      pushToast("success", "Selector saved", `${savedModel.label} is ready to select.`);
    } catch (error) {
      pushToast("error", "Model import failed", apiErrorMessage(error));
    } finally {
      setIsImportingModel(false);
    }
  }

  return (
    <div className="min-h-screen text-[#172033]">
      <Header
        hardware={hardware}
        isLoading={isHardwareLoading}
        onRefresh={loadHardware}
      />

      <main className="mx-auto grid w-full max-w-7xl gap-5 px-4 py-6 sm:px-6 lg:grid-cols-[390px_1fr] lg:px-8">
        <div className="space-y-5">
          <ConfigurationPanel
            modelSize={modelSize}
            models={models}
            isModelsLoading={isModelsLoading}
            customModelReference={customModelReference}
            customModelName={customModelName}
            customModelSource={customModelSource}
            isImportingModel={isImportingModel}
            language={language}
            quantization={quantization}
            disabled={taskRunning}
            onModelSizeChange={setModelSize}
            onCustomModelReferenceChange={setCustomModelReference}
            onCustomModelNameChange={setCustomModelName}
            onCustomModelSourceChange={setCustomModelSource}
            onUseCustomModel={handleUseCustomModel}
            onImportCustomModel={handleImportCustomModel}
            onRefreshModels={loadModels}
            onLanguageChange={setLanguage}
            onQuantizationChange={setQuantization}
          />

          <section className="rounded-lg border border-white/70 bg-white/78 p-4 shadow-soft shadow-stone-200/60 backdrop-blur-xl sm:p-5">
            <div className="flex items-center justify-between gap-4">
              <div className="min-w-0">
                <h2 className="text-base font-semibold text-[#172033]">Run</h2>
                <p className="mt-1 text-sm text-stone-500">
                  {taskRunning ? "Transcription in progress" : "Submit selected media"}
                </p>
              </div>
              {task ? (
                <button
                  type="button"
                  onClick={resetTask}
                  className="grid h-10 w-10 place-items-center rounded-lg border border-stone-200 bg-white text-stone-600 transition hover:border-stone-300 hover:bg-stone-50"
                  title="Reset task"
                  aria-label="Reset task"
                >
                  <RotateCcw className="h-4 w-4" aria-hidden="true" />
                </button>
              ) : null}
            </div>

            <button
              type="button"
              onClick={handleSubmit}
              disabled={!canSubmit}
              className="mt-4 inline-flex h-12 w-full items-center justify-center gap-2 rounded-lg bg-[#172033] px-4 text-sm font-semibold text-white shadow-sm transition hover:bg-[#22304c] disabled:cursor-not-allowed disabled:bg-stone-300"
            >
              <Play className="h-4 w-4" aria-hidden="true" />
              Start Transcription
            </button>
          </section>
        </div>

        <div className="space-y-5">
          {taskRunning || task?.status === "FAILED" ? (
            <ProgressPanel task={task} isSubmitting={isSubmitting} />
          ) : resultTask ? (
            <ResultsPanel
              task={resultTask}
              mediaFile={file}
              mediaUrl={mediaPreviewUrl}
              onReset={resetTask}
            />
          ) : (
            <FileDropzone
              file={file}
              disabled={taskRunning}
              onFileSelected={setFile}
              onClear={() => setFile(null)}
            />
          )}

          {task?.status === "FAILED" ? (
            <section className="rounded-lg border border-rose-200 bg-rose-50 p-4 text-rose-900">
              <h2 className="text-base font-semibold">Task Failed</h2>
              <p className="mt-2 text-sm">{task.error || task.message}</p>
              <button
                type="button"
                onClick={resetTask}
                className="mt-4 inline-flex h-10 items-center gap-2 rounded-lg border border-rose-200 bg-white px-4 text-sm font-semibold text-rose-700 transition hover:border-rose-300"
              >
                <RotateCcw className="h-4 w-4" aria-hidden="true" />
                Reset
              </button>
            </section>
          ) : null}
        </div>
      </main>

      <ToastStack
        toasts={toasts}
        onDismiss={(id) =>
          setToasts((current) => current.filter((toast) => toast.id !== id))
        }
      />
    </div>
  );
}
