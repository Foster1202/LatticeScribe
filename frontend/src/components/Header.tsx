import { Cpu, RefreshCw, ServerCrash, Zap } from "lucide-react";
import appIconUrl from "../../../images/icon.png";
import type { HardwareProfile } from "../types/api";

interface HeaderProps {
  hardware: HardwareProfile | null;
  isLoading: boolean;
  onRefresh: () => void;
}

function hardwareLabel(hardware: HardwareProfile | null, isLoading: boolean): string {
  if (!hardware) {
    return isLoading ? "Detecting hardware" : "Backend offline";
  }
  if (!hardware.selected_backend || !hardware.selected_device) {
    return "Backend unavailable";
  }
  if (hardware.selected_device === "mlx") {
    return "Apple Silicon / MLX Active";
  }
  if (hardware.selected_device === "cuda") {
    const count = hardware.cuda_device_count || 1;
    return `CUDA Active (${count})`;
  }
  return "CPU / faster-whisper";
}

function badgeClass(hardware: HardwareProfile | null, isLoading: boolean): string {
  if (!hardware) {
    return isLoading
      ? "border-stone-200 bg-white/75 text-stone-700"
      : "border-rose-200 bg-rose-50 text-rose-700";
  }
  if (!hardware.selected_backend) {
    return "border-rose-200 bg-rose-50 text-rose-700";
  }
  if (hardware.selected_device === "cuda") {
    return "border-emerald-200 bg-emerald-50 text-emerald-700";
  }
  if (hardware.selected_device === "mlx") {
    return "border-teal-200 bg-teal-50 text-teal-700";
  }
  return "border-amber-200 bg-amber-50 text-amber-800";
}

export function Header({ hardware, isLoading, onRefresh }: HeaderProps) {
  const Icon = hardware?.selected_backend ? Zap : hardware || !isLoading ? ServerCrash : Cpu;
  const statusText =
    hardware?.routing_reason ||
    (isLoading ? "Reading local acceleration profile." : "FastAPI backend is not reachable.");

  return (
    <header className="flex flex-col gap-4 border-b border-white/70 bg-white/72 px-4 py-4 shadow-insetLine backdrop-blur-xl sm:px-6 lg:px-8">
      <div className="mx-auto flex w-full max-w-7xl flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex min-w-0 items-center gap-3">
          <div className="grid h-11 w-11 shrink-0 place-items-center overflow-hidden rounded-lg bg-white shadow-soft ring-1 ring-stone-200">
            <img
              src={appIconUrl}
              alt=""
              className="h-full w-full object-cover"
              aria-hidden="true"
            />
          </div>
          <div className="min-w-0">
            <h1 className="text-xl font-semibold text-[#172033] sm:text-2xl">
              LatticeScribe
            </h1>
            <p className="mt-1 truncate text-sm text-stone-500">
              Local Transcription Studio
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <div
            className={`inline-flex h-10 max-w-full items-center gap-2 rounded-lg border px-3 text-sm font-medium ${badgeClass(
              hardware,
              isLoading,
            )}`}
            title={statusText}
          >
            <Icon className="h-4 w-4 shrink-0" aria-hidden="true" />
            <span className="truncate">{hardwareLabel(hardware, isLoading)}</span>
          </div>
          <button
            type="button"
            onClick={onRefresh}
            className="grid h-10 w-10 place-items-center rounded-lg border border-stone-200 bg-white text-stone-600 shadow-sm transition hover:border-teal-300 hover:text-teal-700 disabled:cursor-not-allowed disabled:opacity-60"
            disabled={isLoading}
            title="Refresh hardware status"
            aria-label="Refresh hardware status"
          >
            <RefreshCw
              className={`h-4 w-4 ${isLoading ? "animate-spin" : ""}`}
              aria-hidden="true"
            />
          </button>
        </div>
      </div>
    </header>
  );
}
