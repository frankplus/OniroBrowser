/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Runs entry/src/test under Node. hvigor's own local test runner does not work
 * on Linux, so the suites would otherwise need a device. ArkTS logic is a
 * TypeScript subset; the few platform names it imports are replaced by stubs.
 */
const fs = require('node:fs');
const Module = require('node:module');
const path = require('node:path');
const ts = require('typescript');

const root = path.resolve(__dirname, '../..');

// ---------------------------------------------------------------- platform

class WebviewController {
  static getDefaultUserAgent() { return ''; }
}
const storage = new Map();
globalThis.AppStorage = { get: (key) => storage.get(key), setOrCreate: (key, value) => storage.set(key, value) };
globalThis.Observed = (target) => target;
globalThis.Track = () => {};

const modules = {
  '@kit.ArkWeb': { webview: { WebviewController } },
  '@kit.PerformanceAnalysisKit': { hilog: new Proxy({}, { get: () => () => {} }) },
  '@ohos/hypium': hypium()
};
const emptyKit = {};

const load = Module._load;
Module._load = function (request, parent, isMain) {
  if (request in modules) return modules[request];
  if (request.startsWith('@kit.')) return emptyKit;
  return load.call(this, request, parent, isMain);
};
Module._extensions['.ets'] = (module, filename) => {
  const out = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    fileName: filename.replace(/\.ets$/, '.ts'),
    compilerOptions: {
      module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
      useDefineForClassFields: false, inlineSourceMap: true
    }
  });
  module._compile(out.outputText, filename);
};

// ------------------------------------------------------------------ hypium

/** The part of the Hypium API the suites use, with the same meaning. */
function hypium() {
  const suites = [];
  let current;
  const api = {
    suites,
    describe(name, define) {
      current = { name, cases: [], beforeAll: [], beforeEach: [], afterEach: [], afterAll: [] };
      suites.push(current);
      define();
    },
    it(name, _filter, run) { current.cases.push({ name, run }); },
    expect(actual) {
      const check = (ok, text) => { if (!ok) throw new Error(`expected ${JSON.stringify(actual)} ${text}`); };
      return {
        assertEqual: (wanted) => check(actual === wanted, `to equal ${JSON.stringify(wanted)}`),
        assertTrue: () => check(actual === true, 'to be true'),
        assertFalse: () => check(actual === false, 'to be false'),
        assertUndefined: () => check(actual === undefined, 'to be undefined'),
        assertContain: (part) => check(actual.includes(part), `to contain ${JSON.stringify(part)}`)
      };
    }
  };
  for (const hook of ['beforeAll', 'beforeEach', 'afterEach', 'afterAll']) {
    api[hook] = (run) => current[hook].push(run);
  }
  return api;
}

async function main() {
  require(path.join(root, 'entry/src/test/List.test.ets')).default();
  let passed = 0;
  let failed = 0;
  const each = async (hooks) => { for (const hook of hooks) await hook(); };
  for (const suite of modules['@ohos/hypium'].suites) {
    await each(suite.beforeAll);
    for (const test of suite.cases) {
      try {
        await each(suite.beforeEach);
        await test.run();
        await each(suite.afterEach);
        passed++;
      } catch (error) {
        failed++;
        console.error(`FAIL ${suite.name}#${test.name}\n${error.stack}\n`);
      }
    }
    await each(suite.afterAll);
  }
  console.log(`${passed} passed, ${failed} failed`);
  // A runner that finds nothing must not look like a pass.
  process.exitCode = failed > 0 || passed === 0 ? 1 : 0;
}

main();
