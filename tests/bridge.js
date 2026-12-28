'use strict';
const fs = require('node:fs'),
  vm = require('node:vm'),
  assert = require('node:assert/strict');
const window = {},
  calls = [];
const api = vm.runInNewContext(fs.readFileSync('webroot/bridge.js', 'utf8') + '\napi', {
  window,
  TextEncoder,
  btoa,
  setTimeout,
  clearTimeout,
});
async function test() {
  assert.equal(api.available(), false);
  await assert.rejects(api.run('status'));
  window.ksu = {
    exec(cmd, opt, cb) {
      calls.push(cmd);
      window[cb](0, '状态\r\n', '');
    },
  };
  assert.equal(await api.run('status'), '状态\n');
  assert.throws(() => api.run('get', 'white;anything'));
  assert.throws(() => api.run('update', '1'));
  assert.throws(() => api.run('put', 'sources', 'a'.repeat(49153)));
  assert.throws(() => api.run('install'));
  const raw = '1|测试|https://example.org/path?a=1&b=2';
  await api.run('put', 'sources', raw);
  assert.equal(
    calls.pop(),
    '/system/bin/sh /data/adb/modules/FuckAd/scripts/api.sh put sources ' +
      Buffer.from(raw).toString('base64'),
  );
  await api.run('put', 'black', '');
  assert.ok(calls.pop().endsWith('put black -'));
  window.ksu.exec = (_, __, cb) => window[cb](75, '忙', '');
  await assert.rejects(api.run('update'), /忙/);
  assert.deepEqual(Object.keys(window), ['ksu']);
  console.log('WebUI bridge OK');
}
test().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
