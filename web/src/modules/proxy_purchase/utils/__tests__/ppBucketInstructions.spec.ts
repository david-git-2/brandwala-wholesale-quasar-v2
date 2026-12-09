import { describe, expect, it } from 'vitest';
import {
  PP_BUCKET_INSTRUCTION_GENERAL,
  PP_REQUEST_OTHER_HOST,
  distinctHostsFromLines,
  groupPpRequestLinesByStore,
  mergeBucketInstructionEntry,
  parsePpBucketInstructions,
  ppBucketInstructionsForLine,
} from '../ppBucketInstructions';
import { makeOrderLine } from './fixtures';

describe('ppBucketInstructions', () => {
  it('parses and normalizes store keys and descriptions, dropping blank entries', () => {
    const parsed = parsePpBucketInstructions([
      { store: '  ZARA.COM ', description: '  Use gift receipt  ' },
      { store: '', description: 'Missing store' },
      { store: 'asos.com', description: '   ' },
      null,
      'invalid',
    ]);

    expect(parsed).toEqual([{ store: 'zara.com', description: 'Use gift receipt' }]);
    expect(parsePpBucketInstructions('not-an-array')).toEqual([]);
  });

  it('merges instruction entries keeping general first and sorting stores alphabetically', () => {
    let list = mergeBucketInstructionEntry([], 'zara.com', 'Wrap individually');
    list = mergeBucketInstructionEntry(list, 'asos.com', 'No hangers');
    list = mergeBucketInstructionEntry(list, PP_BUCKET_INSTRUCTION_GENERAL, 'Call before delivery');

    expect(list.map((e) => e.store)).toEqual(['general', 'asos.com', 'zara.com']);

    // Updating with blank description removes the store entry
    list = mergeBucketInstructionEntry(list, 'asos.com', '   ');
    expect(list.map((e) => e.store)).toEqual(['general', 'zara.com']);
  });

  it('resolves store-specific and general instructions for a line URL', () => {
    const instructions = [
      { store: 'general', description: 'Check expiry' },
      { store: 'zara.com', description: 'Size M only' },
    ];

    expect(ppBucketInstructionsForLine(instructions, 'https://www.zara.com/uk/shirt')).toEqual([
      { storeLabel: 'zara.com', description: 'Size M only' },
      { storeLabel: 'General', description: 'Check expiry' },
    ]);

    expect(ppBucketInstructionsForLine(instructions, 'https://hm.com/pants')).toEqual([
      { storeLabel: 'General', description: 'Check expiry' },
    ]);
  });

  it('extracts sorted distinct hosts and groups request lines by store', () => {
    const lines = [
      makeOrderLine({ id: 1, url: 'https://www.zara.com/a' }),
      makeOrderLine({ id: 2, url: 'https://asos.com/b' }),
      makeOrderLine({ id: 3, url: 'https://www.asos.com/c' }),
      makeOrderLine({ id: 4, url: '' }),
    ];

    expect(distinctHostsFromLines(lines.map((l) => l.url))).toEqual(['asos.com', 'zara.com']);

    const sections = groupPpRequestLinesByStore(lines, [
      { store: 'general', description: 'Pack carefully' },
      { store: 'hm.com', description: 'Instruction-only store' },
    ]);

    expect(sections.map((s) => s.key)).toEqual([
      'general',
      'asos.com',
      'hm.com',
      'zara.com',
      PP_REQUEST_OTHER_HOST,
    ]);
    expect(sections.find((s) => s.key === 'asos.com')?.lines.map((l) => l.id)).toEqual([2, 3]);
    expect(sections.find((s) => s.key === 'hm.com')?.instruction?.description).toBe(
      'Instruction-only store',
    );
  });
});
