import { assertEquals } from 'jsr:@std/assert@1';
import cases from './prs_cases.json' with { type: 'json' };
import { normalizePrs } from './prs.ts';

const CATALOG = [{ id: 'squat', name: 'Back Squat' }, { id: 'front', name: 'Front Squat' }];

interface Case {
  name: string;
  raw: unknown;
  prs?: unknown;
  notImported?: unknown;
  flags?: unknown;
  dates?: unknown;
  kind?: 'none' | 'invalid';
}

// The same cases as packages/import_pipeline/test/normalize_prs_test.dart.
for (const c of cases as Case[]) {
  Deno.test(`PRs: ${c.name}`, () => {
    const out = normalizePrs(c.raw, CATALOG);
    if (c.kind) return assertEquals(out.kind, c.kind === 'none' ? 'no_workout_found' : 'invalid');
    if (out.kind !== 'ok') throw new Error(`expected a result, got ${out.kind}`);
    const { result } = out;
    assertEquals([result.type, result.prCount], ['prs', result.prs.length]);
    if (c.prs) assertEquals(result.prs as unknown, c.prs);
    if (c.notImported) assertEquals(result.notImported as unknown, c.notImported);
    if (c.flags) assertEquals(result.flags as unknown, c.flags);
    if (c.dates) {
      assertEquals(result.prs.map((p) => [p.date ?? null, p.dateApproximate ?? false]) as unknown, c.dates);
    }
  });
}
