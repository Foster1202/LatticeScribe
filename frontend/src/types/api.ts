export type BackendName = "mlx-whisper" | "faster-whisper";
export type DeviceName = "mlx" | "cuda" | "cpu";
export type Quantization = "int8" | "float16";
export type TaskStatus = "PENDING" | "PROCESSING" | "COMPLETED" | "FAILED";
export type SubtitleFormat = "srt" | "vtt";
export type ModelSource = "builtin" | "local_path" | "api" | "direct";

export interface HardwareProfile {
  system: string;
  machine: string;
  processor: string;
  is_apple_silicon: boolean;
  mlx_available: boolean;
  faster_whisper_available: boolean;
  cuda_available: boolean;
  cuda_device_count: number;
  selected_backend: BackendName | null;
  selected_device: DeviceName | null;
  routing_reason: string;
}

export interface TranscriptionSegment {
  start: number;
  end: number;
  text: string;
}

export interface TranscriptionResult {
  model_size: string;
  model_label?: string | null;
  model_source?: ModelSource;
  model_reference?: string;
  resolved_model?: string;
  language: string;
  quantization: Quantization;
  initial_prompt?: string | null;
  backend: BackendName;
  device: DeviceName;
  segment_count: number;
  segments: TranscriptionSegment[];
  available_formats: SubtitleFormat[];
}

export interface TranscribeResponse {
  task_id: string;
  status: TaskStatus;
  status_url: string;
}

export interface TranscriptionTask {
  task_id: string;
  status: TaskStatus;
  progress: number;
  message: string;
  result: TranscriptionResult | null;
  error: string | null;
  created_at: string;
  updated_at: string;
}

export interface TranscriptionRequest {
  file: File;
  modelSize: string;
  language: string;
  quantization: Quantization | "auto";
  initialPrompt?: string | null;
}

export interface ModelRecord {
  name: string;
  label: string;
  source: ModelSource;
  model_reference: string;
  resolved_model: string;
  description: string | null;
  builtin: boolean;
  created_at: string | null;
}

export interface ModelListResponse {
  models: ModelRecord[];
  registry_path: string;
}

export interface ModelImportRequest {
  modelReference: string;
  source: "local_path" | "api";
  name?: string | null;
  description?: string | null;
}
