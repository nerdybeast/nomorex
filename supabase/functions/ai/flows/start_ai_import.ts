import { type ModelArgument, UserFacingError, z } from 'genkit';
import { retry } from 'genkit/model/middleware';
import type { SupabaseClient } from '@supabase/supabase-js';
import { type Ai, callModel } from '../genkit.ts';
import { requireUserContext } from '../auth.ts';
import { detectFileType, isEncryptedPdf, toBase64 } from '../ai_import/file_check.ts';
import {
  buildPlanPrompt,
  buildUserPrompt,
  catalogLines,
  type ImportType,
  partInstructions,
  PLAN_PROMPT,
  SYSTEM_PROMPT,
} from '../ai_import/prompt.ts';
import { type CatalogExercise, normalizeResult, parseModelJson } from '../ai_import/normalize.ts';
import { buildPrUserPrompt, PR_SYSTEM_PROMPT } from '../ai_import/pr_prompt.ts';
import { normalizePrs } from '../ai_import/prs.ts';
import { estimatePdfTextChars } from '../ai_import/pdf_text.ts';
import { DENSE_TEXT_CHARS, joinParts, MAX_IMPORT_CALLS, parsePlan, planParts } from '../ai_import/parts.ts';

const BUCKET = 'ai-imports';
/** Leaves room to record a clean failure before the 150s wall clock kills the worker. */
const DEADLINE_MS = 120_000;
/** Above about 21,000 the Anthropic SDK refuses non-streaming calls. */
const MAX_OUTPUT_TOKENS = 20_000;
/** Keeps the base64-encoded request, and the worker's 256 MB, within limits. */
const MAX_TOTAL_BYTES = 24_000_000;
/**
 * What one part of a long program aims to fill. Every part is read at once,
 * so each has to finish inside DEADLINE_MS: smaller than the app's 10,000,
 * whose parts may take minutes.
 */
const PART_TOKEN_BUDGET = 6_000;
/** The planning call writes a few numbers. */
const PLAN_MAX_TOKENS = 300;

const START_REFUSALS: Record<string, UserFacingError['status']> = {
  imports_disabled: 'FAILED_PRECONDITION',
  consent_required: 'FAILED_PRECONDITION',
  active_import: 'FAILED_PRECONDITION',
  import_closed: 'FAILED_PRECONDITION',
  daily_limit: 'RESOURCE_EXHAUSTED',
  monthly_limit: 'RESOURCE_EXHAUSTED',
  failure_limit: 'RESOURCE_EXHAUSTED',
  invalid_input: 'INVALID_ARGUMENT',
};

type FailureCode =
  | 'no_workout_found'
  | 'invalid_file'
  | 'unreadable_file'
  | 'timeout'
  | 'model_error'
  | 'invalid_output'
  | 'internal_error';

/** How the job outlives the request. Injectable so tests needn't wait or use EdgeRuntime. */
export interface JobRuntime {
  waitUntil(work: Promise<unknown>): void;
  /** Calls back shortly before the platform kills the worker. Returns an unsubscribe. */
  onWallClock(callback: () => void): () => void;
  deadlineMs: number;
}

function edgeRuntime(): JobRuntime {
  const edge = (globalThis as { EdgeRuntime?: { waitUntil(p: Promise<unknown>): void } }).EdgeRuntime;
  return {
    // Under dev.ts there is no EdgeRuntime, and the process stays alive anyway.
    waitUntil: (work) => edge?.waitUntil(work),
    onWallClock(callback) {
      const listener = (event: Event) => {
        if ((event as CustomEvent).detail?.reason === 'wall_clock') callback();
      };
      addEventListener('beforeunload', listener);
      return () => removeEventListener('beforeunload', listener);
    },
    deadlineMs: DEADLINE_MS,
  };
}

interface Limits {
  max_images: number;
  max_pdf_pages: number;
  max_image_bytes: number;
  max_pdf_bytes: number;
}

class JobFailure extends Error {
  constructor(readonly code: FailureCode, detail: string) {
    super(detail);
  }
}

class DeadlineExceeded extends Error {}

/** A part of one week still ran out, or the parts needed too many calls. */
class CutOff extends Error {}

/** A part's reply wasn't JSON. */
class PartUnreadable extends Error {}

type MediaPart = { media: { url: string; contentType: string } };
type PromptPart = MediaPart | { text: string };

/**
 * The files as prompt parts, with a label before each one when there are
 * several, as Anthropic's vision guide recommends. The label makes the order
 * explicit rather than implied by position, which matters when a week
 * continues onto the next page or file. Images are "Page N:"; PDFs are
 * "File N:", because each is a document with its own pages (often one file
 * per week of a program). An import is all images or all PDFs.
 */
export function labelPages(media: MediaPart[]): PromptPart[] {
  if (media.length < 2) return media;
  return media.flatMap((part, i) => {
    const label = part.media.contentType === 'application/pdf' ? 'File' : 'Page';
    return [{ text: `${label} ${i + 1}:` }, part];
  });
}

const naturalOrder = new Intl.Collator('en', { numeric: true });

/**
 * Reads and verifies every file. Nothing here parses or renders a file beyond
 * its leading bytes, and it all happens before any model call.
 */
async function loadVerifiedFiles(
  supabase: SupabaseClient,
  folder: string,
  limits: Limits,
): Promise<{ media: MediaPart[]; textChars: number }> {
  const storage = supabase.storage.from(BUCKET);
  const { data: listed, error } = await storage.list(folder, { limit: 100 });
  if (error) throw new Error(`listing files failed: ${error.message}`);

  // Sorted so "page10" follows "page2": the order is the page order.
  const objects = (listed ?? [])
    .filter((o) => !o.name.startsWith('.') && o.id !== null)
    .sort((a, b) => naturalOrder.compare(a.name, b.name));
  if (objects.length === 0) throw new JobFailure('unreadable_file', 'no files in the import');
  // Each PDF has at least one page, so the page cap also caps their number.
  // The exact count per type is checked once the files are typed.
  if (objects.length > Math.max(limits.max_images, limits.max_pdf_pages)) {
    throw new JobFailure('invalid_file', 'too many files');
  }

  const remove = async (name: string) => {
    const { error: e } = await storage.remove([`${folder}/${name}`]);
    if (e) console.error('[ai_import] removing a rejected file failed:', e.message);
  };
  const reject = async (name: string, detail: string): Promise<never> => {
    await remove(name);
    throw new JobFailure('invalid_file', detail);
  };

  // Declared sizes come from Storage, so they spare a download but aren't relied on.
  const largestAllowed = Math.max(limits.max_image_bytes, limits.max_pdf_bytes);
  let declaredTotal = 0;
  for (const o of objects) {
    const size = Number(o.metadata?.size ?? 0);
    if (size > largestAllowed) await reject(o.name, 'file over the size limit');
    declaredTotal += size;
  }
  if (declaredTotal > MAX_TOTAL_BYTES) throw new JobFailure('invalid_file', 'files too large in total');

  const media: MediaPart[] = [];
  let pdfs = 0;
  let total = 0;
  let textChars = 0;
  for (const o of objects) {
    const { data: blob, error: e } = await storage.download(`${folder}/${o.name}`);
    if (e || !blob) throw new Error(`download failed: ${e?.message}`);
    const bytes = new Uint8Array(await blob.arrayBuffer());

    const type = detectFileType(bytes);
    if (type === null) await reject(o.name, 'contents are not an accepted file type');
    const limit = type === 'application/pdf' ? limits.max_pdf_bytes : limits.max_image_bytes;
    if (bytes.byteLength > limit) await reject(o.name, 'file over the size limit');
    total += bytes.byteLength;
    if (total > MAX_TOTAL_BYTES) throw new JobFailure('invalid_file', 'files too large in total');

    if (type === 'application/pdf') {
      pdfs += 1;
      if (isEncryptedPdf(bytes)) throw new JobFailure('unreadable_file', 'password-protected PDF');
      textChars += (await estimatePdfTextChars(bytes)) ?? 0;
    }
    media.push({ media: { url: `data:${type};base64,${toBase64(bytes)}`, contentType: type! } });
  }

  const images = media.length - pdfs;
  if (pdfs > 0 && images > 0) throw new JobFailure('invalid_file', "images and PDFs can't be mixed");
  if (pdfs > limits.max_pdf_pages || images > limits.max_images) {
    throw new JobFailure('invalid_file', 'too many files');
  }
  return { media, textChars };
}

async function loadCatalog(supabase: SupabaseClient, uid: string): Promise<CatalogExercise[]> {
  // The same filter as the app. RLS alone also shows exercises from other
  // users' public workouts, which aren't part of this user's catalog.
  const { data, error } = await supabase
    .from('exercises')
    .select('id, name, aliases, is_predefined, retired_at, created_at')
    .or(`is_predefined.eq.true,user_id.eq.${uid}`)
    .order('name');
  if (error) throw new Error(`reading the exercise catalog failed: ${error.message}`);
  return data ?? [];
}

/** What the user can say the files are. PRs have their own prompt and result. */
type RequestedType = ImportType | 'prs';

interface JobInput {
  jobId: string;
  importId: string;
  requestedType?: RequestedType;
  uid: string;
  supabase: SupabaseClient;
  ai: Ai;
  model: ModelArgument;
  runtime: JobRuntime;
}

async function runJob(
  { jobId, importId, requestedType: requested, uid, supabase, ai, model, runtime }: JobInput,
) {
  const forPrs = requested === 'prs';
  const requestedType = requested === 'prs' ? undefined : requested;
  let finished = false;
  const finish = async (params: Record<string, unknown>) => {
    if (finished) return;
    finished = true;
    const { error } = await supabase.rpc('ai_import_finish', { p_job_id: jobId, ...params });
    if (error) console.error('[ai_import] recording the outcome failed:', error.message);
  };
  const fail = (code: FailureCode) => finish({ p_failure_code: code });

  const stopListening = runtime.onWallClock(() => runtime.waitUntil(fail('timeout')));
  const controller = new AbortController();
  let onDeadline = () => {};
  const deadline = new Promise<never>((_, reject) => {
    onDeadline = () => reject(new DeadlineExceeded());
  });
  deadline.catch(() => {}); // Handled by the race below, or irrelevant if the job already ended.
  const timer = setTimeout(() => {
    controller.abort();
    onDeadline();
  }, runtime.deadlineMs);
  const beforeDeadline = <T>(work: Promise<T>) => Promise.race([work, deadline]);

  // Every model call adds to these, so a failure after some calls still
  // records what they used.
  let calls = 0;
  let inputTokens: number | null = null;
  let outputTokens: number | null = null;
  const usage = () => ({
    p_input_tokens: inputTokens,
    p_output_tokens: outputTokens,
    p_model: (model as { name?: string }).name ?? null,
  });

  try {
    const { data: limits, error } = await beforeDeadline(
      Promise.resolve(supabase.from('ai_import_limits').select('*').single()),
    );
    if (error || !limits) throw new Error(`reading limits failed: ${error?.message}`);

    const { media, textChars } = await beforeDeadline(
      loadVerifiedFiles(supabase, `${uid}/${importId}`, limits as Limits),
    );
    const catalog = await beforeDeadline(loadCatalog(supabase, uid));
    const files = labelPages(media);
    const userPrompt = buildUserPrompt(catalogLines(catalog), requestedType);

    const generate = async (system: string, text: string, maxOutputTokens = MAX_OUTPUT_TOKENS) => {
      calls += 1;
      const response = await callModel(() =>
        ai.generate({
          model,
          system,
          prompt: [...files, { text }],
          config: { maxOutputTokens },
          abortSignal: controller.signal,
          // Capped so retries can't outlast the deadline.
          use: [retry({ maxRetries: 2, maxDelayMs: 4000 })],
        })
      );
      if (response.usage?.inputTokens != null) inputTokens = (inputTokens ?? 0) + response.usage.inputTokens;
      if (response.usage?.outputTokens != null) {
        outputTokens = (outputTokens ?? 0) + response.usage.outputTokens;
      }
      return response;
    };

    /** Weeks first to last, or both halves when it runs out; the replies in week order. */
    const readWeeks = async (first: number, last: number): Promise<Record<string, unknown>[]> => {
      if (calls >= MAX_IMPORT_CALLS) throw new CutOff();
      const response = await generate(SYSTEM_PROMPT, `${userPrompt}\n\n${partInstructions(first, last)}`);
      if (response.finishReason === 'length') {
        if (first === last) throw new CutOff();
        const middle = Math.floor((first + last) / 2);
        const halves = await Promise.all([readWeeks(first, middle), readWeeks(middle + 1, last)]);
        return halves.flat();
      }
      const json = parseModelJson(response.text);
      if (typeof json !== 'object' || json === null || Array.isArray(json)) throw new PartUnreadable();
      return [json as Record<string, unknown>];
    };

    /**
     * A long program is read in parts when its PDFs' text is too dense for one
     * reply: a planning call counts its weeks, then every part is read at
     * once, since they must all finish inside the deadline. Photos and a plan
     * that isn't a program in weeks are read in one reply as before.
     */
    const readInParts = async (): Promise<unknown | null> => {
      const planReply = await generate(PLAN_PROMPT, buildPlanPrompt(requestedType), PLAN_MAX_TOKENS);
      const plan = planReply.finishReason === 'length' ? null : parsePlan(parseModelJson(planReply.text));
      if (!plan || plan.weeks < 2) return null;
      const parts = planParts(plan, PART_TOKEN_BUDGET);
      if (calls + parts.length > MAX_IMPORT_CALLS) throw new CutOff();
      const replies = await Promise.all(parts.map((p) => readWeeks(p.first, p.last)));
      return joinParts(replies.flat());
    };

    // PRs are a list, not weeks, so there's nothing to read in parts by.
    const dense = !forPrs && requestedType !== 'workout' && textChars > DENSE_TEXT_CHARS;
    let raw = dense ? await beforeDeadline(readInParts()) : null;
    if (raw === null) {
      const response = await beforeDeadline(
        forPrs
          ? generate(PR_SYSTEM_PROMPT, buildPrUserPrompt(catalogLines(catalog)))
          : generate(SYSTEM_PROMPT, userPrompt),
      );
      // Cut off by the output cap: too much content for one import.
      if (response.finishReason === 'length') {
        await finish({ p_failure_code: 'timeout', ...usage() });
        return;
      }
      raw = parseModelJson(response.text);
    }

    const outcome = forPrs ? normalizePrs(raw, catalog) : normalizeResult(raw, catalog, requestedType);
    if (outcome.kind === 'ok') {
      await finish({ p_detected_type: outcome.detectedType, p_result: outcome.result, ...usage() });
    } else {
      await finish({
        p_failure_code: outcome.kind === 'no_workout_found' ? 'no_workout_found' : 'invalid_output',
        ...usage(),
      });
    }
  } catch (e) {
    if (e instanceof DeadlineExceeded) {
      await fail('timeout');
    } else if (e instanceof CutOff) {
      // Even a week at a time is too much, or it took too many calls.
      await finish({ p_failure_code: 'timeout', ...usage() });
    } else if (e instanceof PartUnreadable) {
      await finish({ p_failure_code: 'invalid_output', ...usage() });
    } else if (e instanceof JobFailure) {
      console.warn(`[ai_import] job ${jobId} refused: ${e.message}`);
      await fail(e.code);
    } else if (e instanceof UserFacingError) {
      // callModel has already logged the provider's error.
      await fail('model_error');
    } else {
      console.error('[ai_import] job failed:', e);
      await fail('internal_error');
    }
  } finally {
    clearTimeout(timer);
    stopListening();
  }
}

/**
 * `startAiImport`: claims an import job for files already uploaded to
 * `{uid}/{importId}/`, returns its ID, and finishes the AI work in the
 * background. The app learns the outcome from the job row.
 *
 * The job keeps the caller's JWT, so all of its access stays under their RLS.
 * It has no tools, and writes only to its own job through `ai_import_finish`.
 */
export function defineStartAiImport(ai: Ai, model: ModelArgument, runtime: JobRuntime = edgeRuntime()) {
  return ai.defineFlow(
    {
      name: 'startAiImport',
      inputSchema: z.object({
        importId: z.string().uuid(),
        requestedType: z.enum(['workout', 'program', 'prs']).optional(),
        // What the import list calls the run until it has a title: file names
        // only, never their contents. ai_import_start checks it again.
        source: z.object({
          kind: z.enum(['images', 'pdfs']),
          count: z.number().int().min(1).max(100),
          names: z.array(z.string().max(120)).max(20).optional(),
        }).optional(),
      }),
      outputSchema: z.object({ jobId: z.string() }),
    },
    async ({ importId, requestedType, source }, { context }) => {
      const { auth, supabase } = requireUserContext(context);

      const { data: jobId, error } = await supabase.rpc('ai_import_start', {
        p_import_id: importId,
        p_requested_type: requestedType ?? null,
        p_source: source ?? null,
      });
      if (error) {
        const reason = error.message.match(/^([a-z_]+):/)?.[1];
        const status = reason ? START_REFUSALS[reason] : undefined;
        if (reason && status) throw new UserFacingError(status, reason);
        console.error('[ai_import] start failed:', error.message);
        throw new UserFacingError('UNAVAILABLE', 'Imports are unavailable right now. Try again in a moment.');
      }

      runtime.waitUntil(
        runJob({ jobId, importId, requestedType, uid: auth.uid, supabase, ai, model, runtime }),
      );
      return { jobId };
    },
  );
}
