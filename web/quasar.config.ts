// Configuration for your app
// https://v2.quasar.dev/quasar-cli-vite/quasar-config-file

import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { defineConfig } from '#q-app';

const quasarConfigDir = dirname(fileURLToPath(import.meta.url));
const repoRootDir = join(quasarConfigDir, '..');
const appReleaseVersion = (() => {
  const fromEnv = process.env.VITE_APP_VERSION?.trim();
  if (fromEnv) {
    return fromEnv;
  }
  try {
    const rootPkg = JSON.parse(
      readFileSync(join(quasarConfigDir, '../package.json'), 'utf8'),
    ) as { version?: string };
    return rootPkg.version?.trim() || '1.0.0';
  } catch {
    return '1.0.0';
  }
})();

export default defineConfig((ctx) => {
  const checkerVitePlugin: [string, Record<string, unknown>, { server: boolean }] = [
    'vite-plugin-checker',
    {
      vueTsc: true,
      eslint: {
        lintCommand: 'eslint -c ./eslint.config.js "./src*/**/*.{ts,js,mjs,cjs,vue}"',
        useFlatConfig: true,
      },
    },
    { server: false },
  ];

  return {
    // https://v2.quasar.dev/quasar-cli-vite/prefetch-feature
    // preFetch: true,

    // app boot file (/src/boot)
    // --> boot files are part of "main.js"
    // https://v2.quasar.dev/quasar-cli-vite/boot-files
    boot: [
      'quasar-icon-set',
      'notify',
      'splash',
      'supabase',
      'vue-query',
      'appearance',
      'global-components',
      'number-input-focus',
      'i18n',
      'phosphor',
    ],

    // https://v2.quasar.dev/quasar-cli-vite/quasar-config-file#css
    css: ['~@phosphor-icons/web/regular', 'app.scss'],

    // https://github.com/quasarframework/quasar/tree/dev/extras
    extras: [],

    // Full list of options: https://v2.quasar.dev/quasar-cli-vite/quasar-config-file#build
    build: {
      alias: {
        src: ctx.appPaths.resolve.src(''),
        components: ctx.appPaths.resolve.src('components'),
        layouts: ctx.appPaths.resolve.src('layouts'),
        pages: ctx.appPaths.resolve.src('pages'),
        assets: ctx.appPaths.resolve.src('assets'),
        boot: ctx.appPaths.resolve.src('boot'),
      },
      // Quasar v3 defaults clientPrefix to QCLI_; keep VITE_ so existing import.meta.env.VITE_* works
      env: {
        clientPrefix: 'VITE_',
      },
      defineEnv: {
        SUPABASE_URL: process.env.VITE_SUPABASE_URL,
        SUPABASE_ANON_KEY: process.env.VITE_SUPABASE_ANON_KEY,
        GEMINI_API_KEY: process.env.VITE_GEMINI_API_KEY,
        VITE_CLOUDINARY_CLOUD_NAME: process.env.VITE_CLOUDINARY_CLOUD_NAME,
        VITE_CLOUDINARY_UPLOAD_PRESET: process.env.VITE_CLOUDINARY_UPLOAD_PRESET,
        VITE_CLOUDINARY_THRIFT_FOLDER: process.env.VITE_CLOUDINARY_THRIFT_FOLDER,
        VITE_FIREBASE_API_KEY: process.env.VITE_FIREBASE_API_KEY,
        VITE_FIREBASE_AUTH_DOMAIN: process.env.VITE_FIREBASE_AUTH_DOMAIN,
        VITE_FIREBASE_PROJECT_ID: process.env.VITE_FIREBASE_PROJECT_ID,
        VITE_FIREBASE_MESSAGING_SENDER_ID: process.env.VITE_FIREBASE_MESSAGING_SENDER_ID,
        VITE_FIREBASE_APP_ID: process.env.VITE_FIREBASE_APP_ID,
        VITE_FIREBASE_VAPID_KEY: process.env.VITE_FIREBASE_VAPID_KEY,
        VITE_APP_VERSION: appReleaseVersion,
      },
      target: {
        browser: 'baseline-widely-available',
        node: 'node22',
      },

      typescript: {
        strict: true,
        vueShim: true,
        extendTsConfig(tsConfig) {
          if (tsConfig.compilerOptions) {
            tsConfig.compilerOptions.noImplicitAny = false;
            tsConfig.compilerOptions.exactOptionalPropertyTypes = false;
            tsConfig.compilerOptions.noUncheckedIndexedAccess = false;
          }
        },
      },

      vueRouterMode: 'history', // available values: 'hash', 'history'
      // vueRouterBase,
      // vueDevtools,
      // vueOptionsAPI: false,

      // rebuildCache: true, // rebuilds Vite/linter/etc cache on startup

      // publicPath: '/',
      /** Set PERF_ANALYZE=1 (see `npm run build:analyze`) to emit rollup visualizer report. */
      analyze: process.env.PERF_ANALYZE === '1',
      // env: {},
      // Pinia devtools logs `"<id>" store installed 🆕` to the console when the Vue DevTools toast API is missing.
      rawDefine: {
        __VUE_DEVTOOLS_TOAST__: 'function () {}',
      },
      // ignorePublicFolder: true,
      // minify: false,
      // polyfillModulePreload: true,
      // distDir

      // extendViteConf (viteConf) {},
      // viteVuePluginOptions: {},

      vitePlugins: ctx.dev && process.env.CHECKER === '1' ? [checkerVitePlugin] : [],

      // Keep production output file count lower (helps Cloudflare Pages upload stability).
      extendViteConf() {
        return {
          plugins: [
            {
              // Phosphor ships woff2 + woff + ttf + svg (~4 MB). Every supported browser uses woff2 (147 KB).
              name: 'phosphor-woff2-only',
              enforce: 'pre' as const,
              transform(code: string, id: string) {
                if (!id.replace(/\\/g, '/').includes('@phosphor-icons/web/src/regular/style.css')) {
                  return null;
                }
                const next = code.replace(
                  /src:\s*url\("\.\/Phosphor\.woff2"\)[\s\S]*?;/,
                  'src: url("./Phosphor.woff2") format("woff2");',
                );
                return next === code ? null : { code: next, map: null };
              },
            },
          ],
          build: {
            cssCodeSplit: true,
            assetsInlineLimit: 8192,
            rolldownOptions: {
              output: {
                codeSplitting: {
                  groups: [
                    { name: 'vendor-supabase', test: /node_modules[\\/]@supabase/, priority: 30 },
                    { name: 'vendor-firebase', test: /node_modules[\\/](firebase|@firebase)/, priority: 30 },
                    { name: 'vendor-vue', test: /node_modules[\\/](vue|vue-router|pinia|@vue|vue-i18n|@intlify|@tanstack)[\\/]/, priority: 20 },
                    { name: 'vendor-quasar', test: /node_modules[\\/]quasar/, priority: 20 },
                  ],
                },
              },
            },
          },
          optimizeDeps: {
            include: ['mermaid'],
          },
          server: {
            fs: {
              allow: [quasarConfigDir, repoRootDir],
            },
          },
        };
      },
    },

    // Full list of options: https://v2.quasar.dev/quasar-cli-vite/quasar-config-file#devserver
    devServer: {
      // https: true,
      open: false, // opens browser window automatically
      headers: {
        'Cache-Control': 'no-store',
      },
      proxy: {
        '/api/bf-img': {
          target: 'https://orderlink.brandfactory.co.uk',
          changeOrigin: true,
          rewrite: (path: string) => path.replace(/^\/api\/bf-img/, '/img/p'),
          configure: (proxy) => {
            proxy.on('proxyRes', (proxyRes) => {
              delete proxyRes.headers['cross-origin-resource-policy'];
            });
          },
        },
      },
    },

    // https://v2.quasar.dev/quasar-cli-vite/quasar-config-file#framework
    framework: {
      config: {
        notify: {
          position: 'top-right',
          progress: false,
        },
      },

      // Replaced at runtime by boot/quasar-icon-set.ts (Phosphor mapping)
      iconSet: 'material-icons',
      // lang: 'en-US', // Quasar language pack

      // For special cases outside of where the auto-import strategy can have an impact
      // (like functional components as one of the examples),
      // you can manually specify Quasar components/directives to be available everywhere:
      //
      // components: [],
      // directives: [],

      // Quasar plugins
      plugins: ['Dialog', 'Notify', 'Loading'],
    },

    // animations: 'all', // --- includes all animations
    // https://v2.quasar.dev/options/animations
    animations: [],

    // https://v2.quasar.dev/quasar-cli-vite/quasar-config-file#sourcefiles
    // sourceFiles: {
    //   rootComponent: 'src/App.vue',
    //   router: 'src/router/index',
    //   store: 'src/store/index',
    //   pwaRegisterServiceWorker: 'src-pwa/register-service-worker',
    //   pwaServiceWorker: 'src-pwa/custom-service-worker',
    //   pwaManifestFile: 'src-pwa/manifest.json',
    //   electronMain: 'src-electron/electron-main',
    //   electronPreload: 'src-electron/electron-preload'
    //   bexManifestFile: 'src-bex/manifest.json
    // },

    // https://v2.quasar.dev/quasar-cli-vite/developing-ssr/configuring-ssr
    ssr: {
      prodPort: 3000, // The default port that the production server should use
      // (gets superseded if process.env.PORT is specified at runtime)

      middlewares: [
        'render', // keep this as last one
      ],

      // extendPackageJson (json) {},
      // extendSSRWebserverConf (esbuildConf) {},

      // manualStoreSerialization: true,
      // manualStoreSsrContextInjection: true,
      // manualStoreHydration: true,
      // manualPostHydrationTrigger: true,

      pwa: false,
      // pwaOfflineHtmlFilename: 'offline.html', // do NOT use index.html as name!

      // pwaExtendGenerateSWOptions (cfg) {},
      // pwaExtendInjectManifestOptions (cfg) {}
    },

    // https://v2.quasar.dev/quasar-cli-vite/developing-pwa/configuring-pwa
    pwa: {
      workboxMode: 'GenerateSW', // 'GenerateSW' or 'InjectManifest'
      // swFilename: 'sw.js',
      // manifestFilename: 'manifest.json',
      // extendManifestJson (json) {},
      // useCredentialsForManifestTag: true,
      // injectPwaMetaTags: false,
      // extendPWACustomSWConf (esbuildConf) {},
      // extendGenerateSWOptions (cfg) {},
      // extendInjectManifestOptions (cfg) {}
    },

    // Full list of options: https://v2.quasar.dev/quasar-cli-vite/developing-cordova-apps/configuring-cordova
    cordova: {
      // noIosLegacyBuildFlag: true, // uncomment only if you know what you are doing
    },

    // Full list of options: https://v2.quasar.dev/quasar-cli-vite/developing-capacitor-apps/configuring-capacitor
    capacitor: {
      hideSplashscreen: true,
    },

    // Full list of options: https://v2.quasar.dev/quasar-cli-vite/developing-electron-apps/configuring-electron
    electron: {
      // extendElectronMainConf (esbuildConf) {},
      // extendElectronPreloadConf (esbuildConf) {},

      // extendPackageJson (json) {},

      // Electron preload scripts (if any) from /src-electron, WITHOUT file extension
      preloadScripts: ['electron-preload'],

      // specify the debugging port to use for the Electron app when running in development mode
      inspectPort: 5858,

      bundler: 'packager', // 'packager' or 'builder'

      packager: {
        // https://github.com/electron-userland/electron-packager/blob/master/docs/api.md#options
        // OS X / Mac App Store
        // appBundleId: '',
        // appCategoryType: '',
        // osxSign: '',
        // protocol: 'myapp://path',
        // Windows only
        // win32metadata: { ... }
      },

      builder: {
        // https://www.electron.build/configuration

        appId: 'web',
      },
    },

    // Full list of options: https://v2.quasar.dev/quasar-cli-vite/developing-browser-extensions/configuring-bex
    bex: {
      // extendBexScriptsConf (esbuildConf) {},
      // extendBexManifestJson (json) {},

      /**
       * The list of extra scripts (js/ts) not in your bex manifest that you want to
       * compile and use in your browser extension. Maybe dynamic use them?
       *
       * Each entry in the list should be a relative filename to /src-bex/
       *
       * @example [ 'my-script.ts', 'sub-folder/my-other-script.js' ]
       */
      extraScripts: [],
    },
  };
});
