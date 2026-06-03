import {
  ChevronDown,
  Database,
  FolderInput,
  Gauge,
  Languages,
  RefreshCw,
  Save,
  SlidersHorizontal,
} from "lucide-react";
import { useState } from "react";
import type { ModelRecord, Quantization } from "../types/api";

interface ConfigurationPanelProps {
  modelSize: string;
  models: ModelRecord[];
  isModelsLoading: boolean;
  customModelReference: string;
  customModelName: string;
  customModelSource: "local_path" | "api";
  isImportingModel: boolean;
  language: string;
  quantization: Quantization | "auto";
  disabled: boolean;
  onModelSizeChange: (value: string) => void;
  onCustomModelReferenceChange: (value: string) => void;
  onCustomModelNameChange: (value: string) => void;
  onCustomModelSourceChange: (value: "local_path" | "api") => void;
  onUseCustomModel: () => void;
  onImportCustomModel: () => void;
  onRefreshModels: () => void;
  onLanguageChange: (value: string) => void;
  onQuantizationChange: (value: Quantization | "auto") => void;
}

const LANGUAGE_OPTIONS = [
  { value: "auto", label: "Auto detect" },
  { value: "en", label: "English" },
  { value: "es", label: "Spanish" },
  { value: "fr", label: "French" },
  { value: "de", label: "German" },
  { value: "ja", label: "Japanese" },
  { value: "ko", label: "Korean" },
  { value: "zh-cn", label: "Chinese (Mandarin, Simplified)" },
  { value: "zh-tw", label: "Chinese (Mandarin, Traditional)" },
];
const QUANTIZATION_OPTIONS: Array<{
  value: Quantization | "auto";
  label: string;
  detail: string;
}> = [
  { value: "auto", label: "Auto", detail: "Backend" },
  { value: "int8", label: "INT8", detail: "Memory" },
  { value: "float16", label: "FP16", detail: "GPU" },
];

export function ConfigurationPanel({
  modelSize,
  models,
  isModelsLoading,
  customModelReference,
  customModelName,
  customModelSource,
  isImportingModel,
  language,
  quantization,
  disabled,
  onModelSizeChange,
  onCustomModelReferenceChange,
  onCustomModelNameChange,
  onCustomModelSourceChange,
  onUseCustomModel,
  onImportCustomModel,
  onRefreshModels,
  onLanguageChange,
  onQuantizationChange,
}: ConfigurationPanelProps) {
  const [isCustomModelOpen, setIsCustomModelOpen] = useState(false);
  const customModelReady = customModelReference.trim().length > 0;
  const directModelSelected =
    modelSize.trim().length > 0 &&
    !models.some(
      (model) =>
        modelSize === model.name ||
        modelSize === model.model_reference ||
        modelSize === model.resolved_model,
    );

  return (
    <section className="rounded-lg border border-white/70 bg-white/78 p-4 shadow-soft shadow-stone-200/60 backdrop-blur-xl sm:p-5">
      <div className="mb-5 flex items-center gap-3">
        <div className="grid h-9 w-9 place-items-center rounded-lg bg-teal-50 text-teal-700">
          <SlidersHorizontal className="h-4 w-4" aria-hidden="true" />
        </div>
        <div>
          <h2 className="text-base font-semibold text-[#172033]">Configuration</h2>
          <p className="text-sm text-stone-500">Model, language, and memory profile</p>
        </div>
      </div>

      <div className="space-y-5">
        <div>
          <div className="mb-2 flex items-center justify-between gap-3">
            <div className="flex items-center gap-2 text-sm font-medium text-stone-700">
              <Gauge className="h-4 w-4 text-teal-700" aria-hidden="true" />
              <span>Model</span>
            </div>
            <button
              type="button"
              onClick={onRefreshModels}
              disabled={disabled || isModelsLoading}
              className="inline-flex h-8 items-center gap-1.5 rounded-lg border border-stone-200 bg-white px-2.5 text-xs font-semibold text-stone-600 transition hover:border-teal-300 hover:text-teal-700 disabled:cursor-not-allowed disabled:opacity-60"
            >
              <RefreshCw
                className={`h-3.5 w-3.5 ${isModelsLoading ? "animate-spin" : ""}`}
                aria-hidden="true"
              />
              Models
            </button>
          </div>
          <div className="grid grid-cols-[repeat(auto-fit,minmax(92px,1fr))] gap-2">
            {models.map((option) => {
              const selected =
                modelSize === option.name ||
                modelSize === option.model_reference ||
                modelSize === option.resolved_model;
              const sourceLabel =
                option.source === "builtin"
                  ? "Built-in"
                  : option.source === "local_path"
                    ? "Local"
                    : "API";
              return (
                <button
                  key={`${option.source}-${option.name}`}
                  type="button"
                  onClick={() => onModelSizeChange(option.name)}
                  disabled={disabled}
                  className={`min-h-12 min-w-0 rounded-lg border px-2 py-2 text-left transition ${
                    selected
                      ? "border-teal-500 bg-teal-600 text-white shadow-sm"
                      : "border-stone-200 bg-white text-stone-700 hover:border-teal-300 hover:bg-teal-50"
                  } disabled:cursor-not-allowed disabled:opacity-60`}
                  title={option.resolved_model}
                >
                  <span className="block truncate text-sm font-semibold">
                    {option.label}
                  </span>
                  <span
                    className={`block truncate text-xs ${
                      selected ? "text-teal-50" : "text-stone-500"
                    }`}
                  >
                    {sourceLabel}
                  </span>
                </button>
              );
            })}
          </div>
          {directModelSelected ? (
            <div className="mt-2 rounded-lg border border-teal-200 bg-teal-50 px-3 py-2">
              <p className="text-xs font-medium uppercase text-teal-700">
                Direct custom model
              </p>
              <p className="mt-1 truncate text-sm font-semibold text-teal-900">
                {modelSize}
              </p>
            </div>
          ) : null}

          <div className="mt-3 rounded-lg border border-stone-200 bg-white">
            <button
              type="button"
              onClick={() => setIsCustomModelOpen((current) => !current)}
              className="flex w-full items-center justify-between gap-3 rounded-lg px-3 py-3 text-left transition hover:bg-stone-50"
              aria-expanded={isCustomModelOpen}
            >
              <span className="flex min-w-0 items-center gap-2">
                <Database className="h-4 w-4 shrink-0 text-indigo-600" aria-hidden="true" />
                <span className="min-w-0">
                  <span className="block text-sm font-medium text-stone-700">
                    Custom model
                  </span>
                  <span className="block truncate text-xs text-stone-500">
                    Local path or backend model ID
                  </span>
                </span>
              </span>
              <ChevronDown
                className={`h-4 w-4 shrink-0 text-stone-500 transition-transform ${
                  isCustomModelOpen ? "rotate-180" : ""
                }`}
                aria-hidden="true"
              />
            </button>

            {isCustomModelOpen ? (
              <div className="border-t border-stone-200 p-3">
                <div className="grid grid-cols-2 gap-2">
                  {[
                    { value: "local_path" as const, label: "Local path" },
                    { value: "api" as const, label: "API ID" },
                  ].map((option) => {
                    const selected = customModelSource === option.value;
                    return (
                      <button
                        key={option.value}
                        type="button"
                        onClick={() => onCustomModelSourceChange(option.value)}
                        disabled={disabled}
                        className={`h-10 rounded-lg border px-3 text-sm font-semibold transition ${
                          selected
                            ? "border-indigo-500 bg-indigo-50 text-indigo-800"
                            : "border-stone-200 bg-white text-stone-700 hover:border-indigo-300"
                        } disabled:cursor-not-allowed disabled:opacity-60`}
                      >
                        {option.label}
                      </button>
                    );
                  })}
                </div>

                <label className="mt-3 block">
                  <span className="mb-1 block text-xs font-medium uppercase text-stone-500">
                    {customModelSource === "local_path"
                      ? "Model folder path"
                      : "Model ID"}
                  </span>
                  <input
                    value={customModelReference}
                    onChange={(event) => onCustomModelReferenceChange(event.target.value)}
                    disabled={disabled}
                    placeholder={
                      customModelSource === "local_path"
                        ? "/models/faster-whisper-large-v3"
                        : "mlx-community/whisper-large-v3-turbo"
                    }
                    className="h-11 w-full rounded-lg border border-stone-200 bg-white px-3 text-sm font-medium text-stone-800 shadow-sm transition placeholder:text-stone-400 hover:border-indigo-300 disabled:cursor-not-allowed disabled:opacity-60"
                  />
                </label>

                <label className="mt-3 block">
                  <span className="mb-1 block text-xs font-medium uppercase text-stone-500">
                    Selector name
                  </span>
                  <input
                    value={customModelName}
                    onChange={(event) => onCustomModelNameChange(event.target.value)}
                    disabled={disabled}
                    placeholder="Optional selector name"
                    className="h-11 w-full rounded-lg border border-stone-200 bg-white px-3 text-sm font-medium text-stone-800 shadow-sm transition placeholder:text-stone-400 hover:border-indigo-300 disabled:cursor-not-allowed disabled:opacity-60"
                  />
                </label>

                <div className="mt-3 grid grid-cols-2 gap-2">
                  <button
                    type="button"
                    onClick={onUseCustomModel}
                    disabled={disabled || !customModelReady}
                    className="inline-flex h-10 items-center justify-center gap-2 rounded-lg border border-stone-200 bg-white px-3 text-sm font-semibold text-stone-700 transition hover:border-teal-300 hover:text-teal-700 disabled:cursor-not-allowed disabled:opacity-60"
                  >
                    <FolderInput className="h-4 w-4" aria-hidden="true" />
                    Use once
                  </button>
                  <button
                    type="button"
                    onClick={onImportCustomModel}
                    disabled={disabled || !customModelReady || isImportingModel}
                    className="inline-flex h-10 items-center justify-center gap-2 rounded-lg bg-indigo-600 px-3 text-sm font-semibold text-white transition hover:bg-indigo-700 disabled:cursor-not-allowed disabled:bg-stone-300"
                  >
                    <Save className="h-4 w-4" aria-hidden="true" />
                    {isImportingModel ? "Saving" : "Save selector"}
                  </button>
                </div>
              </div>
            ) : null}
          </div>
        </div>

        <div className="grid gap-4">
          <label className="block">
            <span className="mb-2 flex items-center gap-2 text-sm font-medium text-stone-700">
              <Languages className="h-4 w-4 text-indigo-600" aria-hidden="true" />
              <span>Language</span>
            </span>
            <select
              value={language}
              onChange={(event) => onLanguageChange(event.target.value)}
              disabled={disabled}
              className="h-12 w-full rounded-lg border border-stone-200 bg-white px-3 text-sm font-medium text-stone-800 shadow-sm transition hover:border-indigo-300 disabled:cursor-not-allowed disabled:opacity-60"
            >
              {LANGUAGE_OPTIONS.map((option) => (
                <option key={option.value} value={option.value}>
                  {option.label}
                </option>
              ))}
            </select>
          </label>

          <div>
            <div className="mb-2 flex items-center gap-2 text-sm font-medium text-stone-700">
              <SlidersHorizontal className="h-4 w-4 text-amber-600" aria-hidden="true" />
              <span>Quantization</span>
            </div>
            <div className="grid grid-cols-[repeat(auto-fit,minmax(96px,1fr))] gap-2">
              {QUANTIZATION_OPTIONS.map((option) => {
                const selected = quantization === option.value;
                return (
                  <button
                    key={option.value}
                    type="button"
                    onClick={() => onQuantizationChange(option.value)}
                    disabled={disabled}
                    className={`min-h-12 min-w-0 rounded-lg border px-3 py-2 text-left transition ${
                      selected
                        ? "border-amber-500 bg-amber-50 text-amber-900"
                        : "border-stone-200 bg-white text-stone-700 hover:border-amber-300"
                    } disabled:cursor-not-allowed disabled:opacity-60`}
                    title={`${option.label} ${option.detail}`}
                  >
                    <span className="block truncate text-sm font-semibold">
                      {option.label}
                    </span>
                    <span className="block truncate text-xs text-stone-500">
                      {option.detail}
                    </span>
                  </button>
                );
              })}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
