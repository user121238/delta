import { useEffect, useMemo, useRef, useState } from 'react';
import { Calendar, ChevronLeft, ChevronRight } from 'lucide-react';
import { localOffsetDateIso, localTodayIso } from '../api';

interface Props {
  selectedDate: string; // 'YYYY-MM-DD' | 'all'
  onSelectDate: (date: string) => void;
  activeDates: Set<string>;
  allLabel?: string;
  compact?: boolean;
}

export function DateFilterBar({
  selectedDate,
  onSelectDate,
  activeDates,
  allLabel = '全部日期',
  compact = false,
}: Props) {
  const today = localTodayIso();
  const yesterday = localOffsetDateIso(-1);
  const [open, setOpen] = useState(false);
  const [viewMonth, setViewMonth] = useState(() => {
    const base = selectedDate !== 'all' ? selectedDate : today;
    return base.slice(0, 7); // YYYY-MM
  });
  const wrapRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!open) return;
    function onDocClick(e: MouseEvent) {
      if (wrapRef.current && !wrapRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    }
    document.addEventListener('mousedown', onDocClick);
    return () => document.removeEventListener('mousedown', onDocClick);
  }, [open]);

  function openCalendar() {
    const base = selectedDate !== 'all' ? selectedDate : today;
    setViewMonth(base.slice(0, 7));
    setOpen((v) => !v);
  }

  function shiftMonth(delta: number) {
    const [y, m] = viewMonth.split('-').map(Number);
    const d = new Date(y, m - 1 + delta, 1);
    const nextY = d.getFullYear();
    const nextM = String(d.getMonth() + 1).padStart(2, '0');
    setViewMonth(`${nextY}-${nextM}`);
  }

  const cells = useMemo(() => buildMonthCells(viewMonth), [viewMonth]);
  const isCustomDate = selectedDate !== 'all' && selectedDate !== today && selectedDate !== yesterday;

  const pillClass = (active: boolean) =>
    `shrink-0 rounded-lg ${compact ? 'px-2 py-0.5 text-[11px]' : 'px-2.5 py-1 text-[11px]'} font-medium transition ${
      active
        ? 'bg-zinc-900 text-white'
        : 'bg-zinc-100 text-zinc-600 hover:bg-zinc-200 hover:text-zinc-900'
    }`;

  return (
    <div ref={wrapRef} className="relative flex flex-wrap items-center gap-1.5">
      <button type="button" onClick={() => onSelectDate(today)} className={pillClass(selectedDate === today)}>
        今天
      </button>

      <button
        type="button"
        onClick={() => onSelectDate(yesterday)}
        className={pillClass(selectedDate === yesterday)}
      >
        昨天
      </button>

      <button
        type="button"
        onClick={openCalendar}
        className={`inline-flex items-center gap-1 ${pillClass(isCustomDate || open)} tabular-nums`}
        title="按日历筛选任意日期"
      >
        <Calendar className="h-3 w-3" />
        <span>{isCustomDate ? selectedDate : '日历'}</span>
      </button>

      <button type="button" onClick={() => onSelectDate('all')} className={pillClass(selectedDate === 'all')}>
        {allLabel}
      </button>

      {open ? (
        <div className="absolute left-0 top-full z-40 mt-1.5 w-64 rounded-2xl border border-zinc-200 bg-white p-3 shadow-lg">
          <div className="mb-2 flex items-center justify-between">
            <button
              type="button"
              onClick={() => shiftMonth(-1)}
              className="rounded-lg p-1 text-zinc-500 hover:bg-zinc-100 hover:text-zinc-900"
              title="上个月"
            >
              <ChevronLeft className="h-4 w-4" />
            </button>
            <span className="text-xs font-semibold text-zinc-800 tabular-nums">
              {viewMonth.replace('-', ' 年 ')} 月
            </span>
            <button
              type="button"
              onClick={() => shiftMonth(1)}
              className="rounded-lg p-1 text-zinc-500 hover:bg-zinc-100 hover:text-zinc-900"
              title="下个月"
            >
              <ChevronRight className="h-4 w-4" />
            </button>
          </div>

          <div className="mb-1 grid grid-cols-7 text-center text-[10px] font-medium text-zinc-400">
            {['一', '二', '三', '四', '五', '六', '日'].map((w) => (
              <div key={w} className="py-0.5">
                {w}
              </div>
            ))}
          </div>

          <div className="grid grid-cols-7 gap-0.5 text-center">
            {cells.map((cell, idx) => {
              if (!cell) return <div key={`empty-${idx}`} className="h-8" />;
              const isSelected = selectedDate === cell.iso;
              const isToday = cell.iso === today;
              const hasData = activeDates.has(cell.iso);

              return (
                <button
                  key={cell.iso}
                  type="button"
                  onClick={() => {
                    onSelectDate(cell.iso);
                    setOpen(false);
                  }}
                  className={`relative flex h-8 flex-col items-center justify-center rounded-lg text-[11px] tabular-nums transition ${
                    isSelected
                      ? 'bg-zinc-900 font-semibold text-white'
                      : isToday
                        ? 'border border-zinc-300 font-semibold text-zinc-900 hover:bg-zinc-100'
                        : hasData
                          ? 'font-medium text-zinc-900 hover:bg-zinc-100'
                          : 'text-zinc-400 hover:bg-zinc-50 hover:text-zinc-700'
                  }`}
                >
                  <span>{cell.day}</span>
                  {hasData ? (
                    <span
                      className={`mt-0.5 h-1 w-1 rounded-full ${
                        isSelected ? 'bg-emerald-400' : 'bg-zinc-800'
                      }`}
                    />
                  ) : (
                    <span className="mt-0.5 h-1 w-1" />
                  )}
                </button>
              );
            })}
          </div>

          <div className="mt-2 flex items-center justify-between border-t border-zinc-100 pt-2 text-[11px]">
            <button
              type="button"
              onClick={() => {
                onSelectDate(today);
                setOpen(false);
              }}
              className="text-zinc-600 hover:text-zinc-900"
            >
              回到今天
            </button>
            <span className="text-[10px] text-zinc-400">黑点 = 当日有记录</span>
            <button
              type="button"
              onClick={() => {
                onSelectDate('all');
                setOpen(false);
              }}
              className="text-zinc-600 hover:text-zinc-900"
            >
              查看全部
            </button>
          </div>
        </div>
      ) : null}
    </div>
  );
}

function buildMonthCells(viewMonth: string): Array<{ day: number; iso: string } | null> {
  const [y, m] = viewMonth.split('-').map(Number);
  const firstDay = new Date(y, m - 1, 1);
  // Convert Sunday=0..Saturday=6 into Monday=0..Sunday=6
  const startOffset = (firstDay.getDay() + 6) % 7;
  const daysInMonth = new Date(y, m, 0).getDate();

  const cells: Array<{ day: number; iso: string } | null> = [];
  for (let i = 0; i < startOffset; i++) cells.push(null);
  for (let d = 1; d <= daysInMonth; d++) {
    const iso = `${y}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
    cells.push({ day: d, iso });
  }
  return cells;
}
