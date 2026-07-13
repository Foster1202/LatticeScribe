import axios from "axios";
import type {
  HardwareProfile,
  ModelImportRequest,
  ModelListResponse,
  ModelRecord,
  SubtitleFormat,
  TranscribeResponse,
  TranscriptionRequest,
  TranscriptionTask,
} from "../types/api";
import { normalizeApiBaseUrl } from "./apiBase";

// Keep the selection compile-time-visible so Vite removes the browser-only
// localhost fallback entirely from desktop production bundles.
export const API_BASE_URL = normalizeApiBaseUrl(
  import.meta.env.VITE_API_BASE_URL !== undefined
    ? import.meta.env.VITE_API_BASE_URL
    : import.meta.env.VITE_LATTICESCRIBE_DESKTOP === "1"
      ? ""
      : "http://localhost:8000",
);

const api = axios.create({
  baseURL: API_BASE_URL,
  timeout: 30_000,
});

export async function fetchHardware(): Promise<HardwareProfile> {
  const response = await api.get<HardwareProfile>("/api/hardware");
  return response.data;
}

export async function fetchModels(): Promise<ModelListResponse> {
  const response = await api.get<ModelListResponse>("/api/models");
  return response.data;
}

export async function importModel(
  request: ModelImportRequest,
): Promise<ModelRecord> {
  const response = await api.post<ModelRecord>("/api/models/import", {
    model_reference: request.modelReference,
    source: request.source,
    name: request.name || null,
    description: request.description || null,
  });
  return response.data;
}

export async function submitTranscription(
  request: TranscriptionRequest,
): Promise<TranscribeResponse> {
  const formData = new FormData();
  formData.append("file", request.file);
  formData.append("model_size", request.modelSize);
  formData.append("language", request.language);
  if (request.initialPrompt) {
    formData.append("initial_prompt", request.initialPrompt);
  }

  if (request.quantization !== "auto") {
    formData.append("quantization", request.quantization);
  }

  const response = await api.post<TranscribeResponse>("/api/transcribe", formData);
  return response.data;
}

export async function fetchTask(taskId: string): Promise<TranscriptionTask> {
  const response = await api.get<TranscriptionTask>(`/api/tasks/${taskId}`);
  return response.data;
}

export function subtitleDownloadUrl(
  taskId: string,
  format: SubtitleFormat,
): string {
  return `${API_BASE_URL}/api/download/${taskId}?format=${format}`;
}

export function mediaPreviewUrl(taskId: string): string {
  return `${API_BASE_URL}/api/media/${taskId}?kind=audio`;
}
