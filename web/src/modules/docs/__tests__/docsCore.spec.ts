import { describe, expect, it } from 'vitest';

import {
  createDocsHeadingIdQueue,
  extractDocsToc,
  groupDocsTocItems,
  slugifyHeading,
} from '../composables/useDocsToc';
import { getDocsMarkdown, listDocsMarkdownFiles } from '../content/docsMarkdownRegistry';
import {
  docsNav,
  findDocsNavContext,
  flattenDocsNav,
  isDocsNavGroup,
  type DocsNavEntry,
} from '../content/nav';
import docsRoutes from '../routes';
import { platformDocsSite } from '../site/platformSite';
import { getDocsSite, registerDocsSite } from '../site/registry';
import { resolveDocsSiteKey, siblingDocsSite } from '../site/useDocsSite';
import type { DocsSiteDefinition } from '../site/types';

describe('docsMarkdownRegistry', () => {
  it('lists bundled markdown files and loads raw content by filename', () => {
    const files = listDocsMarkdownFiles();
    expect(files.length).toBeGreaterThan(0);
    expect(files).toContain('what-is-tradeflow.md');
    expect(files).toContain('platform-vpc.md');
    expect(files).toContain('kernels.md');

    const overview = getDocsMarkdown('what-is-tradeflow.md');
    expect(typeof overview).toBe('string');
    expect(overview!.length).toBeGreaterThan(0);

    expect(getDocsMarkdown('does-not-exist.md')).toBeUndefined();
  });
});

describe('docs nav helpers', () => {
  it('distinguishes nav groups from leaf items with isDocsNavGroup', () => {
    expect(isDocsNavGroup({ label: 'Overview', name: 'docs-overview', path: '/docs' })).toBe(
      false,
    );
    expect(
      isDocsNavGroup({
        label: 'Platform',
        children: [{ label: 'Kernels', name: 'docs-kernels', path: '/docs/kernels' }],
      }),
    ).toBe(true);
  });

  it('flattens docsNav preserving order and group labels', () => {
    const flat = flattenDocsNav();
    expect(flat.length).toBeGreaterThan(5);
    expect(flat[0]).toEqual({
      label: 'What is TradeFlow?',
      name: 'docs-overview',
      path: '/docs',
      group: '',
    });

    const kernels = flat.find((item) => item.name === 'docs-kernels');
    expect(kernels?.group).toBe('Platform');

    const thrift = flat.find((item) => item.name === 'docs-module-thrift');
    expect(thrift?.group).toBe('Modules');
  });

  it('resolves previous/current/next context at start, middle, end, and unknown route', () => {
    const flat = flattenDocsNav();
    const first = flat[0]!;
    const second = flat[1]!;
    const last = flat[flat.length - 1]!;

    const startCtx = findDocsNavContext(first.name);
    expect(startCtx.current?.name).toBe(first.name);
    expect(startCtx.previous).toBeUndefined();
    expect(startCtx.next?.name).toBe(second.name);

    const midCtx = findDocsNavContext(second.name);
    expect(midCtx.previous?.name).toBe(first.name);
    expect(midCtx.current?.name).toBe(second.name);
    expect(midCtx.next).toBeDefined();

    const endCtx = findDocsNavContext(last.name);
    expect(endCtx.current?.name).toBe(last.name);
    expect(endCtx.previous).toBeDefined();
    expect(endCtx.next).toBeUndefined();

    const unknownCtx = findDocsNavContext('non-existent-route');
    expect(unknownCtx).toEqual({ current: undefined, previous: undefined, next: undefined });

    const nullCtx = findDocsNavContext(null);
    expect(nullCtx).toEqual({ current: undefined, previous: undefined, next: undefined });
  });

  it('handles custom nav entries in findDocsNavContext', () => {
    const custom: DocsNavEntry[] = [
      { label: 'Only', name: 'only', path: '/only' },
    ];
    expect(findDocsNavContext('only', custom)).toEqual({
      current: { label: 'Only', name: 'only', path: '/only', group: '' },
      previous: undefined,
      next: undefined,
    });
  });
});

describe('docs site registry & platformSite', () => {
  it('exposes platformDocsSite pre-registered in registry', () => {
    const site = getDocsSite('platform');
    expect(site).toBe(platformDocsSite);
    expect(site.basePath).toBe('/docs');
    expect(site.overviewRouteName).toBe('docs-overview');
    expect(site.nav).toBe(docsNav);
    expect(site.getMarkdown('kernels.md')).toBe(getDocsMarkdown('kernels.md'));
  });

  it('throws when requesting an unknown or unregistered site key', () => {
    expect(() => getDocsSite('unknown-site' as 'platform')).toThrow(
      /unknown or unregistered site/,
    );
  });

  it('registers a custom site and resolves siblingDocsSite & resolveDocsSiteKey', () => {
    expect(resolveDocsSiteKey('operating-manual')).toBe('operating-manual');
    expect(resolveDocsSiteKey('platform')).toBe('platform');
    expect(resolveDocsSiteKey(undefined)).toBe('platform');
    expect(resolveDocsSiteKey('anything-else')).toBe('platform');

    const manualSite: DocsSiteDefinition = {
      key: 'operating-manual',
      basePath: '/operating-manual',
      productTitle: 'Operating manual',
      nav: [],
      overviewRouteName: 'manual-overview',
      searchPlaceholder: 'Search manual',
      contentEditPathPrefix: 'manual/',
      getMarkdown: () => undefined,
    };

    registerDocsSite(manualSite);
    expect(getDocsSite('operating-manual')).toBe(manualSite);
    expect(siblingDocsSite(platformDocsSite)).toBe(manualSite);
    expect(siblingDocsSite(manualSite)).toBeNull();
  });
});

describe('useDocsToc pure helpers', () => {
  it('slugifies headings stripping markdown formatting and punctuation', () => {
    expect(slugifyHeading('Hello `World` *Bold* _Italic_!')).toBe('hello-world-bold-italic');
    expect(slugifyHeading('  Multi   Space — Heading  ')).toBe('multi-space-heading');
  });

  it('extracts h2 and h3 headings only, handles CRLF, and deduplicates repeated headings', () => {
    const md = [
      '# Ignored H1',
      '## Overview',
      '### Details',
      '#### Ignored H4',
      '## Overview',
      '### Details',
      '## Overview',
    ].join('\r\n');

    expect(extractDocsToc(md)).toEqual([
      { id: 'overview', text: 'Overview', level: 2 },
      { id: 'details', text: 'Details', level: 3 },
      { id: 'overview-2', text: 'Overview', level: 2 },
      { id: 'details-2', text: 'Details', level: 3 },
      { id: 'overview-3', text: 'Overview', level: 2 },
    ]);
  });

  it('yields heading IDs in exact order via createDocsHeadingIdQueue', () => {
    const queue = createDocsHeadingIdQueue('## First\n### Sub\n## First');
    expect(queue()).toBe('first');
    expect(queue()).toBe('sub');
    expect(queue()).toBe('first-2');
    expect(queue()).toBeUndefined();
  });

  it('groups level-3 items under preceding level-2 items and preserves orphan leading level-3 items', () => {
    const grouped = groupDocsTocItems([
      { id: 'orphan', text: 'Orphan H3', level: 3 },
      { id: 'sec-1', text: 'Section 1', level: 2 },
      { id: 'sub-1', text: 'Sub 1', level: 3 },
      { id: 'sub-2', text: 'Sub 2', level: 3 },
      { id: 'sec-2', text: 'Section 2', level: 2 },
    ]);

    expect(grouped).toEqual([
      { id: 'orphan', text: 'Orphan H3', children: [] },
      {
        id: 'sec-1',
        text: 'Section 1',
        children: [
          { id: 'sub-1', text: 'Sub 1', level: 3 },
          { id: 'sub-2', text: 'Sub 2', level: 3 },
        ],
      },
      { id: 'sec-2', text: 'Section 2', children: [] },
    ]);

    expect(groupDocsTocItems(null)).toEqual([]);
    expect(groupDocsTocItems(undefined)).toEqual([]);
  });
});

describe('docs routes integrity', () => {
  it('defines public /docs parent route and valid markdown files for every topic route', () => {
    expect(docsRoutes).toHaveLength(1);
    const parent = docsRoutes[0]!;
    expect(parent.path).toBe('/docs');
    expect(parent.meta?.public).toBe(true);
    expect(parent.meta?.docsSiteKey).toBe('platform');

    const children = parent.children ?? [];
    expect(children.length).toBeGreaterThan(10);

    const routeNames = new Set<string>();
    for (const child of children) {
      expect(child.meta?.public).toBe(true);
      expect(typeof child.name).toBe('string');
      expect(routeNames.has(child.name as string)).toBe(false);
      routeNames.add(child.name as string);

      if (child.name !== 'docs-overview') {
        const mdFile = child.meta?.docsMd;
        expect(typeof mdFile).toBe('string');
        expect(getDocsMarkdown(mdFile as string)).toBeDefined();
      }
    }

    // Every sidebar nav entry must correspond to a registered route
    for (const item of flattenDocsNav()) {
      expect(routeNames.has(item.name)).toBe(true);
    }
  });
});
