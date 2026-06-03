import { Activity, CheckCircle2, Loader2, XCircle } from "lucide-react";
import type { TranscriptionTask } from "../types/api";

interface ProgressPanelProps {
  task: TranscriptionTask | null;
  isSubmitting: boolean;
}

function statusLabel(task: TranscriptionTask | null, isSubmitting: boolean): string {
  if (isSubmitting) {
    return "Uploading media.";
  }
  if (!task) {
    return "Preparing task.";
  }
  return task.message || task.status;
}

function statusIcon(task: TranscriptionTask | null, isSubmitting: boolean) {
  if (task?.status === "COMPLETED") {
    return CheckCircle2;
  }
  if (task?.status === "FAILED") {
    return XCircle;
  }
  if (isSubmitting || task?.status === "PENDING" || task?.status === "PROCESSING") {
    return Loader2;
  }
  return Activity;
}

export function ProgressPanel({ task, isSubmitting }: ProgressPanelProps) {
  const progress = isSubmitting ? 4 : task?.progress ?? 0;
  const Icon = statusIcon(task, isSubmitting);
  const failed = task?.status === "FAILED";
  const complete = task?.status === "COMPLETED";

  return (
    <section className="rounded-lg border border-white/70 bg-white/82 p-5 shadow-soft shadow-stone-200/60 backdrop-blur-xl">
      <div className="flex flex-col gap-5 md:flex-row md:items-center">
        <div className="relative grid h-28 w-28 shrink-0 place-items-center rounded-full bg-stone-50 ring-1 ring-stone-200">
          <div
            className="absolute inset-2 rounded-full"
            style={{
              background: `conic-gradient(${
                failed ? "#e11d48" : complete ? "#059669" : "#0d9488"
              } ${progress * 3.6}deg, #e7e5e4 0deg)`,
            }}
            aria-hidden="true"
          />
          <div className="relative grid h-[86px] w-[86px] place-items-center rounded-full bg-white">
            <Icon
              className={`h-8 w-8 ${
                failed
                  ? "text-rose-600"
                  : complete
                    ? "text-emerald-600"
                    : "animate-spin text-teal-700"
              }`}
              aria-hidden="true"
            />
          </div>
        </div>

        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <p className="text-sm font-medium uppercase text-stone-500">
                {task?.status || "PENDING"}
              </p>
              <h2 className="mt-1 text-2xl font-semibold text-[#172033]">
                {statusLabel(task, isSubmitting)}
              </h2>
            </div>
            <div className="rounded-lg border border-stone-200 bg-stone-50 px-3 py-2 text-lg font-semibold text-stone-800">
              {Math.round(progress)}%
            </div>
          </div>

          <div className="mt-5 h-3 overflow-hidden rounded-full bg-stone-200">
            <div
              className={`h-full rounded-full transition-all duration-500 ${
                failed
                  ? "bg-rose-600"
                  : complete
                    ? "bg-emerald-600"
                    : "progress-stripe bg-teal-600"
              }`}
              style={{ width: `${Math.max(2, progress)}%` }}
            />
          </div>

          <div className="mt-4 grid gap-2 text-sm text-stone-500 sm:grid-cols-3">
            <span>Task: {task?.task_id.slice(0, 10) || "creating"}</span>
            <span>Started: {task ? new Date(task.created_at).toLocaleTimeString() : "-"}</span>
            <span>Updated: {task ? new Date(task.updated_at).toLocaleTimeString() : "-"}</span>
          </div>
        </div>
      </div>
    </section>
  );
}
