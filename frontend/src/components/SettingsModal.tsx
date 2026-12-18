import { useEffect, useRef, useState } from 'react';
import { Check, Download, Loader2, Lock, RotateCcw, Upload, X } from 'lucide-react';
import { api } from '../api';
import type { AiConfigView, ImportResultResponse, UserProfileDto } from '../types';

interface Props {
  open: boolean;
  pinRequired?: boolean;
  onClose: () => void;
  onSaved: () => Promise<void>;
  onLogout?: () => Promise<void>;
}

interface AiPreset {
  id: string;
  label: string;
  badge: string;
  baseUrl: string;
  model: string;
  visionBaseUrl: string;
  visionModel: string;
}

const AI_PRESETS: AiPreset[] = [
  {
    id: 'sn-6.9',
    label: '商汤 sensenova-6.9-flash',
    badge: '推荐 · 文本+识图',
    baseUrl: 'https://token.sensenova.cn/v1',
    model: 'sensenova-6.9-flash',
    visionBaseUrl: '',
    visionModel: '',
  },
  {
    id: 'sn-6.8-lite',
    label: '商汤 sensenova-6.8-flash-lite',
    badge: '轻量 · 文本+识图',
    baseUrl: 'https://token.sensenova.cn/v1',
    model: 'sensenova-6.8-flash-lite',
    visionBaseUrl: '',
    visionModel: '',
  },
  {
    id: 'sn-ds',
    label: '商汤 deepseek-flash',
    badge: '免费池 · 文本+识图',
    baseUrl: 'https://token.sensenova.cn/v1',
    model: 'deepseek-flash',
    visionBaseUrl: '',
    visionModel: '',
  },
  {
    id: 'sn-glm',
    label: '商汤 glm-5.3',
    badge: '纯文本 + 6.9 识图',
    baseUrl: 'https://token.sensenova.cn/v1',
    model: 'glm-5.3',
    visionBaseUrl: 'https://token.sensenova.cn/v1',
    visionModel: 'sensenova-6.9-flash',
  },
  {
    id: 'sn-kimi',
    label: '商汤 kimi-k3',
    badge: '长文本 + 6.9 识图',
    baseUrl: 'https://token.sensenova.cn/v1',
    model: 'kimi-k3',
    visionBaseUrl: 'https://token.sensenova.cn/v1',
    visionModel: 'sensenova-6.9-flash',
  },
  {
    id: 'zhipu',
    label: '智谱 glm-4-flash + 4v',
    badge: '备用组合',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    model: 'glm-4-flash-250414',
    visionBaseUrl: '',
    visionModel: 'glm-4v-flash',
  },
  {
    id: 'deepseek-hybrid',
    label: 'DeepSeek 官方 + 智谱识图',
    badge: '混搭',
    baseUrl: 'https://api.deepseek.com/v1',
    model: 'deepseek-chat',
    visionBaseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    visionModel: 'glm-4v-flash',
  },
];

function normalizeEndpoint(url: string) {
  return url.trim().replace(/\/+$/, '').toLowerCase();
}

function sourceLabel(src?: AiConfigView['primarySource'] | AiConfigView['visionSource']) {
  if (src === 'database') return '数据库自定义覆盖';
  if (src === 'env') return '环境变量 .env';
  if (src === 'same_as_primary') return '沿用主 API Key';
  return '未配置';
}

export function SettingsModal({ open, pinRequired, onClose, onSaved, onLogout }: Props) {
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [importing, setImporting] = useState(false);
  const [importMode, setImportMode] = useState<'merge' | 'replace'>('merge');
  const [pendingReplaceFile, setPendingReplaceFile] = useState<File | null>(null);
  const [importNotice, setImportNotice] = useState<string | null>(null);
  const [resettingAi, setResettingAi] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const importFileRef = useRef<HTMLInputElement | null>(null);
  const [profile, setProfile] = useState<UserProfileDto>({
    gender: '男',
    age: 31,
    heightCm: 165,
    bmrKcal: 1590,
    sedentaryTdeeKcal: 1900,
    targetWeightJin: 132,
    dailyCalorieBudget: 1900,
    preferences: '',
  });

  const [baseUrl, setBaseUrl] = useState('https://api.deepseek.com/v1');
  const [apiKey, setApiKey] = useState('');
  const [hasApiKey, setHasApiKey] = useState(false);
  const [model, setModel] = useState('deepseek-chat');

  const [visionBaseUrl, setVisionBaseUrl] = useState('');
  const [visionApiKey, setVisionApiKey] = useState('');
  const [hasVisionApiKey, setHasVisionApiKey] = useState(false);
  const [visionModel, setVisionModel] = useState('');
  const [primarySource, setPrimarySource] = useState<AiConfigView['primarySource']>('none');
  const [visionSource, setVisionSource] = useState<AiConfigView['visionSource']>('none');
  const [hasDbOverride, setHasDbOverride] = useState(false);
  const [savedKeysMasked, setSavedKeysMasked] = useState<Record<string, string>>({});

  function applyAiView(ai: AiConfigView) {
    setBaseUrl(ai.baseUrl || 'https://token.sensenova.cn/v1');
    setApiKey(ai.apiKeyMasked || '');
    setHasApiKey(ai.hasApiKey);
    setModel(ai.model || 'sensenova-6.9-flash');
    setVisionBaseUrl(ai.visionBaseUrl || '');
    setVisionApiKey(ai.visionApiKeyMasked || '');
    setHasVisionApiKey(ai.hasVisionApiKey);
    setVisionModel(ai.visionModel || '');
    setPrimarySource(ai.primarySource ?? 'none');
    setVisionSource(ai.visionSource ?? 'none');
    setHasDbOverride(Boolean(ai.hasDbOverride));
    setSavedKeysMasked(ai.savedKeysMasked ?? {});
  }

  useEffect(() => {
    if (!open) return;
    setLoading(true);
    setError(null);
    api
      .getSettings()
      .then((res) => {
        setProfile(res.profile);
        applyAiView(res.ai);
      })
      .catch((e) => setError(e instanceof Error ? e.message : '加载设置失败'))
      .finally(() => setLoading(false));
  }, [open]);

  async function handleResetAi() {
    setResettingAi(true);
    setError(null);
    try {
      const res = await api.resetAiSettings();
      applyAiView(res.ai);
      await onSaved();
    } catch (err) {
      setError(err instanceof Error ? err.message : '恢复默认失败');
    } finally {
      setResettingAi(false);
    }
  }

  async function handleExport() {
    setExporting(true);
    setError(null);
    try {
      await api.downloadExport();
    } catch (err) {
      setError(err instanceof Error ? err.message : '导出备份失败');
    } finally {
      setExporting(false);
    }
  }

  function formatImportSummary(res: ImportResultResponse) {
    const modeLabel = res.mode === 'replace' ? '整库恢复完成' : '增量合并完成';
    const parts = [
      `日志 ${res.importedEntries} 条`,
      res.importedTrash > 0 ? `回收站 ${res.importedTrash} 条` : null,
      `对话 ${res.importedMessages} 条`,
      res.importedMediaFiles > 0 ? `图片 ${res.importedMediaFiles} 张` : null,
      res.skippedDuplicates > 0 ? `跳过重复 ${res.skippedDuplicates} 条` : null,
    ].filter(Boolean);
    const backupHint = res.preImportBackupFile ? `（已自动留存还原前快照：${res.preImportBackupFile}）` : '';
    return `${modeLabel}：${parts.join('、')}${backupHint}`;
  }

  async function runImport(file: File, mode: 'merge' | 'replace') {
    setImporting(true);
    setError(null);
    setImportNotice(null);
    try {
      const res = await api.importBackup(file, mode);
      setImportNotice(formatImportSummary(res));
      setPendingReplaceFile(null);
      await onSaved();
    } catch (err) {
      setError(err instanceof Error ? err.message : '导入备份失败');
    } finally {
      setImporting(false);
      if (importFileRef.current) importFileRef.current.value = '';
    }
  }

  function handlePickImportFile(files: FileList | null) {
    const file = files?.[0];
    if (!file) return;
    setError(null);
    setImportNotice(null);
    if (importMode === 'replace') {
      setPendingReplaceFile(file);
      return;
    }
    void runImport(file, 'merge');
  }

  if (!open) return null;

  function selectPreset(preset: AiPreset) {
    setBaseUrl(preset.baseUrl);
    setModel(preset.model);
    setVisionBaseUrl(preset.visionBaseUrl);
    setVisionModel(preset.visionModel);

    const primaryMasked = savedKeysMasked[normalizeEndpoint(preset.baseUrl)] ?? '';
    setApiKey(primaryMasked);
    setHasApiKey(Boolean(primaryMasked));

    const visionMasked = preset.visionBaseUrl
      ? (savedKeysMasked[normalizeEndpoint(preset.visionBaseUrl)] ?? '')
      : '';
    setVisionApiKey(visionMasked);
    setHasVisionApiKey(Boolean(visionMasked));
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    setError(null);
    try {
      await api.updateSettings({
        profile,
        ai: {
          baseUrl,
          apiKey,
          model,
          visionBaseUrl,
          visionApiKey,
          visionModel,
        },
      });
      await onSaved();
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : '保存失败');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4">
      <div className="max-h-[90vh] w-full max-w-xl overflow-y-auto rounded-2xl bg-white p-5 shadow-xl">
        <div className="mb-4 flex items-center justify-between">
          <div>
            <h2 className="text-base font-semibold text-zinc-900">个人基线与 AI 模型配置</h2>
            <p className="text-xs text-zinc-500">支持环境变量默认值或在此覆盖保存到本地 SQLite</p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg p-1.5 text-zinc-400 hover:bg-zinc-100 hover:text-zinc-700"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        {loading ? (
          <div className="flex justify-center py-10 text-zinc-400">
            <Loader2 className="h-5 w-5 animate-spin" />
          </div>
        ) : (
          <form onSubmit={(e) => void handleSave(e)} className="space-y-5 text-xs">
            {/* Profile Section */}
            <section className="space-y-3 rounded-xl border border-zinc-200 p-3.5">
              <h3 className="text-xs font-semibold text-zinc-800">个人参数与热量红线</h3>
              <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3">
                <label className="block">
                  <span className="text-zinc-500">基础代谢 BMR (kcal)</span>
                  <input
                    type="number"
                    value={profile.bmrKcal}
                    onChange={(e) => setProfile({ ...profile, bmrKcal: Number(e.target.value) || 0 })}
                    className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5 tabular-nums"
                  />
                </label>
                <label className="block">
                  <span className="text-zinc-500">目标体重 (斤)</span>
                  <input
                    type="number"
                    step="0.5"
                    value={profile.targetWeightJin}
                    onChange={(e) =>
                      setProfile({ ...profile, targetWeightJin: Number(e.target.value) || 0 })
                    }
                    className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5 tabular-nums"
                  />
                </label>
                <label className="block col-span-2 sm:col-span-1">
                  <span className="text-zinc-500">基础日摄入预算 (kcal)</span>
                  <input
                    type="number"
                    value={profile.dailyCalorieBudget}
                    onChange={(e) =>
                      setProfile({ ...profile, dailyCalorieBudget: Number(e.target.value) || 0 })
                    }
                    className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5 tabular-nums"
                  />
                </label>
              </div>
              <label className="block">
                <span className="text-zinc-500">生活与饮食偏好（会拼入 AI 动态上下文）</span>
                <textarea
                  rows={2}
                  value={profile.preferences}
                  onChange={(e) => setProfile({ ...profile, preferences: e.target.value })}
                  className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5"
                />
              </label>
            </section>

            {/* AI Endpoint Section */}
            <section className="space-y-3 rounded-xl border border-zinc-200 p-3.5">
              <div>
                <h3 className="text-xs font-semibold text-zinc-800">AI 模型快速切换（勾选哪个用哪个）</h3>
                <p className="text-[11px] text-zinc-500">
                  已配置各节点 Key 会自动记住，点选模型后点底部「保存配置」立即生效
                </p>
              </div>

              <div className="grid grid-cols-1 gap-1.5 sm:grid-cols-2">
                {AI_PRESETS.map((preset) => {
                  const selected =
                    normalizeEndpoint(baseUrl) === normalizeEndpoint(preset.baseUrl) &&
                    model.trim() === preset.model;
                  const keySaved = Boolean(savedKeysMasked[normalizeEndpoint(preset.baseUrl)]);
                  return (
                    <button
                      key={preset.id}
                      type="button"
                      onClick={() => selectPreset(preset)}
                      className={`flex items-center justify-between gap-2 rounded-xl border px-2.5 py-2 text-left transition ${
                        selected
                          ? 'border-zinc-900 bg-zinc-900 text-white'
                          : 'border-zinc-200 bg-zinc-50/70 text-zinc-800 hover:border-zinc-300 hover:bg-white'
                      }`}
                    >
                      <div className="min-w-0">
                        <div className="flex items-center gap-1.5 font-medium text-[11px] truncate">
                          <span>{preset.label}</span>
                        </div>
                        <div
                          className={`mt-0.5 text-[10px] ${
                            selected ? 'text-zinc-300' : 'text-zinc-500'
                          }`}
                        >
                          {preset.badge}
                          {!keySaved ? ' · 需填Key' : ''}
                        </div>
                      </div>
                      <span
                        className={`flex h-4 w-4 shrink-0 items-center justify-center rounded-full border ${
                          selected
                            ? 'border-white bg-white text-zinc-900'
                            : 'border-zinc-300 bg-white text-transparent'
                        }`}
                      >
                        <Check className="h-2.5 w-2.5" />
                      </span>
                    </button>
                  );
                })}
              </div>

              <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2">
                <label className="block">
                  <span className="text-zinc-500">主接口 Base URL</span>
                  <input
                    type="text"
                    value={baseUrl}
                    onChange={(e) => setBaseUrl(e.target.value)}
                    placeholder="https://api.deepseek.com/v1"
                    className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5"
                  />
                </label>
                <label className="block">
                  <span className="text-zinc-500">主模型名称</span>
                  <input
                    type="text"
                    value={model}
                    onChange={(e) => setModel(e.target.value)}
                    placeholder="deepseek-chat / glm-4v-flash"
                    className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5"
                  />
                </label>
              </div>

              <label className="block">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-zinc-500">
                    主 API Key {hasApiKey ? '(不修改请保留脱敏占位)' : ''}
                  </span>
                  <span
                    className={`rounded px-1.5 py-0.5 text-[10px] ${
                      primarySource === 'database'
                        ? 'bg-amber-50 text-amber-700'
                        : primarySource === 'env'
                          ? 'bg-emerald-50 text-emerald-700'
                          : 'bg-zinc-100 text-zinc-500'
                    }`}
                  >
                    来源：{sourceLabel(primarySource)}
                  </span>
                </div>
                <input
                  type="password"
                  value={apiKey}
                  onChange={(e) => setApiKey(e.target.value)}
                  placeholder="sk-..."
                  className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5"
                />
              </label>

              <div className="rounded-xl bg-zinc-50 p-3 space-y-2.5">
                <div className="flex items-start justify-between gap-2">
                  <div>
                    <span className="font-medium text-zinc-700">可选：独立视觉识图模型覆盖</span>
                    <p className="text-[11px] text-zinc-500">
                      DeepSeek 主模型不支持图片。如主模型用 DeepSeek，可在此填入智谱免费视觉模型（如 glm-4v-flash），传图时自动路由过去。
                    </p>
                  </div>
                  <span className="shrink-0 rounded bg-white px-1.5 py-0.5 text-[10px] text-zinc-500 border border-zinc-200">
                    视觉：{sourceLabel(visionSource)}
                  </span>
                </div>
                <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                  <input
                    type="text"
                    value={visionBaseUrl}
                    onChange={(e) => setVisionBaseUrl(e.target.value)}
                    placeholder="视觉 Base URL（留空沿用主接口）"
                    className="rounded-lg border border-zinc-200 bg-white px-2.5 py-1.5"
                  />
                  <input
                    type="text"
                    value={visionModel}
                    onChange={(e) => setVisionModel(e.target.value)}
                    placeholder="视觉模型（如 glm-4v-flash）"
                    className="rounded-lg border border-zinc-200 bg-white px-2.5 py-1.5"
                  />
                </div>
                <input
                  type="password"
                  value={visionApiKey}
                  onChange={(e) => setVisionApiKey(e.target.value)}
                  placeholder={hasVisionApiKey ? '视觉 API Key 已配置' : '视觉 API Key（留空沿用主 Key）'}
                  className="w-full rounded-lg border border-zinc-200 bg-white px-2.5 py-1.5"
                />
                {hasDbOverride ? (
                  <div className="flex items-center justify-between pt-1 text-[11px] text-amber-700">
                    <span>当前使用数据库覆盖配置（优先于 .env）</span>
                    <button
                      type="button"
                      disabled={resettingAi}
                      onClick={() => void handleResetAi()}
                      className="inline-flex items-center gap-1 rounded-md border border-amber-200 bg-white px-2 py-0.5 text-[11px] text-amber-800 hover:bg-amber-50 disabled:opacity-50"
                    >
                      <RotateCcw className="h-3 w-3" />
                      {resettingAi ? '恢复中…' : '恢复 .env 默认'}
                    </button>
                  </div>
                ) : null}
              </div>
            </section>

            {/* Backup & Security Section */}
            <section className="space-y-3 rounded-xl border border-zinc-200 p-3.5">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <h3 className="text-xs font-semibold text-zinc-800">数据导出、导入与访问安全</h3>
                  <p className="text-[11px] text-zinc-500">支持 .zip 全量包（含 SQLite 与图片）、.json 或 .db 备份互导</p>
                </div>
                <div className="flex flex-wrap items-center gap-2">
                  <button
                    type="button"
                    disabled={exporting}
                    onClick={() => void handleExport()}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-zinc-200 bg-white px-3 py-1.5 text-xs font-medium text-zinc-700 hover:bg-zinc-50 disabled:opacity-50"
                  >
                    {exporting ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Download className="h-3.5 w-3.5" />}
                    导出备份 (.zip)
                  </button>
                  {pinRequired && onLogout ? (
                    <button
                      type="button"
                      onClick={() => void onLogout()}
                      className="inline-flex items-center gap-1 rounded-lg border border-zinc-200 bg-white px-3 py-1.5 text-xs text-zinc-600 hover:bg-zinc-50"
                    >
                      <Lock className="h-3.5 w-3.5" />
                      锁定离开
                    </button>
                  ) : null}
                </div>
              </div>

              <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-zinc-50 p-2.5">
                <div className="flex items-center gap-1.5 text-[11px]">
                  <span className="text-zinc-500">导入模式：</span>
                  <button
                    type="button"
                    onClick={() => {
                      setImportMode('merge');
                      setPendingReplaceFile(null);
                    }}
                    className={`rounded-md px-2 py-0.5 font-medium transition ${
                      importMode === 'merge' ? 'bg-zinc-900 text-white' : 'bg-white text-zinc-600 border border-zinc-200'
                    }`}
                  >
                    增量合并
                  </button>
                  <button
                    type="button"
                    onClick={() => setImportMode('replace')}
                    className={`rounded-md px-2 py-0.5 font-medium transition ${
                      importMode === 'replace' ? 'bg-rose-600 text-white' : 'bg-white text-zinc-600 border border-zinc-200'
                    }`}
                  >
                    整库覆盖恢复
                  </button>
                </div>

                <div>
                  <input
                    ref={importFileRef}
                    type="file"
                    accept=".zip,.json,.db"
                    className="hidden"
                    onChange={(e) => handlePickImportFile(e.target.files)}
                  />
                  <button
                    type="button"
                    disabled={importing}
                    onClick={() => importFileRef.current?.click()}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-zinc-200 bg-white px-3 py-1.5 text-xs font-medium text-zinc-700 hover:bg-zinc-100 disabled:opacity-50"
                  >
                    {importing ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Upload className="h-3.5 w-3.5" />}
                    {importing ? '正在导入…' : '选择文件导入'}
                  </button>
                </div>
              </div>

              {pendingReplaceFile ? (
                <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-rose-200 bg-rose-50 px-3 py-2 text-[11px] text-rose-800">
                  <span>
                    即将用 <strong>{pendingReplaceFile.name}</strong> 整库覆盖当前账本（会自动保留还原前备份），确认继续？
                  </span>
                  <div className="flex items-center gap-1.5">
                    <button
                      type="button"
                      disabled={importing}
                      onClick={() => void runImport(pendingReplaceFile, 'replace')}
                      className="rounded-md bg-rose-600 px-2.5 py-1 font-medium text-white hover:bg-rose-700 disabled:opacity-50"
                    >
                      确认覆盖
                    </button>
                    <button
                      type="button"
                      disabled={importing}
                      onClick={() => {
                        setPendingReplaceFile(null);
                        if (importFileRef.current) importFileRef.current.value = '';
                      }}
                      className="rounded-md border border-rose-200 bg-white px-2.5 py-1 text-rose-700 hover:bg-rose-100"
                    >
                      取消
                    </button>
                  </div>
                </div>
              ) : null}

              {importNotice ? (
                <p className="rounded-lg bg-emerald-50 px-3 py-2 text-[11px] text-emerald-800">{importNotice}</p>
              ) : null}
            </section>

            {error ? (
              <p className="rounded-lg bg-rose-50 px-3 py-2 text-rose-700">{error}</p>
            ) : null}

            <div className="flex justify-end gap-2">
              <button
                type="button"
                onClick={onClose}
                className="rounded-xl border border-zinc-200 px-4 py-2 text-zinc-600 hover:bg-zinc-50"
              >
                取消
              </button>
              <button
                type="submit"
                disabled={saving}
                className="inline-flex items-center gap-1.5 rounded-xl bg-zinc-900 px-4 py-2 font-medium text-white hover:bg-zinc-800 disabled:opacity-50"
              >
                {saving ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : null}
                保存配置
              </button>
            </div>
          </form>
        )}
      </div>
    </div>
  );
}
