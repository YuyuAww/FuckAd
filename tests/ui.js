// Optional DOM suite: install jsdom@26.1.0 in a temporary prefix, set NODE_PATH.
'use strict';
const { JSDOM } = require('jsdom');
const fs = require('node:fs');
const assert = require('node:assert/strict');
const read = (f) => fs.readFileSync(f, 'utf8');
const cfg = {
  settings: read('defaults/settings.conf'),
  sources: read('defaults/sources.list'),
  white: 'foo.test\n',
  black: 'ad.test\n',
  log: '<b>plain text</b>',
};
const wait = () => new Promise((res) => setTimeout(res, 15));
async function test() {
  const dom = new JSDOM(read('webroot/index.html'), { runScripts: 'outside-only' });
  const w = dom.window;
  w.TextEncoder = TextEncoder;
  w.scrollTo = () => {};
  w.HTMLDialogElement.prototype.showModal = function () {
    this.open = true;
  };
  w.HTMLDialogElement.prototype.close = function () {
    this.open = false;
  };
  const $ = (id) => w.document.getElementById(id);
  let last = '';
  w.ksu = {
    exec(cmd, opts, cb) {
      const [op, key, val] = cmd
        .replace('/system/bin/sh /data/adb/modules/FuckAd/scripts/api.sh ', '')
        .split(' ');
      last = op;
      let result = 'OK';
      if (op === 'status')
        result =
          'version=2.0.0\nframework=KernelSU\nmount=pending\nresult=partial\ncount=42\nbackup=1\nmessage=check\nsrc1=ok,10,1';
      if (op === 'get') result = cfg[key];
      if (op === 'put') cfg[key] = val === '-' ? '' : Buffer.from(val, 'base64').toString('utf8');
      w[cb](0, result, '');
    },
  };
  w.eval(read('webroot/bridge.js') + '\n' + read('webroot/app.js'));
  await wait();
  assert.equal($('count').textContent, '42');
  assert.match($('mount').textContent, /待重启/);
  assert.equal($('workspace').disabled, false);
  w.document.querySelector('[data-page=feeds]').click();
  assert.equal($('feeds').hidden, false);
  $('add').click();
  $('srcName').value = '<img src=x>';
  $('srcUrl').value = 'https://a.example/foo';
  $('saveSource').click();
  await wait();
  assert.match(cfg.sources, /a\.example/);
  assert.equal(w.document.querySelectorAll('img').length, 0);
  $('white').value = 'a.example';
  $('apply').click();
  await wait();
  assert.equal(cfg.white, 'a.example');
  $('mode').value = 'interval';
  $('mode').onchange();
  $('wifi').checked = true;
  $('saveTime').click();
  await wait();
  assert.match(cfg.settings, /wifi=1/);
  assert.match(cfg.settings, /mode=interval/);
  $('logBtn').click();
  await wait();
  assert.equal($('sheetText').value, cfg.log);
  $('sheet').close();
  $('rollback').click();
  assert.equal($('confirm').open, true);
  $('accept').click();
  await wait();
  assert.equal(last, 'status');
  dom.window.close();
  console.log('WebUI DOM OK');
}
test().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
