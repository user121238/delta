import { useMemo, useState } from 'react';
import {
  Bike,
  Calculator,
  Check,
  Divide,
  Loader2,
  Pencil,
  Plus,
  RotateCcw,
  Scale,
  Sparkles,
  StickyNote,
  Trash2,
  Utensils,
  X,
} from 'lucide-react';
import type { EntryDto, EntryKind, EntryPayload, MealItem } from '../types';
import { formatDayHeading, formatDayPill, formatUnknownError } from '../api';
import { DateFilterBar } from './DateFilterBar';
import { ImageLightbox } from './ImageLightbox';
import { MarkdownView } from './MarkdownView';

interface Props {
  entries: EntryDto[];
  trashEntries: EntryDto[];
  filterKind: string;
  onFilterChange: (kind: string) => void;
  selectedDate: string;
  onSelectDate: (date: string) => void;
  highlightedEntryId?: number | null;
  onConfirm: (entry: EntryDto) => Promise<void>;
  onConfirmAll: (ids: number[]) => Promise<void>;
  onToggleHalve: (entry: EntryDto) => Promise<void>;
  onRecalculate: (id: number, hint?: string, rawText?: string) => Promise<void>;
  onUpdate: (
    id: number,
    patch: { occurredDate?: string; occurredAt?: string; summary?: string; rawText?: string; payload?: EntryPayload }
  ) => Promise<void>;
  onDelete: (id: number) => Promise<void>;
  onRestore: (id: number) => Promise<void>;
  onPurge: (id: number) => Promise<void>;
}

const KIND_META: Record<
  EntryKind,
  { label: string; badgeClass: string; Icon: typeof Utensils }
> = {
  meal: {
    label: '饮食',
    badgeClass: 'bg-amber-50 text-amber-700 border-amber-200/80',
    Icon: Utensils,
  },
  workout: {
    label: '运动',
    badgeClass: 'bg-sky-50 text-sky-700 border-sky-200/80',
    Icon: Bike,
  },
  weight: {
    label: '体重',
    badgeClass: 'bg-violet-50 text-violet-700 border-violet-200/80',
    Icon: Scale,
  },
  note: {
    label: '随记',
    badgeClass: 'bg-zinc-100 text-zinc-700 border-zinc-200',
    Icon: StickyNote,
  },
};

export function TimelineFeed({
  entries,
  trashEntries,
  filterKind,
  onFilterChange,
  selectedDate,
  onSelectDate,
  highlightedEntryId,
  onConfirm,
  onConfirmAll,
  onToggleHalve,
  onRecalculate,
  onUpdate,
  onDelete,
  onRestore,
  onPurge,
}: Props) {
  const [editingId, setEditingId] = useState<number | null>(null);
  const [editDate, setEditDate] = useState('');
  const [editTime, setEditTime] = useState('08:00');
  const [quickTimeId, setQuickTimeId] = useState<number | null>(null);
  const [quickTimeVal, setQuickTimeVal] = useState('');
  const [editSummary, setEditSummary] = useState('');
  const [editRawText, setEditRawText] = useState('');
  const [editMetric1, setEditMetric1] = useState('');
  const [editMetric2, setEditMetric2] = useState('');
  const [editItems, setEditItems] = useState<MealItem[]>([]);
  const [editHighSodium, setEditHighSodium] = useState(false);
  const [recalcHint, setRecalcHint] = useState('');
  const [recalcBusy, setRecalcBusy] = useState(false);
  const [editError, setEditError] = useState<string | null>(null);
  const [confirmDeleteId, setConfirmDeleteId] = useState<number | null>(null);
  const [showTrash, setShowTrash] = useState(false);
  const [confirmPurgeId, setConfirmPurgeId] = useState<number | null>(null);
  const [confirmAllBusy, setConfirmAllBusy] = useState(false);
  const [lightboxUrl, setLightboxUrl] = useState<string | null>(null);

  const kindFilteredEntries = useMemo(() => {
    if (filterKind === 'all') return entries;
    return entries.filter((e) => e.kind === filterKind);
  }, [entries, filterKind]);

  const activeDateSet = useMemo(() => {
    const set = new Set<string>();
    for (const e of kindFilteredEntries) {
      if (e.occurredDate) set.add(e.occurredDate);
    }
    return set;
  }, [kindFilteredEntries]);

  const visibleEntries = useMemo(() => {
    if (selectedDate === 'all') return kindFilteredEntries;
    return kindFilteredEntries.filter((e) => e.occurredDate === selectedDate);
  }, [kindFilteredEntries, selectedDate]);

  const visibleDraftIds = useMemo(
    () => visibleEntries.filter((e) => e.status === 'draft').map((e) => e.id),
    [visibleEntries]
  );

  const dayTotalsMap = useMemo(() => {
    const map = new Map<string, { intake: number; burn: number; weightJin: number | null }>();
    for (const e of entries) {
      if (e.status !== 'confirmed') continue;
      const cur = map.get(e.occurredDate) ?? { intake: 0, burn: 0, weightJin: null };
      if (e.kind === 'meal') {
        cur.intake += Math.round(Number(e.payload.kcal) || 0);
      } else if (e.kind === 'workout') {
        cur.burn += Math.round(Number(e.payload.active_kcal) || 0);
      } else if (e.kind === 'weight' && cur.weightJin === null && e.payload.jin !== undefined) {
        cur.weightJin = e.payload.jin;
      }
      map.set(e.occurredDate, cur);
    }
    return map;
  }, [entries]);

  const grouped = groupByDate(visibleEntries);

  async function handleConfirmAllVisible() {
    if (confirmAllBusy || visibleDraftIds.length === 0) return;
    setConfirmAllBusy(true);
    try {
      await onConfirmAll(visibleDraftIds);
    } finally {
      setConfirmAllBusy(false);
    }
  }

  function startEdit(entry: EntryDto) {
    setEditingId(entry.id);
    setQuickTimeId(null);
    setEditDate(entry.occurredDate);
    setEditTime(extractTimePart(entry.occurredAt));
    setEditSummary(entry.summary);
    setEditRawText(entry.rawText);
    setRecalcHint('');
    setEditError(null);
    if (entry.kind === 'meal') {
      setEditMetric1(entry.payload.kcal !== undefined ? String(entry.payload.kcal) : '');
      setEditMetric2(entry.payload.protein_g !== undefined ? String(entry.payload.protein_g) : '');
      setEditItems((entry.payload.items ?? []).map((it) => ({ ...it })));
      setEditHighSodium(Boolean(entry.payload.is_high_sodium));
    } else if (entry.kind === 'workout') {
      setEditMetric1(entry.payload.active_kcal !== undefined ? String(entry.payload.active_kcal) : '');
      setEditMetric2(entry.payload.distance_km !== undefined ? String(entry.payload.distance_km) : '');
      setEditItems([]);
      setEditHighSodium(false);
    } else if (entry.kind === 'weight') {
      setEditMetric1(entry.payload.jin !== undefined ? String(entry.payload.jin) : '');
      setEditMetric2('');
      setEditItems([]);
      setEditHighSodium(false);
    } else {
      setEditMetric1(entry.payload.sleep_hours !== undefined ? String(entry.payload.sleep_hours) : '');
      setEditMetric2('');
      setEditItems([]);
      setEditHighSodium(false);
    }
  }

  function updateMealItems(nextItems: MealItem[], syncTotal = true) {
    setEditItems(nextItems);
    if (syncTotal && nextItems.length > 0) {
      const total = nextItems.reduce((sum, it) => sum + Math.round(Number(it.kcal) || 0), 0);
      setEditMetric1(String(total));
    }
  }

  async function saveEdit(entry: EntryDto) {
    const nextPayload: EntryPayload = { ...entry.payload };
    if (entry.kind === 'meal') {
      if (editMetric1 !== '') nextPayload.kcal = Math.round(Number(editMetric1) || 0);
      if (editMetric2 !== '') nextPayload.protein_g = Number(editMetric2) || 0;
      nextPayload.is_high_sodium = editHighSodium;
      nextPayload.items = editItems
        .filter((it) => it.name.trim() !== '')
        .map((it) => ({
          name: it.name.trim(),
          amount: it.amount?.trim() || undefined,
          kcal: Math.round(Number(it.kcal) || 0),
        }));
    } else if (entry.kind === 'workout') {
      if (editMetric1 !== '') nextPayload.active_kcal = Math.round(Number(editMetric1) || 0);
      if (editMetric2 !== '') nextPayload.distance_km = Number(editMetric2) || 0;
    } else if (entry.kind === 'weight') {
      const jin = Number(editMetric1);
      if (jin > 0) {
        nextPayload.jin = Number(jin.toFixed(2));
        nextPayload.kg = Number((jin / 2).toFixed(2));
      }
    } else if (editMetric1 !== '') {
      nextPayload.sleep_hours = Number(editMetric1) || undefined;
    }

    const safeTime = /^\d{2}:\d{2}$/.test(editTime) ? editTime : '00:00';
    await onUpdate(entry.id, {
      occurredDate: editDate,
      occurredAt: `${editDate}T${safeTime}:00`,
      summary: editSummary,
      rawText: editRawText,
      payload: nextPayload,
    });
    setEditingId(null);
  }

  async function saveQuickTime(entry: EntryDto) {
    const safeTime = /^\d{2}:\d{2}$/.test(quickTimeVal) ? quickTimeVal : extractTimePart(entry.occurredAt);
    await onUpdate(entry.id, {
      occurredDate: entry.occurredDate,
      occurredAt: `${entry.occurredDate}T${safeTime}:00`,
    });
    setQuickTimeId(null);
  }

  async function handleAiRecalc(entry: EntryDto) {
    setRecalcBusy(true);
    setEditError(null);
    try {
      await onRecalculate(entry.id, recalcHint.trim() || undefined, editRawText);
      setEditingId(null);
    } catch (e) {
      setEditError(formatUnknownError(e, 'AI 重算失败'));
    } finally {
      setRecalcBusy(false);
    }
  }

  return (
    <div className="space-y-4">
      {/* Filter Pills + Trash Toggle */}
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-1.5 overflow-x-auto pb-1">
          {[
            { key: 'all', label: '全部' },
            { key: 'meal', label: '饮食' },
            { key: 'workout', label: '运动' },
            { key: 'weight', label: '体重' },
            { key: 'note', label: '随记' },
          ].map((item) => (
            <button
              key={item.key}
              type="button"
              onClick={() => onFilterChange(item.key)}
              className={`shrink-0 rounded-full px-3 py-1 text-xs font-medium transition ${
                filterKind === item.key
                  ? 'bg-zinc-900 text-white'
                  : 'border border-zinc-200 bg-white text-zinc-600 hover:border-zinc-300 hover:text-zinc-900'
              }`}
            >
              {item.label}
            </button>
          ))}
        </div>

        <div className="flex shrink-0 items-center gap-1.5">
          {visibleDraftIds.length > 0 ? (
            <button
              type="button"
              disabled={confirmAllBusy}
              onClick={() => void handleConfirmAllVisible()}
              className="inline-flex shrink-0 items-center gap-1 rounded-full bg-zinc-900 px-2.5 py-1 text-xs font-medium text-white transition hover:bg-zinc-800 disabled:opacity-50"
              title="将当前列表内所有待确认草稿一次确认记录"
            >
              {confirmAllBusy ? <Loader2 className="h-3 w-3 animate-spin" /> : <Check className="h-3 w-3" />}
              全部确认 ({visibleDraftIds.length})
            </button>
          ) : null}

          <button
            type="button"
            onClick={() => setShowTrash((v) => !v)}
            className={`inline-flex shrink-0 items-center gap-1 rounded-full px-2.5 py-1 text-xs font-medium transition ${
              showTrash
                ? 'bg-zinc-800 text-white'
                : 'border border-zinc-200 bg-white text-zinc-500 hover:border-zinc-300 hover:text-zinc-900'
            }`}
            title="查看回收站（可恢复误删记录）"
          >
            <RotateCcw className="h-3 w-3" />
            回收站{trashEntries.length > 0 ? ` (${trashEntries.length})` : ''}
          </button>
        </div>
      </div>

      {showTrash ? (
        <section className="space-y-2 rounded-2xl border border-zinc-200 bg-white p-3.5">
          <div className="flex items-center justify-between">
            <h3 className="text-xs font-semibold text-zinc-800">回收站（可恢复或彻底清除）</h3>
            <button
              type="button"
              onClick={() => setShowTrash(false)}
              className="text-[11px] text-zinc-400 hover:text-zinc-700"
            >
              收起
            </button>
          </div>
          {trashEntries.length === 0 ? (
            <p className="py-2 text-xs text-zinc-400">回收站为空。</p>
          ) : (
            <div className="space-y-1.5">
              {trashEntries.map((item) => (
                <div
                  key={item.id}
                  className="flex items-center justify-between gap-2 rounded-xl border border-zinc-100 bg-zinc-50 px-3 py-2 text-xs"
                >
                  <div className="min-w-0 flex-1">
                    <div className="truncate font-medium text-zinc-800">{item.summary}</div>
                    <div className="text-[10px] text-zinc-400 tabular-nums">
                      {item.occurredDate} · {KIND_META[item.kind]?.label ?? item.kind}
                    </div>
                  </div>
                  <div className="flex shrink-0 items-center gap-1.5">
                    <button
                      type="button"
                      onClick={() => void onRestore(item.id)}
                      className="inline-flex items-center gap-1 rounded-lg bg-zinc-900 px-2.5 py-1 text-[11px] font-medium text-white hover:bg-zinc-800"
                    >
                      <RotateCcw className="h-3 w-3" />
                      恢复
                    </button>
                    {confirmPurgeId === item.id ? (
                      <>
                        <button
                          type="button"
                          onClick={() => {
                            setConfirmPurgeId(null);
                            void onPurge(item.id);
                          }}
                          className="rounded-lg bg-rose-600 px-2 py-1 text-[11px] font-medium text-white"
                        >
                          彻底删
                        </button>
                        <button
                          type="button"
                          onClick={() => setConfirmPurgeId(null)}
                          className="rounded-lg border border-zinc-200 bg-white px-2 py-1 text-[11px] text-zinc-500"
                        >
                          取消
                        </button>
                      </>
                    ) : (
                      <button
                        type="button"
                        onClick={() => setConfirmPurgeId(item.id)}
                        className="rounded-lg border border-zinc-200 bg-white px-2 py-1 text-[11px] text-zinc-500 hover:text-rose-600"
                      >
                        清除
                      </button>
                    )}
                  </div>
                </div>
              ))}
            </div>
          )}
        </section>
      ) : null}

      {/* Calendar date filter: default single day */}
      <DateFilterBar
        selectedDate={selectedDate}
        onSelectDate={onSelectDate}
        activeDates={activeDateSet}
        allLabel="全部日期"
      />

      {visibleEntries.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-zinc-300 bg-white/70 p-8 text-center">
          <p className="text-sm font-medium text-zinc-700">
            {selectedDate === 'all' ? '时间线还是空的' : `${formatDayPill(selectedDate)} 暂无记录`}
          </p>
          <p className="mt-1 text-xs text-zinc-500">
            在上方输入“今早体重 140.2”、“早餐一个鸡蛋一杯牛奶”或传餐食/运动截图即可开始。
          </p>
          {selectedDate !== 'all' && entries.length > 0 ? (
            <button
              type="button"
              onClick={() => onSelectDate('all')}
              className="mt-3 rounded-lg border border-zinc-200 bg-white px-3 py-1 text-xs text-zinc-600 hover:bg-zinc-50"
            >
              查看全部日期记录
            </button>
          ) : null}
        </div>
      ) : (
        grouped.map(([date, dayEntries]) => {
          const dayStats = dayTotalsMap.get(date);
          const statParts: string[] = [];
          if (dayStats) {
            if (dayStats.intake > 0) statParts.push(`摄入 ${dayStats.intake}`);
            if (dayStats.burn > 0) statParts.push(`消耗 ${dayStats.burn}`);
            if (dayStats.weightJin !== null) statParts.push(`${dayStats.weightJin} 斤`);
          }
          return (
            <section key={date} className="space-y-2.5">
              <div className="flex flex-wrap items-center justify-between gap-2 py-1">
                <span className="text-xs font-semibold text-zinc-700 tabular-nums">
                  {formatDayHeading(date)}
                </span>
                <span className="text-[11px] text-zinc-400 tabular-nums">
                  {statParts.length > 0 ? `${statParts.join(' · ')} · ` : ''}
                  {dayEntries.length} 条
                </span>
              </div>

            {dayEntries.map((entry) => {
              const meta = KIND_META[entry.kind] ?? KIND_META.note;
              const Icon = meta.Icon;
              const isDraft = entry.status === 'draft';
              const isEditing = editingId === entry.id;
              const isHighlighted = highlightedEntryId === entry.id;

              return (
                <article
                  key={entry.id}
                  id={`entry-card-${entry.id}`}
                  className={`scroll-mt-20 rounded-2xl border bg-white p-3.5 transition-all duration-300 ${
                    isHighlighted
                      ? 'border-zinc-900 ring-2 ring-zinc-900/30 shadow-sm'
                      : isDraft
                        ? 'border-amber-300 ring-2 ring-amber-100'
                        : 'border-zinc-200'
                  }`}
                >
                  {/* Header row */}
                  <div className="flex items-start justify-between gap-2">
                    <div className="flex flex-wrap items-center gap-1.5">
                      <span
                        className={`inline-flex items-center gap-1 rounded-md border px-2 py-0.5 text-[11px] font-medium ${meta.badgeClass}`}
                      >
                        <Icon className="h-3 w-3" />
                        {meta.label}
                      </span>
                      {quickTimeId === entry.id ? (
                        <div className="flex items-center gap-1">
                          <input
                            type="time"
                            value={quickTimeVal}
                            onChange={(e) => setQuickTimeVal(e.target.value)}
                            onKeyDown={(e) => {
                              if (e.key === 'Enter') {
                                e.preventDefault();
                                void saveQuickTime(entry);
                              } else if (e.key === 'Escape') {
                                setQuickTimeId(null);
                              }
                            }}
                            className="rounded border border-zinc-300 bg-white px-1.5 py-0.5 text-[11px] text-zinc-800 tabular-nums"
                          />
                          <button
                            type="button"
                            onClick={() => void saveQuickTime(entry)}
                            className="rounded bg-zinc-900 px-1.5 py-0.5 text-[10px] text-white hover:bg-zinc-800"
                            title="保存时间"
                          >
                            <Check className="h-3 w-3" />
                          </button>
                          <button
                            type="button"
                            onClick={() => setQuickTimeId(null)}
                            className="rounded border border-zinc-200 px-1 py-0.5 text-[10px] text-zinc-500 hover:bg-zinc-50"
                            title="取消"
                          >
                            <X className="h-3 w-3" />
                          </button>
                        </div>
                      ) : (
                        <button
                          type="button"
                          onClick={() => {
                            setQuickTimeId(entry.id);
                            setQuickTimeVal(extractTimePart(entry.occurredAt));
                          }}
                          className="rounded px-1 py-0.5 text-[11px] text-zinc-400 tabular-nums hover:bg-zinc-100 hover:text-zinc-700"
                          title="点击修改时间"
                        >
                          {entry.occurredAt.slice(11, 16) || '--:--'}
                        </button>
                      )}
                      {isDraft ? (
                        <span className="rounded bg-amber-100 px-1.5 py-0.5 text-[10px] font-semibold text-amber-800">
                          AI 草稿 · 待确认
                        </span>
                      ) : null}
                      {entry.payload.is_halved ? (
                        <span className="rounded bg-zinc-100 px-1.5 py-0.5 text-[10px] text-zinc-600">
                          已 ÷2 折算
                        </span>
                      ) : null}
                      {entry.payload.is_high_sodium ? (
                        <span className="rounded bg-rose-50 px-1.5 py-0.5 text-[10px] text-rose-600">
                          偏咸/高钠
                        </span>
                      ) : null}
                    </div>

                    <div className="flex items-center gap-1">
                      {isDraft ? (
                        <button
                          type="button"
                          onClick={() => void onConfirm(entry)}
                          className="inline-flex items-center gap-1 rounded-lg bg-zinc-900 px-2.5 py-1 text-[11px] font-medium text-white hover:bg-zinc-800"
                        >
                          <Check className="h-3 w-3" />
                          确认
                        </button>
                      ) : null}

                      {entry.kind === 'meal' ? (
                        <button
                          type="button"
                          onClick={() => void onToggleHalve(entry)}
                          className="inline-flex items-center gap-0.5 rounded-lg border border-zinc-200 px-2 py-1 text-[11px] font-medium text-zinc-600 hover:border-zinc-300 hover:text-zinc-900"
                          title={entry.payload.is_halved ? '还原双倍热量' : '双人份折半 (÷2)'}
                        >
                          <Divide className="h-3 w-3" />
                          {entry.payload.is_halved ? '×2还原' : '2'}
                        </button>
                      ) : null}

                      <button
                        type="button"
                        onClick={() => (isEditing ? setEditingId(null) : startEdit(entry))}
                        className="rounded-lg p-1.5 text-zinc-400 hover:bg-zinc-100 hover:text-zinc-700"
                        title="编辑"
                      >
                        <Pencil className="h-3.5 w-3.5" />
                      </button>
                      {confirmDeleteId === entry.id ? (
                        <div className="flex items-center gap-1">
                          <button
                            type="button"
                            onClick={() => {
                              setConfirmDeleteId(null);
                              void onDelete(entry.id);
                            }}
                            className="rounded-lg bg-rose-600 px-2 py-1 text-[11px] font-medium text-white hover:bg-rose-700"
                          >
                            确认删除
                          </button>
                          <button
                            type="button"
                            onClick={() => setConfirmDeleteId(null)}
                            className="rounded-lg border border-zinc-200 px-2 py-1 text-[11px] text-zinc-500 hover:bg-zinc-50"
                          >
                            取消
                          </button>
                        </div>
                      ) : (
                        <button
                          type="button"
                          onClick={() => setConfirmDeleteId(entry.id)}
                          className="rounded-lg p-1.5 text-zinc-400 hover:bg-rose-50 hover:text-rose-600"
                          title="删除"
                        >
                          <Trash2 className="h-3.5 w-3.5" />
                        </button>
                      )}
                    </div>
                  </div>

                  {/* Body / Edit Form */}
                  {isEditing ? (
                    <div className="mt-3 space-y-2 rounded-xl bg-zinc-50 p-3 text-xs">
                      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
                        <label className="block">
                          <span className="text-[11px] text-zinc-500">归属日期</span>
                          <input
                            type="date"
                            value={editDate}
                            onChange={(e) => setEditDate(e.target.value)}
                            className="mt-0.5 w-full rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs"
                          />
                        </label>
                        <label className="block">
                          <span className="text-[11px] text-zinc-500">时间</span>
                          <input
                            type="time"
                            value={editTime}
                            onChange={(e) => setEditTime(e.target.value)}
                            className="mt-0.5 w-full rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs tabular-nums"
                          />
                        </label>
                        <label className="block">
                          <span className="text-[11px] text-zinc-500">
                            {entry.kind === 'meal'
                              ? '热量 (kcal)'
                              : entry.kind === 'workout'
                                ? '活动消耗 (kcal)'
                                : entry.kind === 'weight'
                                  ? '体重 (斤)'
                                  : '睡眠 (小时)'}
                          </span>
                          <input
                            type="number"
                            step="0.1"
                            value={editMetric1}
                            onChange={(e) => setEditMetric1(e.target.value)}
                            className="mt-0.5 w-full rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs tabular-nums"
                          />
                        </label>
                      </div>

                      {(entry.kind === 'meal' || entry.kind === 'workout') && (
                        <div className="flex items-end gap-2">
                          <label className="block flex-1">
                            <span className="text-[11px] text-zinc-500">
                              {entry.kind === 'meal' ? '蛋白质 (g)' : '距离 (km)'}
                            </span>
                            <input
                              type="number"
                              step="0.1"
                              value={editMetric2}
                              onChange={(e) => setEditMetric2(e.target.value)}
                              className="mt-0.5 w-full rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs tabular-nums"
                            />
                          </label>
                          {entry.kind === 'meal' ? (
                            <label className="mb-1 flex items-center gap-1.5 text-[11px] text-zinc-600 select-none">
                              <input
                                type="checkbox"
                                checked={editHighSodium}
                                onChange={(e) => setEditHighSodium(e.target.checked)}
                                className="rounded border-zinc-300"
                              />
                              偏咸/高钠
                            </label>
                          ) : null}
                        </div>
                      )}

                      {entry.kind === 'meal' ? (
                        <div className="space-y-1.5 rounded-lg border border-zinc-200/80 bg-white p-2.5">
                          <div className="flex items-center justify-between">
                            <span className="text-[11px] font-medium text-zinc-700">
                              食物明细（修改热量自动求和）
                            </span>
                            <div className="flex items-center gap-1.5">
                              {editItems.length > 0 ? (
                                <button
                                  type="button"
                                  onClick={() => updateMealItems(editItems, true)}
                                  className="inline-flex items-center gap-1 rounded border border-zinc-200 px-2 py-0.5 text-[10px] text-zinc-600 hover:bg-zinc-50"
                                >
                                  <Calculator className="h-3 w-3" />
                                  按明细重算
                                </button>
                              ) : null}
                              <button
                                type="button"
                                onClick={() =>
                                  updateMealItems(
                                    [...editItems, { name: '', amount: '', kcal: 0 }],
                                    false
                                  )
                                }
                                className="inline-flex items-center gap-0.5 rounded bg-zinc-100 px-2 py-0.5 text-[10px] font-medium text-zinc-700 hover:bg-zinc-200"
                              >
                                <Plus className="h-3 w-3" />
                                加一项
                              </button>
                            </div>
                          </div>

                          {editItems.length === 0 ? (
                            <p className="text-[11px] text-zinc-400">暂无拆分明细，可点“加一项”或直接改上方总热量。</p>
                          ) : (
                            <div className="space-y-1.5">
                              {editItems.map((it, idx) => (
                                <div key={idx} className="flex items-center gap-1.5">
                                  <input
                                    type="text"
                                    value={it.name}
                                    placeholder="食物"
                                    onChange={(e) => {
                                      const next = editItems.map((row, i) =>
                                        i === idx ? { ...row, name: e.target.value } : row
                                      );
                                      updateMealItems(next, false);
                                    }}
                                    className="min-w-0 flex-1 rounded border border-zinc-200 px-2 py-1 text-[11px]"
                                  />
                                  <input
                                    type="text"
                                    value={it.amount ?? ''}
                                    placeholder="分量"
                                    onChange={(e) => {
                                      const next = editItems.map((row, i) =>
                                        i === idx ? { ...row, amount: e.target.value } : row
                                      );
                                      updateMealItems(next, false);
                                    }}
                                    className="w-16 rounded border border-zinc-200 px-1.5 py-1 text-[11px]"
                                  />
                                  <input
                                    type="number"
                                    value={it.kcal}
                                    placeholder="kcal"
                                    onChange={(e) => {
                                      const next = editItems.map((row, i) =>
                                        i === idx
                                          ? { ...row, kcal: Math.round(Number(e.target.value) || 0) }
                                          : row
                                      );
                                      updateMealItems(next, true);
                                    }}
                                    className="w-16 rounded border border-zinc-200 px-1.5 py-1 text-[11px] tabular-nums"
                                  />
                                  <button
                                    type="button"
                                    onClick={() => {
                                      const next = editItems.filter((_, i) => i !== idx);
                                      updateMealItems(next, true);
                                    }}
                                    className="rounded p-1 text-zinc-400 hover:bg-rose-50 hover:text-rose-600"
                                    title="移除该项"
                                  >
                                    <X className="h-3 w-3" />
                                  </button>
                                </div>
                              ))}
                            </div>
                          )}
                        </div>
                      ) : null}

                      <label className="block">
                        <span className="text-[11px] text-zinc-500">标题摘要</span>
                        <input
                          type="text"
                          value={editSummary}
                          onChange={(e) => setEditSummary(e.target.value)}
                          className="mt-0.5 w-full rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs"
                        />
                      </label>

                      <label className="block">
                        <span className="text-[11px] text-zinc-500">原始记录</span>
                        <textarea
                          rows={2}
                          value={editRawText}
                          onChange={(e) => setEditRawText(e.target.value)}
                          className="mt-0.5 w-full rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs"
                        />
                      </label>

                      {/* AI Recalculate bar */}
                      <div className="flex flex-wrap items-center gap-1.5 rounded-lg border border-dashed border-zinc-300 bg-white p-2">
                        <input
                          type="text"
                          value={recalcHint}
                          onChange={(e) => setRecalcHint(e.target.value)}
                          placeholder="AI 重算说明（可选，如：鸡腿去皮了/米饭只吃一半；留空则直接重估）"
                          className="min-w-0 flex-1 rounded border border-zinc-200 px-2 py-1 text-[11px]"
                        />
                        <button
                          type="button"
                          disabled={recalcBusy}
                          onClick={() => void handleAiRecalc(entry)}
                          className="inline-flex shrink-0 items-center gap-1 rounded-lg border border-zinc-300 bg-zinc-50 px-2.5 py-1 text-[11px] font-medium text-zinc-800 hover:bg-zinc-100 disabled:opacity-50"
                        >
                          {recalcBusy ? (
                            <Loader2 className="h-3 w-3 animate-spin" />
                          ) : (
                            <Sparkles className="h-3 w-3" />
                          )}
                          AI 重算
                        </button>
                      </div>

                      {editError ? (
                        <p className="rounded bg-rose-50 px-2 py-1 text-[11px] text-rose-700">
                          {editError}
                        </p>
                      ) : null}

                      <div className="flex justify-end gap-2 pt-1">
                        <button
                          type="button"
                          onClick={() => setEditingId(null)}
                          className="rounded-lg border border-zinc-200 bg-white px-3 py-1 text-xs text-zinc-600"
                        >
                          取消
                        </button>
                        <button
                          type="button"
                          onClick={() => void saveEdit(entry)}
                          className="rounded-lg bg-zinc-900 px-3 py-1 text-xs font-medium text-white"
                        >
                          保存
                        </button>
                      </div>
                    </div>
                  ) : (
                    <div className="mt-2 space-y-2">
                      <div className="flex flex-wrap items-baseline justify-between gap-2">
                        <h4 className="text-sm font-semibold text-zinc-900">{entry.summary}</h4>
                        <MetricChips entry={entry} />
                      </div>

                      {entry.payload.items && entry.payload.items.length > 0 ? (
                        <div className="flex flex-wrap gap-1.5">
                          {entry.payload.items.map((it, idx) => (
                            <span
                              key={idx}
                              className="rounded-md bg-zinc-50 px-2 py-0.5 text-[11px] text-zinc-600 tabular-nums"
                            >
                              {it.name}
                              {it.amount ? ` ${it.amount}` : ''} · {it.kcal} kcal
                            </span>
                          ))}
                        </div>
                      ) : null}

                      {entry.payload.sets && entry.payload.sets.length > 0 ? (
                        <div className="flex flex-wrap gap-1.5">
                          {entry.payload.sets.map((s, idx) => (
                            <span
                              key={idx}
                              className="rounded-md bg-sky-50/70 px-2 py-0.5 text-[11px] text-sky-800 tabular-nums"
                            >
                              {s.move} {s.sets}组×{s.reps}
                            </span>
                          ))}
                        </div>
                      ) : null}

                      {entry.rawText && entry.rawText !== entry.summary ? (
                        <p className="text-xs leading-relaxed text-zinc-600 whitespace-pre-wrap">
                          {entry.rawText}
                        </p>
                      ) : null}

                      {entry.mediaUrls.length > 0 ? (
                        <div className="flex flex-wrap gap-2 pt-1">
                          {entry.mediaUrls.map((url) => (
                            <button
                              key={url}
                              type="button"
                              onClick={() => setLightboxUrl(url)}
                              className="overflow-hidden rounded-xl border border-zinc-200"
                            >
                              <img src={url} alt="附件" className="h-20 w-20 object-cover" />
                            </button>
                          ))}
                        </div>
                      ) : null}

                      {entry.aiComment ? (
                        <div className="rounded-xl bg-zinc-50 px-2.5 py-1.5">
                          <MarkdownView content={entry.aiComment} className="text-[11px] text-zinc-600" />
                        </div>
                      ) : null}
                    </div>
                  )}
                </article>
              );
            })}
            </section>
          );
        })
      )}

      <ImageLightbox url={lightboxUrl} onClose={() => setLightboxUrl(null)} />
    </div>
  );
}

function MetricChips({ entry }: { entry: EntryDto }) {
  const p = entry.payload;
  if (entry.kind === 'meal') {
    return (
      <div className="flex items-center gap-1.5 text-xs tabular-nums">
        {p.kcal !== undefined ? (
          <span className="font-semibold text-zinc-900">{p.kcal} kcal</span>
        ) : null}
        {p.protein_g !== undefined && p.protein_g > 0 ? (
          <span className="text-zinc-500">蛋白质 {p.protein_g}g</span>
        ) : null}
      </div>
    );
  }
  if (entry.kind === 'workout') {
    return (
      <div className="flex flex-wrap items-center gap-2 text-xs tabular-nums">
        {p.distance_km ? <span className="text-zinc-600">{p.distance_km} km</span> : null}
        {p.duration_min ? <span className="text-zinc-600">{p.duration_min} min</span> : null}
        {p.avg_hr ? <span className="text-zinc-600">{p.avg_hr} BPM</span> : null}
        {p.active_kcal ? (
          <span className="font-semibold text-sky-700">{p.active_kcal} kcal</span>
        ) : null}
      </div>
    );
  }
  if (entry.kind === 'weight') {
    return (
      <div className="text-sm font-semibold text-violet-700 tabular-nums">
        {p.jin !== undefined ? `${p.jin} 斤` : ''}
      </div>
    );
  }
  if (p.sleep_hours) {
    return <span className="text-xs text-zinc-500 tabular-nums">睡眠 {p.sleep_hours}h</span>;
  }
  return null;
}

function groupByDate(entries: EntryDto[]): Array<[string, EntryDto[]]> {
  const map = new Map<string, EntryDto[]>();
  for (const e of entries) {
    const bucket = map.get(e.occurredDate) ?? [];
    bucket.push(e);
    map.set(e.occurredDate, bucket);
  }
  return Array.from(map.entries());
}

function extractTimePart(occurredAt: string): string {
  const match = /T(\d{2}:\d{2})/.exec(occurredAt);
  return match ? match[1] : '08:00';
}
