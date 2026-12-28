'use strict';
// No unencoded input crosses the root command boundary.
const api = (() => {
  let seq = 0;
  function encode(value) {
    const bytes = new TextEncoder().encode(value);
    if (bytes.length > 49152) throw Error('单份配置不能超过 48 KiB');
    let s = '';
    for (const b of bytes) s += String.fromCharCode(b);
    return btoa(s) || '-';
  }
  function command(op, key, value) {
    const names = ['settings', 'sources', 'white', 'black'];
    let args;
    if (['status', 'apply', 'rollback'].includes(op)) args = op;
    else if (op === 'get' && [...names, 'log'].includes(key)) args = 'get ' + key;
    else if (op === 'update' && key == null) args = op;
    else if (op === 'update' && Number.isInteger(key) && key > 0 && key <= 24) args = 'update ' + key;
    else if (op === 'lookup') args = 'lookup ' + encode(key);
    else if (op === 'put' && names.includes(key) && typeof value === 'string')
      args = `put ${key} ${encode(value)}`;
    else throw Error('操作不受支持');
    return '/system/bin/sh /data/adb/modules/FuckAd/scripts/api.sh ' + args;
  }
  function available() {
    return typeof window.ksu?.exec === 'function';
  }
  function run(op, key, value) {
    const cmd = command(op, key, value);
    return new Promise((resolve, reject) => {
      if (!available()) {
        reject(Error('请在兼容 WebUI 的管理器中打开'));
        return;
      }
      const name = `fuckad_${Date.now()}_${++seq}`;
      const done = () => {
        clearTimeout(timer);
        delete window[name];
      };
      const timer = setTimeout(
        () => {
          done();
          reject(Error('等待响应超时，请刷新确认，不要重复提交'));
        },
        op === 'update' ? 1620000 : 90000,
      );
      window[name] = (errno, stdout, stderr) => {
        done();
        if (Number(errno) === 0) resolve(String(stdout || '').replace(/\r/g, ''));
        else
          reject(
            Error(
              String(stdout || stderr || '后端执行失败')
                .trim()
                .slice(-220),
            ),
          );
      };
      try {
        window.ksu.exec(cmd, '{}', name);
      } catch (e) {
        done();
        reject(e);
      }
    });
  }
  return { available, run };
})();
