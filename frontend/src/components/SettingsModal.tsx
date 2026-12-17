import { useEffect, useState } from 'react';
import { Loader2, X } from 'lucide-react';
import { api } from '../api';
import type { UserProfileDto } from '../types';

interface Props {
  open: boolean;
  onClose: () => void;
  onSaved: () => Promise<void>;
}

export function SettingsModal({ open, onClose, onSaved }: Props) {
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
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

  useEffect(() => {
    if (!open) return;
    setLoading(true);
    setError(null);
    api
      .getSettings()
      .then((res) => {
        setProfile(res.profile);
        setBaseUrl(res.ai.baseUrl || 'https://api.deepseek.com/v1');
        setApiKey(res.ai.apiKeyMasked || '');
        setHasApiKey(res.ai.hasApiKey);
        setModel(res.ai.model || 'deepseek-chat');
        setVisionBaseUrl(res.ai.visionBaseUrl || '');
        setVisionApiKey(res.ai.visionApiKeyMasked || '');
        setHasVisionApiKey(res.ai.hasVisionApiKey);
        setVisionModel(res.ai.visionModel || '');
      })
      .catch((e) => setError(e instanceof Error ? e.message : '加载设置失败'))
      .finally(() => setLoading(false));
  }, [open]);

  if (!open) return null;

  function applyPreset(preset: 'deepseek' | 'zhipu' | 'hybrid') {
    if (preset === 'deepseek') {
      setBaseUrl('https://api.deepseek.com/v1');
      setModel('deepseek-chat');
      setVisionBaseUrl('');
      setVisionModel('');
    } else if (preset === 'zhipu') {
      setBaseUrl('https://open.bigmodel.cn/api/paas/v4');
      setModel('glm-4-flash-250414');
      setVisionBaseUrl('');
      setVisionModel('glm-4v-flash');
    } else {
      setBaseUrl('https://api.deepseek.com/v1');
      setModel('deepseek-chat');
      setVisionBaseUrl('https://open.bigmodel.cn/api/paas/v4');
      setVisionModel('glm-4v-flash');
    }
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
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h3 className="text-xs font-semibold text-zinc-800">OpenAI 兼容接口（便宜/免费模型）</h3>
                <div className="flex flex-wrap gap-1">
                  <button
                    type="button"
                    onClick={() => applyPreset('zhipu')}
                    className="rounded-md border border-zinc-200 bg-zinc-50 px-2 py-0.5 text-[11px] hover:bg-zinc-100"
                  >
                    智谱免费组合 (4-flash + 4v-flash)
                  </button>
                  <button
                    type="button"
                    onClick={() => applyPreset('deepseek')}
                    className="rounded-md border border-zinc-200 bg-zinc-50 px-2 py-0.5 text-[11px] hover:bg-zinc-100"
                  >
                    DeepSeek (纯文本)
                  </button>
                  <button
                    type="button"
                    onClick={() => applyPreset('hybrid')}
                    className="rounded-md border border-zinc-200 bg-zinc-50 px-2 py-0.5 text-[11px] hover:bg-zinc-100"
                  >
                    DeepSeek + 智谱识图混搭
                  </button>
                </div>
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
                <span className="text-zinc-500">
                  主 API Key {hasApiKey ? '(已配置，不修改请保留脱敏占位)' : ''}
                </span>
                <input
                  type="password"
                  value={apiKey}
                  onChange={(e) => setApiKey(e.target.value)}
                  placeholder="sk-..."
                  className="mt-1 w-full rounded-lg border border-zinc-200 px-2.5 py-1.5"
                />
              </label>

              <div className="rounded-xl bg-zinc-50 p-3 space-y-2.5">
                <div>
                  <span className="font-medium text-zinc-700">可选：独立视觉识图模型覆盖</span>
                  <p className="text-[11px] text-zinc-500">
                    DeepSeek 主模型不支持图片。如主模型用 DeepSeek，可在此填入智谱免费视觉模型（如 glm-4v-flash），传图时自动路由过去。
                  </p>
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
              </div>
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
