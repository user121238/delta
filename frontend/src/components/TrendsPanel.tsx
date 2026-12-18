import { useEffect, useState } from 'react';
import type { CalorieDayDto, DailySummaryDto, WeightPointDto } from '../types';

interface Props {
  today: DailySummaryDto | null;
  weightPoints: WeightPointDto[];
  calorieDays: CalorieDayDto[];
  targetWeightJin: number;
}

export function TrendsPanel({ today, weightPoints, calorieDays, targetWeightJin }: Props) {
  return (
    <div className="space-y-4">
      {/* Today Macro Strip */}
      <section className="rounded-2xl border border-zinc-200 bg-white p-4">
        <div className="mb-3 flex items-center justify-between">
          <h3 className="text-sm font-semibold text-zinc-900">今日能量账本</h3>
          <span className="text-xs text-zinc-400 tabular-nums">{today?.date ?? '--'}</span>
        </div>
        <div className="grid grid-cols-3 gap-2 text-center">
          <div className="rounded-xl bg-zinc-50 p-2.5">
            <div className="text-[11px] text-zinc-500">已确认摄入</div>
            <div className="mt-0.5 text-base font-semibold text-zinc-900 tabular-nums">
              {today?.intakeKcal ?? 0}
            </div>
            <div className="text-[10px] text-zinc-400">kcal</div>
          </div>
          <div className="rounded-xl bg-zinc-50 p-2.5">
            <div className="text-[11px] text-zinc-500">运动消耗</div>
            <div className="mt-0.5 text-base font-semibold text-sky-700 tabular-nums">
              {today?.workoutKcal ?? 0}
            </div>
            <div className="text-[10px] text-zinc-400">kcal</div>
          </div>
          <div className="rounded-xl bg-zinc-50 p-2.5">
            <div className="text-[11px] text-zinc-500">剩余额度</div>
            <div
              className={`mt-0.5 text-base font-semibold tabular-nums ${
                (today?.remainingKcal ?? 0) < 0 ? 'text-rose-600' : 'text-emerald-700'
              }`}
            >
              {today?.remainingKcal ?? 0}
            </div>
            <div className="text-[10px] text-zinc-400">kcal</div>
          </div>
        </div>
        <div className="mt-2 flex items-center justify-between rounded-xl bg-zinc-50/80 px-3 py-1.5 text-[11px] text-zinc-600 tabular-nums">
          <span>蛋白质 <strong className="text-zinc-900">{today?.proteinG ?? 0}g</strong></span>
          <span className="text-zinc-300">|</span>
          <span>碳水 <strong className="text-zinc-900">{today?.carbsG ?? 0}g</strong></span>
          <span className="text-zinc-300">|</span>
          <span>脂肪 <strong className="text-zinc-900">{today?.fatG ?? 0}g</strong></span>
        </div>
        {today?.hasHighSodium ? (
          <p className="mt-2.5 rounded-lg bg-amber-50 px-2.5 py-1.5 text-[11px] text-amber-800">
            今日含高钠餐食，明早称重若微涨多为储水，注意多喝温水。
          </p>
        ) : null}
      </section>

      {/* Weight Trend Chart */}
      <section className="rounded-2xl border border-zinc-200 bg-white p-4">
        <div className="mb-2 flex items-center justify-between">
          <div>
            <h3 className="text-sm font-semibold text-zinc-900">体重趋势（斤）</h3>
            <p className="text-[11px] text-zinc-400">实线=空腹称重 · 虚线=7日移动均线</p>
          </div>
          <span className="rounded-md bg-violet-50 px-2 py-0.5 text-[11px] font-medium text-violet-700 tabular-nums">
            目标 {targetWeightJin} 斤
          </span>
        </div>
        <WeightSvgChart points={weightPoints} targetWeightJin={targetWeightJin} />
      </section>

      {/* 14-day Calorie Bar Chart */}
      <section className="rounded-2xl border border-zinc-200 bg-white p-4">
        <div className="mb-2 flex items-center justify-between">
          <div>
            <h3 className="text-sm font-semibold text-zinc-900">近14日热量节奏</h3>
            <p className="text-[11px] text-zinc-400">深柱=饮食摄入 · 蓝条=运动消耗</p>
          </div>
        </div>
        <CalorieBarChart days={calorieDays} />
      </section>
    </div>
  );
}

function WeightSvgChart({ points, targetWeightJin }: { points: WeightPointDto[]; targetWeightJin: number }) {
  const [selectedIdx, setSelectedIdx] = useState<number>(() => Math.max(0, points.length - 1));

  useEffect(() => {
    setSelectedIdx(Math.max(0, points.length - 1));
  }, [points.length]);

  if (points.length === 0) {
    return (
      <div className="flex h-36 items-center justify-center rounded-xl border border-dashed border-zinc-200 text-xs text-zinc-400">
        暂无确认的体重记录，发一句“140.2”试试
      </div>
    );
  }

  const safeIdx = Math.min(selectedIdx, points.length - 1);
  const activePoint = points[safeIdx];

  const width = 340;
  const height = 148;
  const padX = 28;
  const padY = 16;

  const vals = points.flatMap((p) => (p.movingAvg7Jin ? [p.weightJin, p.movingAvg7Jin] : [p.weightJin]));
  vals.push(targetWeightJin);
  const rawMin = Math.min(...vals);
  const rawMax = Math.max(...vals);
  const minVal = Math.floor(rawMin - 0.8);
  const maxVal = Math.ceil(rawMax + 0.8);
  const span = Math.max(1, maxVal - minVal);

  const xOf = (idx: number) =>
    points.length === 1 ? width / 2 : padX + (idx / (points.length - 1)) * (width - padX * 2);
  const yOf = (val: number) => height - padY - ((val - minVal) / span) * (height - padY * 2);

  const weightPath = points
    .map((p, i) => `${i === 0 ? 'M' : 'L'} ${xOf(i).toFixed(1)} ${yOf(p.weightJin).toFixed(1)}`)
    .join(' ');

  const avgPath = points
    .map((p, i) => {
      if (p.movingAvg7Jin === null) return '';
      return `${i === 0 ? 'M' : 'L'} ${xOf(i).toFixed(1)} ${yOf(p.movingAvg7Jin).toFixed(1)}`;
    })
    .filter(Boolean)
    .join(' ');

  const targetY = yOf(targetWeightJin);

  return (
    <div className="w-full overflow-hidden">
      <svg viewBox={`0 0 ${width} ${height}`} className="h-40 w-full">
        {/* Horizontal grid */}
        {[minVal, (minVal + maxVal) / 2, maxVal].map((v, idx) => {
          const y = yOf(v);
          return (
            <g key={idx}>
              <line x1={padX} y1={y} x2={width - 8} y2={y} stroke="#E4E4E7" strokeWidth="1" />
              <text x={2} y={y + 3} fontSize="9" fill="#71717A" className="tabular-nums">
                {v.toFixed(0)}
              </text>
            </g>
          );
        })}

        {/* Target line */}
        <line
          x1={padX}
          y1={targetY}
          x2={width - 8}
          y2={targetY}
          stroke="#10B981"
          strokeWidth="1"
          strokeDasharray="3 3"
        />

        {/* 7-day moving avg */}
        {avgPath ? (
          <path d={avgPath} fill="none" stroke="#8B5CF6" strokeWidth="1.75" strokeDasharray="4 3" />
        ) : null}

        {/* Raw weight line */}
        <path d={weightPath} fill="none" stroke="#18181B" strokeWidth="2" />

        {points.map((p, i) => {
          const isActive = i === safeIdx;
          return (
            <g
              key={p.date}
              onClick={() => setSelectedIdx(i)}
              className="cursor-pointer"
            >
              <circle cx={xOf(i)} cy={yOf(p.weightJin)} r="10" fill="transparent" />
              {isActive ? (
                <circle cx={xOf(i)} cy={yOf(p.weightJin)} r="5.5" fill="#18181B" fillOpacity="0.14" />
              ) : null}
              <circle
                cx={xOf(i)}
                cy={yOf(p.weightJin)}
                r={isActive ? '3.5' : '2.8'}
                fill="#18181B"
                stroke="#fff"
                strokeWidth="1.5"
              />
              <title>{`${p.date}: ${p.weightJin} 斤${p.movingAvg7Jin ? ` (7日均 ${p.movingAvg7Jin})` : ''}`}</title>
            </g>
          );
        })}
      </svg>
      <div className="mt-1 flex items-center justify-between px-1 text-[10px] text-zinc-400 tabular-nums">
        <span>{points[0].date.slice(5)}</span>
        <span className="font-medium text-zinc-700">
          {activePoint.date.slice(5)} · {activePoint.weightJin} 斤
          {activePoint.movingAvg7Jin ? ` (均 ${activePoint.movingAvg7Jin})` : ''}
        </span>
        <span>{points[points.length - 1].date.slice(5)}</span>
      </div>
    </div>
  );
}

function CalorieBarChart({ days }: { days: CalorieDayDto[] }) {
  const [selectedDate, setSelectedDate] = useState<string>('');

  useEffect(() => {
    const lastActive = [...days].reverse().find((d) => d.intakeKcal > 0 || d.workoutKcal > 0);
    setSelectedDate(lastActive?.date ?? days[days.length - 1]?.date ?? '');
  }, [days]);

  const maxVal = Math.max(2200, ...days.map((d) => Math.max(d.intakeKcal, d.budgetKcal)));
  const activeDay = days.find((d) => d.date === selectedDate) ?? days[days.length - 1];

  return (
    <div>
      <div className="flex h-32 items-end gap-1 pt-3">
        {days.map((d) => {
          const intakeH = Math.round((d.intakeKcal / maxVal) * 100);
          const burnH = Math.round((d.workoutKcal / maxVal) * 100);
          const over = d.intakeKcal > d.budgetKcal + Math.round(d.workoutKcal * 0.5);
          const isSelected = activeDay?.date === d.date;
          return (
            <button
              key={d.date}
              type="button"
              onClick={() => setSelectedDate(d.date)}
              className={`group relative flex h-full flex-1 flex-col items-center justify-end gap-0.5 rounded-md py-0.5 transition ${
                isSelected ? 'bg-zinc-100/90' : 'hover:bg-zinc-50'
              }`}
              title={`${d.date}\n摄入: ${d.intakeKcal} kcal\n运动: ${d.workoutKcal} kcal`}
            >
              <div className="flex h-24 w-full items-end justify-center gap-0.5">
                <div
                  className={`w-2 rounded-t-sm transition-all ${
                    d.intakeKcal === 0 ? 'bg-zinc-200' : over ? 'bg-rose-500' : 'bg-zinc-800'
                  }`}
                  style={{ height: `${Math.max(d.intakeKcal > 0 ? 6 : 2, intakeH)}%` }}
                />
                {d.workoutKcal > 0 ? (
                  <div
                    className="w-1.5 rounded-t-sm bg-sky-500"
                    style={{ height: `${Math.max(5, burnH)}%` }}
                  />
                ) : null}
              </div>
              <span
                className={`text-[9px] tabular-nums ${
                  isSelected ? 'font-semibold text-zinc-900' : 'text-zinc-400'
                }`}
              >
                {d.date.slice(8)}
              </span>
            </button>
          );
        })}
      </div>
      {activeDay ? (
        <div className="mt-2 flex items-center justify-between rounded-lg bg-zinc-50 px-2.5 py-1 text-[10px] text-zinc-600 tabular-nums">
          <span className="font-medium text-zinc-800">{activeDay.date.slice(5)}</span>
          <span>摄入 {activeDay.intakeKcal} · 运动 {activeDay.workoutKcal} · 预算 {activeDay.budgetKcal} kcal</span>
        </div>
      ) : null}
    </div>
  );
}
