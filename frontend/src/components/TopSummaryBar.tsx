import { Flame, Scale, Settings, Utensils, AlertCircle } from 'lucide-react';
import type { DailySummaryDto } from '../types';

interface Props {
  today: DailySummaryDto | null;
  targetWeightJin: number;
  onOpenSettings: () => void;
}

export function TopSummaryBar({ today, targetWeightJin, onOpenSettings }: Props) {
  const intake = today?.intakeKcal ?? 0;
  const budget = today?.budgetKcal ?? 1900;
  const remaining = today?.remainingKcal ?? budget;
  const workout = today?.workoutKcal ?? 0;
  const ratio = Math.min(100, Math.round((intake / Math.max(1, budget)) * 100));
  const overBudget = remaining < 0;

  return (
    <header className="sticky top-0 z-30 border-b border-zinc-200/80 bg-[#F7F7F5]/92 backdrop-blur-md">
      <div className="mx-auto flex max-w-6xl items-center justify-between gap-3 px-4 py-2.5">
        <div className="flex items-center gap-2.5">
          <img src="/favicon.svg" alt="Delta" className="h-8 w-8 rounded-lg shadow-2xs" />
          <div>
            <div className="flex items-baseline gap-1.5">
              <span className="text-sm font-semibold tracking-tight text-zinc-900">Delta</span>
              <span className="text-xs text-zinc-400">轻迹</span>
            </div>
            <p className="hidden text-[11px] text-zinc-500 sm:block">记下三餐与风，静候微小的改变</p>
          </div>
        </div>

        <div className="flex flex-1 items-center justify-end gap-2 sm:gap-3">
          <div className="flex items-center gap-3 rounded-xl border border-zinc-200 bg-white px-3 py-1.5 text-xs shadow-2xs">
            <div className="flex items-center gap-1.5">
              <Utensils className="h-3.5 w-3.5 text-amber-600" />
              <span className="hidden text-zinc-500 sm:inline">今日</span>
              <span className="tabular-nums font-semibold text-zinc-900">{intake}</span>
              <span className="tabular-nums text-zinc-400">/ {budget}</span>
              <span
                className={`hidden rounded px-1.5 py-0.5 text-[10px] font-medium tabular-nums md:inline ${
                  overBudget ? 'bg-rose-50 text-rose-600' : 'bg-emerald-50 text-emerald-700'
                }`}
              >
                {overBudget ? `超 ${Math.abs(remaining)}` : `余 ${remaining}`}
              </span>
            </div>

            <div className="h-3 w-px bg-zinc-200" />

            <div className="flex items-center gap-1">
              <Flame className="h-3.5 w-3.5 text-sky-600" />
              <span className="tabular-nums font-semibold text-zinc-900">{workout}</span>
              <span className="hidden text-zinc-400 sm:inline">kcal</span>
            </div>

            <div className="h-3 w-px bg-zinc-200" />

            <div className="flex items-center gap-1">
              <Scale className="h-3.5 w-3.5 text-violet-600" />
              <span className="tabular-nums font-semibold text-zinc-900">
                {today?.weightJin !== null && today?.weightJin !== undefined ? `${today.weightJin}` : '--'}
              </span>
              <span className="text-zinc-400">斤</span>
              {today?.movingAvg7Jin ? (
                <span className="hidden text-[11px] text-zinc-400 tabular-nums lg:inline">
                  (均 {today.movingAvg7Jin} · 目标 {targetWeightJin})
                </span>
              ) : null}
            </div>
          </div>

          {today && today.draftCount > 0 ? (
            <div
              title="有 AI 解析出的待确认草稿，确认后计入统计"
              className="hidden items-center gap-1 rounded-lg border border-amber-200 bg-amber-50 px-2 py-1.5 text-[11px] font-medium text-amber-700 sm:flex"
            >
              <AlertCircle className="h-3.5 w-3.5" />
              <span>{today.draftCount} 待确认</span>
            </div>
          ) : null}

          <button
            type="button"
            onClick={onOpenSettings}
            className="flex h-8 w-8 items-center justify-center rounded-lg border border-zinc-200 bg-white text-zinc-600 transition hover:border-zinc-300 hover:text-zinc-900"
            title="设置与 AI 接口"
          >
            <Settings className="h-4 w-4" />
          </button>
        </div>
      </div>

      {/* Slim calorie progress bar */}
      <div className="h-0.5 w-full bg-zinc-200/70">
        <div
          className={`h-full transition-all duration-300 ${overBudget ? 'bg-rose-500' : 'bg-zinc-900'}`}
          style={{ width: `${ratio}%` }}
        />
      </div>
    </header>
  );
}
