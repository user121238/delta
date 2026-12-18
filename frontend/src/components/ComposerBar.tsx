import { useRef, useState } from 'react';
import { Camera, Loader2, Send, Sparkles, X } from 'lucide-react';
import { compressImageFiles, formatUnknownError, localOffsetDateIso, localTodayIso, MAX_UPLOAD_IMAGES } from '../api';
import type { EntryKind, EntryPayload } from '../types';

interface Props {
  onSubmitLog: (input: {
    rawText: string;
    occurredDate: string;
    mediaDataUrls: string[];
    useAi: boolean;
    manualKind?: EntryKind;
    manualSummary?: string;
    manualPayload?: EntryPayload;
  }) => Promise<void>;
}

export function ComposerBar({ onSubmitLog }: Props) {
  const [useAi, setUseAi] = useState(true);
  const [text, setText] = useState('');
  const [occurredDate, setOccurredDate] = useState(localTodayIso());
  const [images, setImages] = useState<string[]>([]);
  const [manualKind, setManualKind] = useState<EntryKind>('weight');
  const [manualNum, setManualNum] = useState('');
  const [manualSubNum, setManualSubNum] = useState('');
  const [busy, setBusy] = useState(false);
  const [convertingImg, setConvertingImg] = useState(false);
  const [progressText, setProgressText] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const fileRef = useRef<HTMLInputElement | null>(null);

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

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (busy) return;
    setError(null);

    if (useAi) {
      if (!text.trim() && images.length === 0) return;
      setBusy(true);
      setProgressText(
        images.length > 0
          ? `AI 正在识图（${images.length} 张）并拆解账本，多图约需 5–20 秒…`
          : 'AI 正在解析并整理时间线…'
      );
      try {
        await onSubmitLog({
          rawText: text.trim(),
          occurredDate,
          mediaDataUrls: images,
          useAi: true,
        });
        setText('');
        setImages([]);
      } catch (err) {
        setError(err instanceof Error ? err.message : '提交失败');
      } finally {
        setBusy(false);
        setProgressText(null);
      }
      return;
    }

    // Manual quick-entry mode
    const payload: EntryPayload = {};
    let summary = text.trim();
    if (manualKind === 'weight') {
      const jin = Number(manualNum);
      if (!(jin > 0)) {
        setError('请输入体重（斤）');
        return;
      }
      payload.jin = Number(jin.toFixed(2));
      payload.kg = Number((jin / 2).toFixed(2));
      summary = summary || `空腹体重 ${payload.jin} 斤`;
    } else if (manualKind === 'meal') {
      const kcal = Math.round(Number(manualNum) || 0);
      payload.kcal = kcal;
      if (manualSubNum) payload.protein_g = Number(manualSubNum) || 0;
      summary = summary || `饮食 ${kcal} kcal`;
    } else if (manualKind === 'workout') {
      const kcal = Math.round(Number(manualNum) || 0);
      payload.active_kcal = kcal;
      if (manualSubNum) payload.distance_km = Number(manualSubNum) || 0;
      summary = summary || `运动消耗 ${kcal} kcal`;
    } else {
      if (!text.trim() && images.length === 0) {
        setError('请输入随记内容或上传图片');
        return;
      }
      if (manualNum) payload.sleep_hours = Number(manualNum) || undefined;
    }

    setBusy(true);
    try {
      await onSubmitLog({
        rawText: text.trim(),
        occurredDate,
        mediaDataUrls: images,
        useAi: false,
        manualKind,
        manualSummary: summary,
        manualPayload: payload,
      });
      setText('');
      setManualNum('');
      setManualSubNum('');
      setImages([]);
    } catch (err) {
      setError(err instanceof Error ? err.message : '保存失败');
    } finally {
      setBusy(false);
    }
  }

  return (
    <form
      onSubmit={(e) => void handleSubmit(e)}
      className="rounded-2xl border border-zinc-200 bg-white p-3 shadow-sm"
    >
      {/* Mode + Date Row */}
      <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-1 rounded-lg bg-zinc-100 p-0.5 text-[11px]">
          <button
            type="button"
            onClick={() => setUseAi(true)}
            className={`inline-flex items-center gap-1 rounded-md px-2.5 py-1 font-medium transition ${
              useAi ? 'bg-white text-zinc-900 shadow-2xs' : 'text-zinc-500 hover:text-zinc-800'
            }`}
          >
            <Sparkles className="h-3 w-3" />
            AI 记日志
          </button>
          <button
            type="button"
            onClick={() => setUseAi(false)}
            className={`rounded-md px-2.5 py-1 font-medium transition ${
              !useAi ? 'bg-white text-zinc-900 shadow-2xs' : 'text-zinc-500 hover:text-zinc-800'
            }`}
          >
            快捷手记
          </button>
        </div>

        <div className="flex items-center gap-1.5 text-[11px]">
          <button
            type="button"
            onClick={() => setOccurredDate(localTodayIso())}
            className={`rounded px-1.5 py-0.5 ${
              occurredDate === localTodayIso()
                ? 'bg-zinc-900 text-white'
                : 'text-zinc-500 hover:bg-zinc-100'
            }`}
          >
            今天
          </button>
          <button
            type="button"
            onClick={() => setOccurredDate(localOffsetDateIso(-1))}
            className={`rounded px-1.5 py-0.5 ${
              occurredDate === localOffsetDateIso(-1)
                ? 'bg-zinc-900 text-white'
                : 'text-zinc-500 hover:bg-zinc-100'
            }`}
          >
            昨天
          </button>
          <input
            type="date"
            value={occurredDate}
            onChange={(e) => setOccurredDate(e.target.value)}
            className="rounded border border-zinc-200 px-1.5 py-0.5 text-[11px] text-zinc-600 tabular-nums"
          />
        </div>
      </div>

      {/* Manual quick fields */}
      {!useAi ? (
        <div className="mb-2 flex flex-wrap items-center gap-2 rounded-xl bg-zinc-50 p-2 text-xs">
          <select
            value={manualKind}
            onChange={(e) => setManualKind(e.target.value as EntryKind)}
            className="rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs font-medium"
          >
            <option value="weight">体重</option>
            <option value="meal">饮食</option>
            <option value="workout">运动</option>
            <option value="note">随记</option>
          </select>

          <input
            type="number"
            step="0.1"
            value={manualNum}
            onChange={(e) => setManualNum(e.target.value)}
            placeholder={
              manualKind === 'weight'
                ? '体重(斤) 如 140.2'
                : manualKind === 'meal'
                  ? '热量 kcal'
                  : manualKind === 'workout'
                    ? '活动消耗 kcal'
                    : '睡眠小时(可选)'
            }
            className="w-32 rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs tabular-nums"
          />

          {(manualKind === 'meal' || manualKind === 'workout') && (
            <input
              type="number"
              step="0.1"
              value={manualSubNum}
              onChange={(e) => setManualSubNum(e.target.value)}
              placeholder={manualKind === 'meal' ? '蛋白质 g (可选)' : '距离 km (可选)'}
              className="w-28 rounded-lg border border-zinc-200 bg-white px-2 py-1 text-xs tabular-nums"
            />
          )}
        </div>
      ) : null}

      {/* Image previews */}
      {images.length > 0 ? (
        <div className="mb-2 flex flex-wrap gap-2">
          {images.map((src, idx) => (
            <div key={idx} className="relative">
              <img
                src={src}
                alt="预览"
                className="h-14 w-14 rounded-xl border border-zinc-200 object-cover"
              />
              <button
                type="button"
                onClick={() => setImages((prev) => prev.filter((_, i) => i !== idx))}
                className="absolute -right-1.5 -top-1.5 rounded-full bg-zinc-900 p-0.5 text-white"
              >
                <X className="h-3 w-3" />
              </button>
            </div>
          ))}
        </div>
      ) : null}

      {/* Input Row */}
      <div className="flex items-end gap-2">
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
          className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl border border-zinc-200 text-zinc-600 hover:border-zinc-300 hover:text-zinc-900 disabled:opacity-50"
          title="拍照或选图（支持 JPG/PNG/HEIC，自动压缩）"
        >
          {convertingImg ? <Loader2 className="h-4 w-4 animate-spin" /> : <Camera className="h-4 w-4" />}
        </button>

        <textarea
          rows={2}
          value={text}
          onChange={(e) => setText(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && !e.shiftKey) {
              e.preventDefault();
              void handleSubmit(e);
            }
          }}
          placeholder={
            useAi
              ? '随手记：今早体重 140.2 / 昨晚两人份晚餐传图 / 骑行10km消耗291卡 / 昨晚1点睡腿有点酸…'
              : '写点标题或备注（如：早餐鸡蛋牛奶、晚上深蹲5组）'
          }
          className="min-h-9 flex-1 resize-none rounded-xl border border-zinc-200 bg-zinc-50/60 px-3 py-2 text-sm text-zinc-900 placeholder:text-zinc-400 focus:border-zinc-400 focus:bg-white focus:outline-none"
        />

        <button
          type="submit"
          disabled={busy}
          className="flex h-9 shrink-0 items-center gap-1.5 rounded-xl bg-zinc-900 px-3.5 text-xs font-medium text-white transition hover:bg-zinc-800 disabled:opacity-50"
        >
          {busy ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Send className="h-3.5 w-3.5" />}
          <span>{useAi ? '记录' : '保存'}</span>
        </button>
      </div>

      {progressText ? (
        <div className="mt-2 flex items-center gap-1.5 rounded-lg bg-zinc-50 px-2.5 py-1.5 text-xs text-zinc-600">
          <Loader2 className="h-3.5 w-3.5 animate-spin text-zinc-500" />
          <span>{progressText}</span>
        </div>
      ) : null}

      {error ? (
        <p className="mt-2 rounded-lg bg-rose-50 px-2.5 py-1.5 text-xs text-rose-700">{error}</p>
      ) : null}
    </form>
  );
}
