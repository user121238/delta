export type EntryKind = 'meal' | 'workout' | 'weight' | 'note';
export type EntryStatus = 'draft' | 'confirmed';

export interface MealItem {
  name: string;
  amount?: string;
  kcal: number;
}

export interface EntryPayload {
  // meal
  meal_type?: string;
  kcal?: number;
  protein_g?: number;
  carbs_g?: number;
  fat_g?: number;
  is_high_sodium?: boolean;
  is_halved?: boolean;
  items?: MealItem[];
  // workout
  workout_type?: string;
  title?: string;
  duration_min?: number;
  distance_km?: number;
  avg_hr?: number;
  elevation_m?: number;
  active_kcal?: number;
  sets?: Array<{ move: string; sets: number; reps: number | string }>;
  // weight
  jin?: number;
  kg?: number;
  // note
  tags?: string[];
  sleep_hours?: number;
  bedtime?: string;
  [key: string]: unknown;
}

export interface EntryDto {
  id: number;
  occurredDate: string;
  occurredAt: string;
  kind: EntryKind;
  rawText: string;
  mediaUrls: string[];
  summary: string;
  payload: EntryPayload;
  aiComment: string;
  status: EntryStatus;
  createdAt: string;
}

export interface CreateLogResponse {
  reply: string;
  entries: EntryDto[];
  aiUsed: boolean;
  warning?: string | null;
}

export interface DailySummaryDto {
  date: string;
  intakeKcal: number;
  proteinG: number;
  carbsG: number;
  fatG: number;
  workoutKcal: number;
  budgetKcal: number;
  remainingKcal: number;
  weightJin: number | null;
  movingAvg7Jin: number | null;
  hasHighSodium: boolean;
  draftCount: number;
}

export interface WeightPointDto {
  date: string;
  weightJin: number;
  movingAvg7Jin: number | null;
  note: string | null;
}

export interface CalorieDayDto {
  date: string;
  intakeKcal: number;
  workoutKcal: number;
  budgetKcal: number;
}

export interface TrendsResponse {
  today: DailySummaryDto;
  weightPoints: WeightPointDto[];
  calorieDays: CalorieDayDto[];
}

export interface ChatMessageDto {
  id: number;
  role: 'user' | 'assistant';
  content: string;
  mediaUrls: string[];
  linkedEntryIds: number[];
  createdAt: string;
}

export interface ChatReplyResponse {
  userMessage: ChatMessageDto;
  assistantMessage: ChatMessageDto;
  createdEntries: EntryDto[];
}

export interface UserProfileDto {
  gender: string;
  age: number;
  heightCm: number;
  bmrKcal: number;
  sedentaryTdeeKcal: number;
  targetWeightJin: number;
  dailyCalorieBudget: number;
  preferences: string;
}

export interface AuthStatusResponse {
  pinRequired: boolean;
  authenticated: boolean;
}

export interface AiConfigView {
  baseUrl: string;
  apiKeyMasked: string;
  hasApiKey: boolean;
  model: string;
  visionBaseUrl: string;
  visionApiKeyMasked: string;
  hasVisionApiKey: boolean;
  visionModel: string;
  primarySource?: 'database' | 'env' | 'none';
  visionSource?: 'database' | 'env' | 'same_as_primary' | 'none';
  hasDbOverride?: boolean;
  savedKeysMasked?: Record<string, string>;
}

export interface SettingsViewResponse {
  profile: UserProfileDto;
  ai: AiConfigView;
}

export interface ImportResultResponse {
  mode: 'merge' | 'replace' | string;
  importedEntries: number;
  importedTrash: number;
  importedMessages: number;
  importedMediaFiles: number;
  skippedDuplicates: number;
  profileRestored: boolean;
  preImportBackupFile?: string | null;
}
