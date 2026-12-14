import path from 'node:path';
import { quasar, transformAssetUrls } from '@quasar/vite-plugin';
import vue from '@vitejs/plugin-vue';
import { defineConfig } from 'vitest/config';

const rootDir = import.meta.dirname;
const repoRootDir = path.resolve(rootDir, '..');
const resolveSrc = (subpath = '') => path.resolve(rootDir, './src', subpath);

const viteFsAllow = { server: { fs: { allow: [rootDir, repoRootDir] } } };

const sharedResolve = {
  alias: {
    '@': resolveSrc(),
    src: resolveSrc(),
    components: resolveSrc('components'),
    layouts: resolveSrc('layouts'),
    pages: resolveSrc('pages'),
    assets: resolveSrc('assets'),
    boot: resolveSrc('boot'),
  },
};

const jsdomTestIncludes = [
  'src/**/*.component.{test,spec}.ts',
  'src/**/*.ui.{test,spec}.ts',
  'src/components/**/__tests__/*.{test,spec}.ts',
  'src/pages/**/__tests__/*.{test,spec}.ts',
  'src/modules/**/components/**/__tests__/*.{test,spec}.ts',
  'src/modules/**/pages/**/__tests__/*.{test,spec}.ts',
];

export default defineConfig({
  ...viteFsAllow,
  test: {
    projects: [
      {
        ...viteFsAllow,
        resolve: sharedResolve,
        test: {
          name: 'node',
          environment: 'node',
          include: ['src/**/*.{test,spec}.ts'],
          exclude: jsdomTestIncludes,
        },
      },
      {
        ...viteFsAllow,
        plugins: [
          vue({
            template: { transformAssetUrls },
          }),
          quasar(),
        ],
        resolve: sharedResolve,
        test: {
          name: 'jsdom',
          environment: 'jsdom',
          include: jsdomTestIncludes,
        },
      },
    ],
  },
});
