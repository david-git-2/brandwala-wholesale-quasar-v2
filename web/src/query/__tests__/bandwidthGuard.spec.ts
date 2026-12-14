import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { hitKey, hitsFromSource, scanBandwidthHits } from '../bandwidthGuard';

const webRoot = path.resolve(import.meta.dirname, '../../..');
const baselinePath = path.resolve(import.meta.dirname, '../bandwidthGuard.baseline.json');

describe('bandwidthGuard fixtures', () => {
  it('allows refetchType none and a bandwidth-ok comment on the line above', () => {
    const allowedNone = hitsFromSource(
      'a.ts',
      `queryClient.invalidateQueries({ queryKey: billsQueryKeys.root, refetchType: 'none' });`,
    );
    const allowedComment = hitsFromSource(
      'b.ts',
      `// bandwidth-ok: user refresh\nqueryClient.invalidateQueries({ queryKey: ['tasks'] });`,
    );
    const nestedNone = hitsFromSource(
      'c.ts',
      `queryClient.invalidateQueries({
        queryKey: ['list'],
        predicate: () => queryClient.invalidateQueries({ queryKey: ['x'], refetchType: 'none' }),
      });`,
    );

    expect(allowedNone).toEqual([]);
    expect(allowedComment).toEqual([]);
    expect(nestedNone.map(hitKey)).toEqual([
      'c.ts#0 invalidateQueries({ queryKey: [\'list\'], predicate: () => queryClient.invalidateQueries({ queryKey: [\'x\'], refetchType: \'none\' }), })',
    ]);
  });

  it('flags a refetch that omits refetchType none', () => {
    const hits = hitsFromSource(
      'src/tasks.ts',
      `void queryClient.invalidateQueries({ queryKey: ['tasks'] });
queryClient.invalidateQueries({ queryKey: ['tasks'] });
queryClient.refetchQueries({
  queryKey: ['open'],
});`,
    );
    const vueHits = hitsFromSource(
      'src/Page.vue',
      `<template><div @click="invalidateQueries({ queryKey: ['x'] })" /></template>
<script setup lang="ts">
queryClient.invalidateQueries({ queryKey: ['from-script'] });
</script>`,
    );

    expect(hits.map(hitKey)).toEqual([
      "src/tasks.ts#0 invalidateQueries({ queryKey: ['tasks'] })",
      "src/tasks.ts#1 invalidateQueries({ queryKey: ['tasks'] })",
      "src/tasks.ts#0 refetchQueries({ queryKey: ['open'], })",
    ]);
    expect(vueHits.map(hitKey)).toEqual([
      "src/Page.vue#0 invalidateQueries({ queryKey: ['from-script'] })",
    ]);
  });
});

type BandwidthBaseline = {
  reviews: Array<{ commons_module_id: number; area: string; hits: number; files: string[] }>;
  hits: string[];
};

describe('bandwidthGuard baseline', () => {
  it('matches the frozen refetch hits under web/src', () => {
    const actual = scanBandwidthHits(webRoot).map(hitKey).sort();
    const baseline = JSON.parse(fs.readFileSync(baselinePath, 'utf8')) as BandwidthBaseline;
    const expected = [...baseline.hits].sort();
    const actualSet = new Set(actual);
    const expectedSet = new Set(expected);
    const onlyScan = actual.filter((key) => !expectedSet.has(key));
    const onlyBase = expected.filter((key) => !actualSet.has(key));
    expect(
      { onlyScan, onlyBase },
      ['bandwidth guard baseline mismatch', 'only in scan:', ...onlyScan, 'only in baseline:', ...onlyBase].join('\n'),
    ).toEqual({ onlyScan: [], onlyBase: [] });
  });

  it('lists each review area once and counts every frozen refetch', () => {
    const baseline = JSON.parse(fs.readFileSync(baselinePath, 'utf8')) as BandwidthBaseline;
    const fileCounts = new Map<string, number>();
    for (const key of baseline.hits) {
      const file = key.split('#')[0] ?? key;
      fileCounts.set(file, (fileCounts.get(file) ?? 0) + 1);
    }
    const seen = new Set<string>();
    let total = 0;
    for (const review of baseline.reviews) {
      let count = 0;
      for (const file of review.files) {
        expect(seen.has(file), file).toBe(false);
        seen.add(file);
        count += fileCounts.get(file) ?? 0;
      }
      expect(review.hits).toBe(count);
      total += count;
    }
    expect(total).toBe(baseline.hits.length);
    expect([...seen].sort()).toEqual([...fileCounts.keys()].sort());
  });
});
