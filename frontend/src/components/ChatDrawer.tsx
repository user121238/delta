import { useEffect, useMemo, useRef, useState } from 'react';
import {
  Camera,
  Check,
  ChevronDown,
  ChevronRight,
  Divide,
  Loader2,
  Send,
  Trash2,
  X,
} from 'lucide-react';
import {
  api,
  compressImageFiles,
  formatDayHeading,
  formatUnknownError,
  localTodayIso,
  MAX_UPLOAD_IMAGES,
} from '../api';
import type { ChatMessageDto, EntryDto } from '../types';
import { DateFilterBar } from './DateFilterBar';
import { ImageLightbox } from './ImageLightbox';
import { MarkdownView } from './MarkdownView';

interface Props {
  entries: EntryDto[];
  refreshToken?: number;
  onEntriesCreated: () => Promise<void>;
  onConfirmEntry: (entry: EntryDto) => Promise<void>;
  onConfirmDrafts?: (ids: number[]) => Promise<void>;
  onToggleHalve: (entry: EntryDto) => Promise<void>;
  onDeleteEntry: (id: number) => Promise<void>;
  onJumpToEntry?: (entry: EntryDto) => void;
}

export function ChatDrawer({
  entries,
  refreshToken = 0,
  onEntriesCreated,
  onConfirmEntry,
  onConfirmDrafts,
  onToggleHalve,
  onDeleteEntry,
  onJumpToEntry,
}: Props) {
  const [messages, setMessages] = useState<ChatMessageDto[]>([]);
  const [input, setInput] = useState('');
  const [images, setImages] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [convertingImg, setConvertingImg] = useState(false);
  const [progressText, setProgressText] = useState<string | null>(null);
  const [confirmClear, setConfirmClear] = useState(false);
  const [confirmDeleteId, setConfirmDeleteId] = useState<number | null>(null);
  const [selectedDay, setSelectedDay] = useState<string>(() => localTodayIso());
  const [collapsedDays, setCollapsedDays] = useState<Record<string, boolean>>({});
  const [lightboxUrl, setLightboxUrl] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const fileRef = useRef<HTMLInputElement | null>(null);
  const listRef = useRef<HTMLDivElement | null>(null);

  const dayGroups = useMemo(() => {
    const map = new Map<string, ChatMessageDto[]>();
    for (const m of messages) {
      const day = m.createdAt.slice(0, 10) || localTodayIso();
      const bucket = map.get(day) ?? [];
      bucket.push(m);
      map.set(day, bucket);
    }
    return Array.from(map.entries());
  }, [messages]);

  const activeChatDates = useMemo(() => {
    const set = new Set<string>();
    for (const [day] of dayGroups) set.add(day);
    return set;
  }, [dayGroups]);

  const visibleDayGroups = useMemo(
    () => dayGroups.filter(([day]) => selectedDay === 'all' || selectedDay === day),
    [dayGroups, selectedDay]
  );

  const latestDay = dayGroups.length > 0 ? dayGroups[dayGroups.length - 1][0] : localTodayIso();

  function scrollChatListToBottom() {
    requestAnimationFrame(() => {
      if (listRef.current) {
        listRef.current.scrollTop = listRef.current.scrollHeight;
      }
    });
  }

  useEffect(() => {
    void loadChat();
  }, [refreshToken]);

  async function loadChat() {
    try {
      const list = await api.getChat();
      setMessages(list);
      const days = Array.from(new Set(list.map((m) => m.createdAt.slice(0, 10)).filter(Boolean)));
      if (days.length > 0) {
        const today = localTodayIso();
        const last = days[days.length - 1];
        setSelectedDay(days.includes(today) ? today : last);
        const initialCollapsed: Record<string, boolean> = {};
        for (const d of days) {
          if (d !== last) initialCollapsed[d] = true;
        }
        setCollapsedDays(initialCollapsed);
        scrollChatListToBottom();
      }
    } catch {
      // ignore initial error
    }
  }

  async function handlePickFiles(files: FileList | null) {
    if (!files || files.length === 0) return;
    setError(null);
    setConvertingImg(true);
    try {
      const next = await compressImageFiles(files, MAX_UPLOAD_IMAGES - images.length, setProgressText);
      setImages((prev) => [...prev, ...next].slice(0, MAX_UPLOAD_IMAGES));
    } catch (e) {
      setError(formatUnknownError(e, '图片处理失败'));
    } finally {
      setConvertingImg(false);
      setProgressText(null);
      if (fileRef.current) fileRef.current.value = '';
    }
  }

  async function handleSend(e: React.FormEvent) {
    e.preventDefault();
    if (busy || (!input.trim() && images.length === 0)) return;
    setError(null);
    setBusy(true);
    setProgressText(
      images.length > 0
        ? `AI 正在识图（${images.length} 张）并复盘…`
        : 'AI 正在思考并结合近期账本回复…'
    );
    try {
      const res = await api.sendChat(input.trim(), images);
      setMessages((prev) => [...prev, res.userMessage, res.assistantMessage]);
      setSelectedDay(res.userMessage.createdAt.slice(0, 10) || localTodayIso());
      setInput('');
      setImages([]);
      scrollChatListToBottom();
      if (res.createdEntries.length > 0) {
        await onEntriesCreated();
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : '发送失败');
    } finally {
      setBusy(false);
      setProgressText(null);
    }
  }

  async function handleClear() {
    await api.clearChat();
    setMessages([]);
  }

  return (
    <div className="flex h-[calc(100dvh-132px)] min-h-[420px] flex-col rounded-2xl border border-zinc-200 bg-white lg:h-[calc(100vh-140px)]">
      <div className="flex items-center justify-between border-b border-zinc-100 px-4 py-3">
        <div>
          <h3 className="text-sm font-semibold text-zinc-900">AI 复盘对话</h3>
          <p className="text-[11px] text-zinc-400">按天归档 · 自动注入今日账本与近期趋势</p>
        </div>
        {messages.length > 0 ? (
          confirmClear ? (
            <div className="flex items-center gap-1">
              <button
                type="button"
                onClick={() => {
                  setConfirmClear(false);
                  void handleClear();
                }}
                className="rounded-lg bg-rose-600 px-2 py-1 text-[11px] font-medium text-white hover:bg-rose-700"
              >
                确认清空
              </button>
              <button
                type="button"
                onClick={() => setConfirmClear(false)}
                className="rounded-lg border border-zinc-200 px-2 py-1 text-[11px] text-zinc-500 hover:bg-zinc-50"
              >
                取消
              </button>
            </div>
          ) : (
            <button
              type="button"
              onClick={() => setConfirmClear(true)}
              className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-[11px] text-zinc-400 hover:bg-zinc-100 hover:text-zinc-700"
            >
              <Trash2 className="h-3 w-3" />
              清空
            </button>
          )
        ) : null}
      </div>

      {dayGroups.length > 0 ? (
        <div className="border-b border-zinc-100 px-3 py-2">
          <DateFilterBar
            selectedDate={selectedDay}
            onSelectDate={(day) => {
              setSelectedDay(day);
              if (day !== 'all') {
                setCollapsedDays((prev) => ({ ...prev, [day]: false }));
              }
            }}
            activeDates={activeChatDates}
            allLabel={`全部 (${dayGroups.length}天)`}
            compact
          />
        </div>
      ) : null}

      <div ref={listRef} className="thin-scrollbar flex-1 space-y-3 overflow-y-auto p-3.5">
        {messages.length === 0 ? (
          <div className="space-y-2 rounded-xl bg-zinc-50 p-3 text-xs text-zinc-500">
            <p className="font-medium text-zinc-700">你可以随时这样问：</p>
            <div className="flex flex-wrap gap-1.5">
              {[
                '帮我做一下这周热量缺口和掉秤复盘',
                '今晚食堂吃什么能把蛋白质补够又不超标？',
                '昨晚练腿今天有点酸，晚上怎么安排？',
              ].map((prompt) => (
                <button
                  key={prompt}
                  type="button"
                  onClick={() => setInput(prompt)}
                  className="rounded-lg border border-zinc-200 bg-white px-2.5 py-1 text-left text-[11px] text-zinc-700 hover:border-zinc-300"
                >
                  {prompt}
                </button>
              ))}
            </div>
          </div>
        ) : null}

        {messages.length > 0 && visibleDayGroups.length === 0 ? (
          <div className="rounded-xl border border-dashed border-zinc-200 p-6 text-center text-xs text-zinc-500">
            <p>{selectedDay} 暂无对话记录</p>
            <button
              type="button"
              onClick={() => setSelectedDay('all')}
              className="mt-2 rounded-lg border border-zinc-200 bg-white px-2.5 py-1 text-[11px] text-zinc-700 hover:bg-zinc-50"
            >
              查看全部对话
            </button>
          </div>
        ) : null}

        {visibleDayGroups.map(([day, dayMsgs]) => {
            const isCollapsed = selectedDay === 'all' && Boolean(collapsedDays[day]) && day !== latestDay;
            const turnsCount = dayMsgs.filter((m) => m.role === 'user').length || dayMsgs.length;
            const linkedCount = dayMsgs.reduce((acc, m) => acc + m.linkedEntryIds.length, 0);

            return (
              <div key={day} className="space-y-3">
                <button
                  type="button"
                  onClick={() =>
                    setCollapsedDays((prev) => ({ ...prev, [day]: !prev[day] }))
                  }
                  className="flex w-full items-center justify-between rounded-lg border border-zinc-200/80 bg-[#F7F7F5] px-2.5 py-1.5 text-[11px] hover:bg-zinc-100"
                >
                  <span className="flex items-center gap-1 font-semibold text-zinc-700 tabular-nums">
                    {isCollapsed ? (
                      <ChevronRight className="h-3.5 w-3.5 text-zinc-400" />
                    ) : (
                      <ChevronDown className="h-3.5 w-3.5 text-zinc-400" />
                    )}
                    {formatDayHeading(day)}
                  </span>
                  <span className="text-[10px] text-zinc-400 tabular-nums">
                    {turnsCount} 轮{linkedCount > 0 ? ` · ${linkedCount} 条关联` : ''}
                  </span>
                </button>

                {!isCollapsed
                  ? dayMsgs.map((m) => (
                      <div
                        key={m.id}
                        className={`flex flex-col ${m.role === 'user' ? 'items-end' : 'items-start'}`}
                      >
            <div
              className={`max-w-[90%] rounded-2xl px-3 py-2 text-xs leading-relaxed ${
                m.role === 'user'
                  ? 'whitespace-pre-wrap bg-zinc-900 text-white'
                  : 'border border-zinc-200 bg-zinc-50 text-zinc-800'
              }`}
            >
              {m.mediaUrls.length > 0 ? (
                <div className="mb-1.5 flex flex-wrap gap-1.5">
                  {m.mediaUrls.map((u) => (
                    <button
                      key={u}
                      type="button"
                      onClick={() => setLightboxUrl(u)}
                      className="overflow-hidden rounded-lg border border-white/15"
                      title="点击查看大图"
                    >
                      <img src={u} alt="图" className="h-16 w-16 object-cover" />
                    </button>
                  ))}
                </div>
              ) : null}
              {m.role === 'assistant' ? <MarkdownView content={m.content} /> : m.content}
              {m.linkedEntryIds.length > 0 ? (() => {
                const draftLinkedIds = m.linkedEntryIds.filter((eid) => {
                  const found = entries.find((x) => x.id === eid);
                  return found?.status === 'draft';
                });
                return (
                <div className="mt-2 space-y-1.5 border-t border-zinc-200/70 pt-2">
                  {onConfirmDrafts && draftLinkedIds.length >= 2 ? (
                    <div className="flex justify-end">
                      <button
                        type="button"
                        onClick={() => void onConfirmDrafts(draftLinkedIds)}
                        className="inline-flex items-center gap-1 rounded-md bg-zinc-900 px-2 py-0.5 text-[10px] font-medium text-white hover:bg-zinc-800"
                      >
                        <Check className="h-2.5 w-2.5" />
                        一键确认本轮草稿 ({draftLinkedIds.length})
                      </button>
                    </div>
                  ) : null}
                  {m.linkedEntryIds.map((eid) => {
                    const linked = entries.find((x) => x.id === eid);
                    if (!linked) {
                      return (
                        <div
                          key={eid}
                          className="rounded-md bg-zinc-100 px-2 py-1 text-[10px] text-zinc-500"
                        >
                          关联记录 #{eid}（已删除或不在当前筛选中）
                        </div>
                      );
                    }
                    const metricText =
                      linked.kind === 'meal' && linked.payload.kcal !== undefined
                        ? `${linked.payload.kcal} kcal`
                        : linked.kind === 'workout' && linked.payload.active_kcal !== undefined
                          ? `${linked.payload.active_kcal} kcal`
                          : linked.kind === 'weight' && linked.payload.jin !== undefined
                            ? `${linked.payload.jin} 斤`
                            : '';
                    return (
                      <div
                        key={eid}
                        onClick={() => onJumpToEntry?.(linked)}
                        role="button"
                        tabIndex={0}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter' || e.key === ' ') {
                            e.preventDefault();
                            onJumpToEntry?.(linked);
                          }
                        }}
                        title="点击跳转到时间线对应卡片"
                        className="group flex cursor-pointer items-center justify-between gap-2 rounded-xl border border-zinc-200 bg-white px-2.5 py-1.5 text-[11px] text-zinc-800 transition hover:border-zinc-400 hover:bg-zinc-50/70"
                      >
                        <div className="min-w-0 flex-1 truncate">
                          <span className="font-medium group-hover:underline underline-offset-2">{linked.summary}</span>
                          {metricText ? (
                            <span className="ml-1.5 text-zinc-500 tabular-nums">{metricText}</span>
                          ) : null}
                        </div>
                        <div
                          className="flex shrink-0 items-center gap-1"
                          onClick={(e) => e.stopPropagation()}
                        >
                          {linked.kind === 'meal' ? (
                            <button
                              type="button"
                              onClick={() => void onToggleHalve(linked)}
                              className="inline-flex items-center rounded border border-zinc-200 px-1.5 py-0.5 text-[10px] text-zinc-600 hover:bg-zinc-50"
                              title="双人份折半"
                            >
                              <Divide className="h-2.5 w-2.5" />
                              {linked.payload.is_halved ? '×2' : '2'}
                            </button>
                          ) : null}
                          {linked.status === 'draft' ? (
                            <>
                              <button
                                type="button"
                                onClick={() => void onConfirmEntry(linked)}
                                className="inline-flex items-center gap-0.5 rounded bg-zinc-900 px-2 py-0.5 text-[10px] font-medium text-white hover:bg-zinc-800"
                              >
                                <Check className="h-2.5 w-2.5" />
                                确认记录
                              </button>
                              {confirmDeleteId === linked.id ? (
                                <>
                                  <button
                                    type="button"
                                    onClick={() => {
                                      setConfirmDeleteId(null);
                                      void onDeleteEntry(linked.id);
                                    }}
                                    className="rounded bg-rose-600 px-1.5 py-0.5 text-[10px] font-medium text-white hover:bg-rose-700"
                                  >
                                    确认删
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => setConfirmDeleteId(null)}
                                    className="rounded border border-zinc-200 px-1.5 py-0.5 text-[10px] text-zinc-500"
                                  >
                                    取消
                                  </button>
                                </>
                              ) : (
                                <button
                                  type="button"
                                  onClick={() => setConfirmDeleteId(linked.id)}
                                  className="rounded p-0.5 text-zinc-400 hover:bg-rose-50 hover:text-rose-600"
                                  title="丢弃此草稿"
                                >
                                  <X className="h-3 w-3" />
                                </button>
                              )}
                            </>
                          ) : (
                            <span className="rounded bg-emerald-50 px-1.5 py-0.5 text-[10px] text-emerald-700">
                              已记录
                            </span>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
                );
              })() : null}
            </div>
            <span className="mt-0.5 px-1 text-[10px] text-zinc-400 tabular-nums">
              {m.createdAt.slice(11, 16)}
            </span>
          </div>
                    ))
                  : null}
              </div>
            );
          })}
      </div>

      <form onSubmit={(e) => void handleSend(e)} className="border-t border-zinc-100 p-2.5">
        {images.length > 0 ? (
          <div className="mb-2 flex gap-1.5">
            {images.map((src, i) => (
              <div key={i} className="relative">
                <img src={src} alt="图" className="h-12 w-12 rounded-lg object-cover" />
                <button
                  type="button"
                  onClick={() => setImages((prev) => prev.filter((_, idx) => idx !== i))}
                  className="absolute -right-1 -top-1 rounded-full bg-zinc-900 p-0.5 text-white"
                >
                  <X className="h-2.5 w-2.5" />
                </button>
              </div>
            ))}
          </div>
        ) : null}

        {progressText ? (
          <div className="mb-1.5 flex items-center gap-1.5 rounded bg-zinc-50 px-2 py-1 text-[11px] text-zinc-600">
            <Loader2 className="h-3 w-3 animate-spin text-zinc-500" />
            <span>{progressText}</span>
          </div>
        ) : null}

        {error ? (
          <p className="mb-1.5 rounded bg-rose-50 px-2 py-1 text-[11px] text-rose-700">{error}</p>
        ) : null}

        <div className="flex items-center gap-1.5">
          <input
            ref={fileRef}
            type="file"
            accept="image/*,.heic,.heif"
            multiple
            className="hidden"
            onChange={(e) => void handlePickFiles(e.target.files)}
          />
          <button
            type="button"
            disabled={convertingImg}
            onClick={() => fileRef.current?.click()}
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-lg border border-zinc-200 text-zinc-600 hover:text-zinc-900 disabled:opacity-50"
            title="拍照或选图（支持 JPG/PNG/HEIC）"
          >
            {convertingImg ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Camera className="h-3.5 w-3.5" />}
          </button>
          <input
            type="text"
            value={input}
            onChange={(e) => setInput(e.target.value)}
            placeholder="问 AI 复盘或规划…"
            className="h-8 flex-1 rounded-lg border border-zinc-200 bg-zinc-50 px-2.5 text-xs focus:border-zinc-400 focus:bg-white focus:outline-none"
          />
          <button
            type="submit"
            disabled={busy}
            className="flex h-8 shrink-0 items-center gap-1 rounded-lg bg-zinc-900 px-3 text-xs font-medium text-white disabled:opacity-50"
          >
            {busy ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Send className="h-3.5 w-3.5" />}
          </button>
        </div>
      </form>

      <ImageLightbox url={lightboxUrl} onClose={() => setLightboxUrl(null)} />
    </div>
  );
}
