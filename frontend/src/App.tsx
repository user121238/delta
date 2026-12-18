import { useCallback, useEffect, useState } from 'react';
import { BarChart3, Clock, Loader2, Lock, MessageSquare } from 'lucide-react';
import { api, localTodayIso, setAuthRequiredHandler } from './api';
import { ChatDrawer } from './components/ChatDrawer';
import { ComposerBar } from './components/ComposerBar';
import { SettingsModal } from './components/SettingsModal';
import { TimelineFeed } from './components/TimelineFeed';
import { TopSummaryBar } from './components/TopSummaryBar';
import { TrendsPanel } from './components/TrendsPanel';
import type { EntryDto, EntryKind, EntryPayload, TrendsResponse } from './types';

type MobileTab = 'timeline' | 'trends' | 'chat';
type DesktopRightTab = 'trends' | 'chat';

export function App() {
  const [authChecked, setAuthChecked] = useState(false);
  const [pinRequired, setPinRequired] = useState(false);
  const [authenticated, setAuthenticated] = useState(false);
  const [pinInput, setPinInput] = useState('');
  const [pinBusy, setPinBusy] = useState(false);
  const [pinError, setPinError] = useState<string | null>(null);

  const [entries, setEntries] = useState<EntryDto[]>([]);
  const [trashEntries, setTrashEntries] = useState<EntryDto[]>([]);
  const [trends, setTrends] = useState<TrendsResponse | null>(null);
  const [targetWeightJin, setTargetWeightJin] = useState(132);
  const [filterKind, setFilterKind] = useState('all');
  const [timelineDate, setTimelineDate] = useState<string>(() => localTodayIso());
  const [highlightedEntryId, setHighlightedEntryId] = useState<number | null>(null);
  const [jumpSeq, setJumpSeq] = useState(0);
  const [mobileTab, setMobileTab] = useState<MobileTab>('timeline');
  const [desktopRightTab, setDesktopRightTab] = useState<DesktopRightTab>('trends');
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [chatRefreshToken, setChatRefreshToken] = useState(0);
  const [toast, setToast] = useState<string | null>(null);

  useEffect(() => {
    setAuthRequiredHandler(() => {
      setPinRequired(true);
      setAuthenticated(false);
    });
    api
      .getAuthStatus()
      .then((res) => {
        setPinRequired(res.pinRequired);
        setAuthenticated(res.authenticated);
      })
      .catch(() => {
        setAuthenticated(true);
      })
      .finally(() => setAuthChecked(true));

    return () => setAuthRequiredHandler(null);
  }, []);

  const refreshAll = useCallback(async () => {
    const [entriesData, trashData, trendsData, settingsData] = await Promise.all([
      api.getEntries(),
      api.getTrash(),
      api.getTrends(30),
      api.getSettings(),
    ]);
    setEntries(entriesData);
    setTrashEntries(trashData);
    setTrends(trendsData);
    setTargetWeightJin(settingsData.profile.targetWeightJin);
  }, []);

  useEffect(() => {
    if (!authChecked || !authenticated) return;
    void refreshAll();
  }, [authChecked, authenticated, refreshAll]);

  async function handlePinSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (pinBusy || !pinInput.trim()) return;
    setPinBusy(true);
    setPinError(null);
    try {
      await api.login(pinInput.trim());
      setPinInput('');
      setAuthenticated(true);
    } catch (err) {
      setPinError(err instanceof Error ? err.message : '解锁失败');
    } finally {
      setPinBusy(false);
    }
  }

  async function handleLogout() {
    await api.logout();
    setSettingsOpen(false);
    setAuthenticated(false);
  }

  function showToast(msg: string) {
    setToast(msg);
    window.setTimeout(() => {
      setToast((prev) => (prev === msg ? null : prev));
    }, 4500);
  }

  async function handleSubmitLog(input: {
    rawText: string;
    occurredDate: string;
    mediaDataUrls: string[];
    useAi: boolean;
    manualKind?: EntryKind;
    manualSummary?: string;
    manualPayload?: EntryPayload;
  }) {
    const res = await api.createLog(input);
    if (res.reply) showToast(res.reply);
    await refreshAll();
  }

  async function handleConfirm(entry: EntryDto) {
    await api.updateEntry(entry.id, { status: 'confirmed' });
    await refreshAll();
  }

  async function handleConfirmAll(ids: number[]) {
    if (ids.length === 0) return;
    const res = await api.confirmAllDrafts(ids);
    await refreshAll();
    if (res.confirmedCount > 0) {
      showToast(`已一键确认 ${res.confirmedCount} 条草稿记录。`);
    }
  }

  useEffect(() => {
    if (!highlightedEntryId) return;
    const scrollTimer = window.setTimeout(() => {
      const el = document.getElementById(`entry-card-${highlightedEntryId}`);
      el?.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }, 60);
    const clearTimer = window.setTimeout(() => {
      setHighlightedEntryId((cur) => (cur === highlightedEntryId ? null : cur));
    }, 2000);
    return () => {
      window.clearTimeout(scrollTimer);
      window.clearTimeout(clearTimer);
    };
  }, [highlightedEntryId, jumpSeq, mobileTab, timelineDate, filterKind]);

  function handleJumpToEntry(entry: EntryDto) {
    if (filterKind !== 'all' && filterKind !== entry.kind) {
      setFilterKind('all');
    }
    if (timelineDate !== 'all' && timelineDate !== entry.occurredDate) {
      setTimelineDate(entry.occurredDate);
    }
    setMobileTab('timeline');
    setHighlightedEntryId(entry.id);
    setJumpSeq((n) => n + 1);
  }

  async function handleToggleHalve(entry: EntryDto) {
    await api.toggleHalveMeal(entry.id);
    await refreshAll();
  }

  async function handleRecalculate(id: number, hint?: string, rawText?: string) {
    await api.recalculateEntry(id, { hint, rawText });
    await refreshAll();
    showToast('已按最新信息重新计算热量与明细。');
  }

  async function handleUpdate(
    id: number,
    patch: { occurredDate?: string; occurredAt?: string; summary?: string; rawText?: string; payload?: EntryPayload }
  ) {
    await api.updateEntry(id, patch);
    await refreshAll();
  }

  async function handleDelete(id: number) {
    await api.deleteEntry(id);
    await refreshAll();
  }

  async function handleRestore(id: number) {
    await api.restoreEntry(id);
    await refreshAll();
    showToast('已从回收站恢复该记录。');
  }

  async function handlePurge(id: number) {
    await api.purgeEntry(id);
    await refreshAll();
  }

  if (!authChecked) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-[#F7F7F5] text-zinc-400">
        <Loader2 className="h-5 w-5 animate-spin" />
      </div>
    );
  }

  if (pinRequired && !authenticated) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-[#F7F7F5] px-4">
        <form
          onSubmit={(e) => void handlePinSubmit(e)}
          className="w-full max-w-xs space-y-4 rounded-2xl border border-zinc-200 bg-white p-6 shadow-sm"
        >
          <div className="flex items-center gap-2.5">
            <img src="/favicon.svg" alt="Delta" className="h-8 w-8 rounded-lg" />
            <div>
              <h1 className="text-sm font-semibold text-zinc-900">Delta · 轻迹</h1>
              <p className="text-[11px] text-zinc-400">记下三餐与风，静候微小的改变</p>
            </div>
          </div>

          <div className="space-y-1.5">
            <label className="flex items-center gap-1.5 text-xs font-medium text-zinc-700">
              <Lock className="h-3.5 w-3.5 text-zinc-400" />
              请输入访问密码
            </label>
            <input
              type="password"
              autoFocus
              value={pinInput}
              onChange={(e) => setPinInput(e.target.value)}
              placeholder="输入 PIN 解锁个人账本"
              className="w-full rounded-xl border border-zinc-200 bg-zinc-50 px-3 py-2 text-sm focus:border-zinc-400 focus:bg-white focus:outline-none"
            />
          </div>

          {pinError ? (
            <p className="rounded-lg bg-rose-50 px-2.5 py-1.5 text-xs text-rose-700">{pinError}</p>
          ) : null}

          <button
            type="submit"
            disabled={pinBusy || !pinInput.trim()}
            className="flex w-full items-center justify-center gap-1.5 rounded-xl bg-zinc-900 py-2 text-xs font-medium text-white hover:bg-zinc-800 disabled:opacity-50"
          >
            {pinBusy ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : null}
            解锁进入
          </button>
        </form>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-[#F7F7F5] text-zinc-900">
      <TopSummaryBar
        today={trends?.today ?? null}
        targetWeightJin={targetWeightJin}
        onOpenSettings={() => setSettingsOpen(true)}
      />

      {toast ? (
        <div className="mx-auto mt-3 max-w-6xl px-4">
          <div className="rounded-xl border border-zinc-200 bg-white px-3.5 py-2 text-xs text-zinc-700 shadow-xs">
            {toast}
          </div>
        </div>
      ) : null}

      <main
        className={`mx-auto max-w-6xl px-4 pt-4 lg:pb-10 ${
          mobileTab === 'chat' ? 'pb-16' : 'pb-24'
        }`}
      >
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
          {/* Primary Column: Timeline-First */}
          <div
            className={`space-y-4 lg:col-span-7 xl:col-span-8 ${
              mobileTab === 'timeline' ? 'block' : 'hidden lg:block'
            }`}
          >
            <ComposerBar onSubmitLog={handleSubmitLog} />

            <TimelineFeed
              entries={entries}
              trashEntries={trashEntries}
              filterKind={filterKind}
              onFilterChange={setFilterKind}
              selectedDate={timelineDate}
              onSelectDate={setTimelineDate}
              highlightedEntryId={highlightedEntryId}
              onConfirm={handleConfirm}
              onConfirmAll={handleConfirmAll}
              onToggleHalve={handleToggleHalve}
              onRecalculate={handleRecalculate}
              onUpdate={handleUpdate}
              onDelete={handleDelete}
              onRestore={handleRestore}
              onPurge={handlePurge}
            />
          </div>

          {/* Secondary Column: Trends & AI Copilot */}
          <aside className="lg:col-span-5 xl:col-span-4">
            {/* Desktop switcher */}
            <div className="mb-3 hidden rounded-xl border border-zinc-200 bg-white p-1 lg:grid lg:grid-cols-2">
              <button
                type="button"
                onClick={() => setDesktopRightTab('trends')}
                className={`flex items-center justify-center gap-1.5 rounded-lg py-1.5 text-xs font-medium transition ${
                  desktopRightTab === 'trends'
                    ? 'bg-zinc-900 text-white'
                    : 'text-zinc-500 hover:text-zinc-900'
                }`}
              >
                <BarChart3 className="h-3.5 w-3.5" />
                数据与趋势
              </button>
              <button
                type="button"
                onClick={() => setDesktopRightTab('chat')}
                className={`flex items-center justify-center gap-1.5 rounded-lg py-1.5 text-xs font-medium transition ${
                  desktopRightTab === 'chat'
                    ? 'bg-zinc-900 text-white'
                    : 'text-zinc-500 hover:text-zinc-900'
                }`}
              >
                <MessageSquare className="h-3.5 w-3.5" />
                AI 复盘对话
              </button>
            </div>

            <div className={mobileTab === 'trends' ? 'block lg:hidden' : 'hidden'}>
              <TrendsPanel
                today={trends?.today ?? null}
                weightPoints={trends?.weightPoints ?? []}
                calorieDays={trends?.calorieDays ?? []}
                targetWeightJin={targetWeightJin}
              />
            </div>

            <div className={mobileTab === 'chat' ? 'block lg:hidden' : 'hidden'}>
              <ChatDrawer
                entries={entries}
                refreshToken={chatRefreshToken}
                onEntriesCreated={() => refreshAll()}
                onConfirmEntry={handleConfirm}
                onConfirmDrafts={handleConfirmAll}
                onToggleHalve={handleToggleHalve}
                onDeleteEntry={handleDelete}
                onJumpToEntry={handleJumpToEntry}
              />
            </div>

            <div className="hidden lg:block">
              {desktopRightTab === 'trends' ? (
                <TrendsPanel
                  today={trends?.today ?? null}
                  weightPoints={trends?.weightPoints ?? []}
                  calorieDays={trends?.calorieDays ?? []}
                  targetWeightJin={targetWeightJin}
                />
              ) : (
                <ChatDrawer
                  entries={entries}
                  refreshToken={chatRefreshToken}
                  onEntriesCreated={() => refreshAll()}
                  onConfirmEntry={handleConfirm}
                  onConfirmDrafts={handleConfirmAll}
                  onToggleHalve={handleToggleHalve}
                  onDeleteEntry={handleDelete}
                  onJumpToEntry={handleJumpToEntry}
                />
              )}
            </div>
          </aside>
        </div>
      </main>

      {/* Mobile Bottom Navigation */}
      <nav className="fixed bottom-0 left-0 right-0 z-30 grid grid-cols-3 border-t border-zinc-200 bg-white/95 backdrop-blur-md lg:hidden">
        <button
          type="button"
          onClick={() => setMobileTab('timeline')}
          className={`flex flex-col items-center gap-0.5 py-2 text-[11px] font-medium ${
            mobileTab === 'timeline' ? 'text-zinc-900' : 'text-zinc-400'
          }`}
        >
          <Clock className="h-4 w-4" />
          时间线
        </button>
        <button
          type="button"
          onClick={() => setMobileTab('trends')}
          className={`flex flex-col items-center gap-0.5 py-2 text-[11px] font-medium ${
            mobileTab === 'trends' ? 'text-zinc-900' : 'text-zinc-400'
          }`}
        >
          <BarChart3 className="h-4 w-4" />
          趋势
        </button>
        <button
          type="button"
          onClick={() => setMobileTab('chat')}
          className={`flex flex-col items-center gap-0.5 py-2 text-[11px] font-medium ${
            mobileTab === 'chat' ? 'text-zinc-900' : 'text-zinc-400'
          }`}
        >
          <MessageSquare className="h-4 w-4" />
          AI 复盘
        </button>
      </nav>

      <SettingsModal
        open={settingsOpen}
        pinRequired={pinRequired}
        onClose={() => setSettingsOpen(false)}
        onSaved={async () => {
          await refreshAll();
          setChatRefreshToken((t) => t + 1);
        }}
        onLogout={handleLogout}
      />
    </div>
  );
}

export default App;
