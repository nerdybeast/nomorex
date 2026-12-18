/**
 * Reading a program too long for one reply in parts: what the planning call
 * said, how many weeks go in each part, and how the parts' replies join into
 * one reply for normalizeResult. The app's own-key path does the same in
 * `packages/import_pipeline` (`run_import.dart`); keep the two alike.
 */

/** PDF text past this many characters is read in parts. `kDenseImportTextChars` in the app. */
export const DENSE_TEXT_CHARS = 8000;

/** Roughly what one exercise line costs in reply tokens. Only sizes the parts. */
export const TOKENS_PER_EXERCISE = 60;

/** The most model calls one import makes, the plan included. `kMaxImportCalls` in the app. */
export const MAX_IMPORT_CALLS = 12;

export interface ImportPlan {
  weeks: number;
  exercises: number | null;
}

/**
 * The planning call's reply, or null when it can't be used: not JSON, not a
 * program, or a week count that makes no sense.
 */
export function parsePlan(json: unknown): ImportPlan | null {
  if (typeof json !== 'object' || json === null || Array.isArray(json)) return null;
  const { type, weeks, exercises } = json as Record<string, unknown>;
  if (type === 'none' || type === 'workout') return null;
  if (typeof weeks !== 'number' || !Number.isFinite(weeks) || weeks < 1 || weeks > 104) return null;
  return {
    weeks: Math.round(weeks),
    exercises: typeof exercises === 'number' && exercises > 0 ? Math.round(exercises) : null,
  };
}

/** The runs of weeks to read, each sized to about [tokenBudget] reply tokens. */
export function planParts(plan: ImportPlan, tokenBudget: number): { first: number; last: number }[] {
  const perWeek = plan.exercises === null ? null : (plan.exercises / plan.weeks) * TOKENS_PER_EXERCISE;
  const size = perWeek === null || perWeek <= 0
    ? 4
    : Math.min(Math.max(Math.floor(tokenBudget / perWeek), 1), plan.weeks);
  const parts = [];
  for (let first = 1; first <= plan.weeks; first += size) {
    parts.push({ first, last: Math.min(first + size - 1, plan.weeks) });
  }
  return parts;
}

type Json = Record<string, unknown>;

const list = (v: unknown): unknown[] => Array.isArray(v) ? v : [];

/**
 * The parts' replies, in week order, as one reply: the first part's title
 * and description, every part's weeks and unstructured content in order, and
 * handwritten when any part saw handwriting. `joinImportParts` in the app.
 */
export function joinParts(parts: Json[]): Json {
  if (parts.length === 0) return { type: 'program', weeks: [] };
  const first = parts[0];
  const joined: Json = { type: 'program' };
  for (const key of ['title', 'description', 'descriptionGenerated']) {
    if (first[key] !== undefined && first[key] !== null) joined[key] = first[key];
  }
  if (parts.some((p) => p.handwritten === true)) joined.handwritten = true;
  joined.weeks = parts.flatMap((p) => list(p.weeks));
  joined.unstructured = parts.flatMap((p) => list(p.unstructured));
  return joined;
}
