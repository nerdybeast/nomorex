import {
  asArray,
  asObject,
  asObjects,
  asText,
  Catalog,
  type CatalogExercise,
  type ExerciseMatch,
  isPresent,
  normalizeExerciseName,
  normalizeUnit,
  parseValue,
} from './normalize.ts';

/**
 * Checks what the model found in a PR import (#251). In step with
 * `normalize_prs.dart` in `packages/import_pipeline`: both run the cases in
 * prs_cases.json.
 */
export interface ImportPr {
  name: string;
  match: ExerciseMatch | null;
  weight: number;
  unit?: 'kg' | 'lb';
  reps: number;
  /** ISO day. */
  date?: string;
  /** The date as printed. */
  dateText?: string;
  /** `date` was filled in from a month or a year. */
  dateApproximate?: true;
  /** A numeric date that reads two ways, for the user to settle once for the whole file. */
  dateOptions?: { mdy: string; dmy: string };
  note?: string;
  text?: string;
}

export interface PrImportResult {
  schemaVersion: 4;
  type: 'prs';
  prCount: number;
  prs: ImportPr[];
  notImported: { text: string; reason: string }[];
  flags: { handwritten: boolean; needsUnit: boolean; needsDateOrder: boolean; uncertainExercises: boolean };
}

export type NormalizePrsOutcome =
  | { kind: 'ok'; result: PrImportResult; detectedType: 'prs' }
  | { kind: 'no_workout_found' }
  | { kind: 'invalid' };

const REASONS = ['estimated', 'goal', 'percentage', 'no_weight', 'unreadable', 'other'];

const ISO_DATE = /(?<!\d)(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)/;
const NUMERIC_DATE = /(?<!\d)(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?!\d)/;
const MONTH_YEAR = /^(\d{1,2})[-/.](\d{4})$/;
const DAY_MONTH = /^\d{1,2}[-/.]\d{1,2}$/;
const MODEL_DATE = /^(\d{4})(?:-(\d{1,2})(?:-(\d{1,2}))?)?$/;

/** The day as "2024-03-04", or undefined when there's no such day or the year can't be a PR's. */
function isoDay(year: number, month: number, day: number): string | undefined {
  if (year < 1950 || year > 2100) return undefined;
  const d = new Date(Date.UTC(year, month - 1, day));
  if (d.getUTCFullYear() !== year || d.getUTCMonth() !== month - 1 || d.getUTCDate() !== day) {
    return undefined;
  }
  return `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

interface PrDate {
  date?: string;
  approximate?: boolean;
  /** Both are set when the numbers read as two different days. */
  mdy?: string;
  dmy?: string;
}

/** Reads a date from the printed text, or else from the model's date. */
function parsePrDate(text: string | undefined, date: string | undefined): PrDate {
  if (text !== undefined) {
    const iso = text.match(ISO_DATE);
    if (iso) return { date: isoDay(Number(iso[1]), Number(iso[2]), Number(iso[3])) };
    const numeric = text.match(NUMERIC_DATE);
    if (numeric) {
      const [a, b, y] = [Number(numeric[1]), Number(numeric[2]), Number(numeric[3])];
      const year = numeric[3].length === 4 ? y : (y < 70 ? 2000 + y : 1900 + y);
      return { mdy: isoDay(year, a, b), dmy: isoDay(year, b, a) };
    }
    const monthYear = text.match(MONTH_YEAR);
    if (monthYear) return { date: isoDay(Number(monthYear[2]), Number(monthYear[1]), 1), approximate: true };
    // No year printed, so any year the model gives is a guess.
    if (DAY_MONTH.test(text)) return {};
  }
  const m = date?.match(MODEL_DATE);
  if (!m) return {};
  return {
    date: isoDay(Number(m[1]), Number(m[2] ?? 1), Number(m[3] ?? 1)),
    approximate: m[3] === undefined,
  };
}

export function normalizePrs(rawResult: unknown, catalogExercises: CatalogExercise[]): NormalizePrsOutcome {
  const raw = asObject(rawResult);
  if (!raw) return { kind: 'invalid' };
  const catalog = new Catalog(catalogExercises);
  const found: { pr: ImportPr; date: PrDate }[] = [];
  const notImported: { text: string; reason: string }[] = [];
  const seen = new Set<string>();

  for (const item of asObjects(raw.prs)) {
    const name = asText(item.name);
    const text = asText(item.text);
    const weight = parseValue(item.weight);
    const reps = parseValue(item.reps);
    const weightRead = weight.high === undefined && weight.low !== undefined && weight.low >= 0.25 &&
      weight.low <= 2000;
    const repsRead = !isPresent(item.reps) ||
      (reps.high === undefined && Number.isInteger(reps.low) && reps.low! >= 1 && reps.low! <= 100);
    if (name === undefined || !weightRead || !repsRead) {
      const shown = text ?? [name, asText(item.weight), asText(item.reps)].filter(Boolean).join(' ');
      if (shown) {
        const noWeight = name !== undefined && !isPresent(item.weight);
        notImported.push({ text: shown, reason: noWeight ? 'no_weight' : 'unreadable' });
      }
      continue;
    }
    const unit = normalizeUnit(item.unit);
    const count = reps.low ?? 1;
    const dateText = asText(item.dateText);
    const date = parsePrDate(dateText, asText(item.date));
    const note = asText(item.note);
    // The same PR on two overlapping photos is one PR.
    const key = [
      normalizeExerciseName(name),
      weight.low,
      unit,
      count,
      date.date,
      date.mdy,
      date.dmy,
      dateText,
    ].join('|');
    if (seen.has(key)) continue;
    seen.add(key);
    found.push({
      date,
      pr: {
        name,
        match: catalog.match(name, item.match, item.confidence),
        weight: weight.low!,
        ...(unit ? { unit } : {}),
        reps: count,
        ...(dateText ? { dateText } : {}),
        ...(note ? { note } : {}),
        ...(text ? { text } : {}),
      },
    });
  }
  for (const item of asArray(raw.notImported)) {
    const obj = asObject(item);
    const text = asText(obj ? obj.text : item);
    if (!text) continue;
    const reason = asText(obj?.reason);
    notImported.push({ text, reason: reason && REASONS.includes(reason) ? reason : 'other' });
  }
  if (found.length === 0) return { kind: 'no_workout_found' };

  // One date that reads only one way ("3/25/24") settles the others.
  const monthFirst = found.some(({ date: d }) => d.mdy && !d.dmy);
  const dayFirst = found.some(({ date: d }) => d.dmy && !d.mdy);
  let needsDateOrder = false;
  for (const { pr, date: d } of found) {
    const both = d.mdy && d.dmy && d.mdy !== d.dmy;
    if (both && monthFirst === dayFirst) {
      needsDateOrder = true;
      pr.dateOptions = { mdy: d.mdy!, dmy: d.dmy! };
      continue;
    }
    const day = d.date ?? (both ? (monthFirst ? d.mdy : d.dmy) : d.mdy ?? d.dmy);
    if (!day) continue;
    pr.date = day;
    if (d.approximate) pr.dateApproximate = true;
  }

  const prs = found.map((f) => f.pr);
  return {
    kind: 'ok',
    detectedType: 'prs',
    result: {
      schemaVersion: 4,
      type: 'prs',
      prCount: prs.length,
      prs,
      notImported,
      flags: {
        handwritten: raw.handwritten === true,
        needsUnit: prs.some((p) => !p.unit),
        needsDateOrder,
        uncertainExercises: prs.some((p) => p.match === null || p.match.confidence === 'low'),
      },
    },
  };
}
