import type {
  ChatMessageDto,
  ChatReplyResponse,
  CreateLogResponse,
  EntryDto,
  EntryKind,
  EntryPayload,
  EntryStatus,
  SettingsViewResponse,
  TrendsResponse,
  UserProfileDto,
} from './types';

async function request<T>(url: string, init?: RequestInit): Promise<T> {
  const res = await fetch(url, {
    headers: {
      'Content-Type': 'application/json',
      ...(init?.headers ?? {}),
    },
    ...init,
  });

  if (!res.ok) {
    let msg = `请求失败 (${res.status})`;
    try {
      const data = (await res.json()) as { error?: string };
      if (data?.error) msg = data.error;
    } catch {
      // ignore non-json error
    }
    throw new Error(msg);
  }
  return (await res.json()) as T;
}

export const api = {
  getEntries(kind?: string): Promise<EntryDto[]> {
    const params = new URLSearchParams();
    if (kind && kind !== 'all') params.set('kind', kind);
    const qs = params.toString();
    return request<EntryDto[]>(`/api/entries${qs ? `?${qs}` : ''}`);
  },

  createLog(body: {
    rawText?: string;
    occurredDate?: string;
    mediaDataUrls?: string[];
    useAi: boolean;
    manualKind?: EntryKind;
    manualSummary?: string;
    manualPayload?: EntryPayload;
  }): Promise<CreateLogResponse> {
    return request<CreateLogResponse>('/api/logs', {
      method: 'POST',
      body: JSON.stringify(body),
    });
  },

  updateEntry(
    id: number,
    body: {
      occurredDate?: string;
      kind?: EntryKind;
      rawText?: string;
      summary?: string;
      payload?: EntryPayload;
      status?: EntryStatus;
    }
  ): Promise<EntryDto> {
    return request<EntryDto>(`/api/entries/${id}`, {
      method: 'PATCH',
      body: JSON.stringify(body),
    });
  },

  toggleHalveMeal(id: number): Promise<EntryDto> {
    return request<EntryDto>(`/api/entries/${id}/halve`, { method: 'POST' });
  },

  recalculateEntry(id: number, body?: { hint?: string; rawText?: string }): Promise<EntryDto> {
    return request<EntryDto>(`/api/entries/${id}/recalculate`, {
      method: 'POST',
      body: JSON.stringify(body ?? {}),
    });
  },

  deleteEntry(id: number): Promise<{ ok: boolean }> {
    return request<{ ok: boolean }>(`/api/entries/${id}`, { method: 'DELETE' });
  },

  getTrash(): Promise<EntryDto[]> {
    return request<EntryDto[]>('/api/entries/trash');
  },

  restoreEntry(id: number): Promise<EntryDto> {
    return request<EntryDto>(`/api/entries/${id}/restore`, { method: 'POST' });
  },

  purgeEntry(id: number): Promise<{ ok: boolean }> {
    return request<{ ok: boolean }>(`/api/entries/${id}/permanent`, { method: 'DELETE' });
  },

  getTrends(days = 30): Promise<TrendsResponse> {
    return request<TrendsResponse>(`/api/trends?days=${days}`);
  },

  getChat(): Promise<ChatMessageDto[]> {
    return request<ChatMessageDto[]>('/api/chat');
  },

  sendChat(message: string, mediaDataUrls: string[]): Promise<ChatReplyResponse> {
    return request<ChatReplyResponse>('/api/chat', {
      method: 'POST',
      body: JSON.stringify({ message, mediaDataUrls }),
    });
  },

  clearChat(): Promise<{ ok: boolean }> {
    return request<{ ok: boolean }>('/api/chat', { method: 'DELETE' });
  },

  getSettings(): Promise<SettingsViewResponse> {
    return request<SettingsViewResponse>('/api/settings');
  },

  updateSettings(body: {
    profile?: UserProfileDto;
    ai?: {
      baseUrl?: string;
      apiKey?: string;
      model?: string;
      visionBaseUrl?: string;
      visionApiKey?: string;
      visionModel?: string;
    };
  }): Promise<SettingsViewResponse> {
    return request<SettingsViewResponse>('/api/settings', {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  },
};

export const MAX_UPLOAD_IMAGES = 9;

export function formatUnknownError(err: unknown, fallback: string): string {
  if (err instanceof Error && err.message) return err.message;
  if (typeof err === 'string' && err.trim()) return err;
  if (err && typeof err === 'object') {
    const obj = err as Record<string, unknown>;
    if (typeof obj.message === 'string' && obj.message) return obj.message;
    try {
      return JSON.stringify(obj);
    } catch {
      // ignore
    }
  }
  return fallback;
}

function isHeicByMeta(file: File): boolean {
  const mime = file.type.toLowerCase();
  if (mime === 'image/heic' || mime === 'image/heif') return true;
  return /\.(heic|heif)$/i.test(file.name);
}

function loadImageFromBlob(blob: Blob): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const objectUrl = URL.createObjectURL(blob);
    const img = new Image();
    img.onload = () => {
      URL.revokeObjectURL(objectUrl);
      resolve(img);
    };
    img.onerror = () => {
      URL.revokeObjectURL(objectUrl);
      reject(new Error('解码图片失败'));
    };
    img.src = objectUrl;
  });
}

export async function compressImageToDataUrl(
  file: File,
  maxDim = 1024,
  quality = 0.8
): Promise<string> {
  let img: HTMLImageElement;
  try {
    img = await loadImageFromBlob(file);
  } catch (err) {
    const { isHeic, heicTo } = await import('heic-to');
    const detectedHeic = isHeicByMeta(file) || (await isHeic(file).catch(() => false));
    if (!detectedHeic) {
      throw new Error(formatUnknownError(err, '解码图片失败'));
    }
    try {
      const jpegBlob = await heicTo({
        blob: file,
        type: 'image/jpeg',
        quality: 0.9,
      });
      img = await loadImageFromBlob(jpegBlob);
    } catch (heicErr) {
      throw new Error(`HEIC 解码失败: ${formatUnknownError(heicErr, '不支持的 HEIC 格式')}`);
    }
  }

  let { width, height } = img;
  if (width > maxDim || height > maxDim) {
    if (width >= height) {
      height = Math.round((height * maxDim) / width);
      width = maxDim;
    } else {
      width = Math.round((width * maxDim) / height);
      height = maxDim;
    }
  }

  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext('2d');
  if (!ctx) {
    throw new Error('浏览器不支持 Canvas 图片压缩');
  }
  ctx.drawImage(img, 0, 0, width, height);
  return canvas.toDataURL('image/jpeg', quality);
}

export function localTodayIso(): string {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function localOffsetDateIso(deltaDays: number): string {
  const d = new Date();
  d.setDate(d.getDate() + deltaDays);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function formatDayHeading(dateStr: string): string {
  const today = localTodayIso();
  const yesterday = localOffsetDateIso(-1);
  if (dateStr === today) return `今天 · ${dateStr}`;
  if (dateStr === yesterday) return `昨天 · ${dateStr}`;
  const d = new Date(`${dateStr}T12:00:00`);
  const weekdays = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
  const wd = Number.isNaN(d.getTime()) ? '' : ` ${weekdays[d.getDay()]}`;
  return `${dateStr}${wd}`;
}

export function formatDayPill(dateStr: string): string {
  if (dateStr === localTodayIso()) return '今天';
  if (dateStr === localOffsetDateIso(-1)) return '昨天';
  return dateStr.slice(5);
}
