'use strict';
const $ = (id) => document.getElementById(id);
const fields = (s) =>
  Object.fromEntries(
    s
      .trim()
      .split('\n')
      .filter((x) => x.includes('='))
      .map((x) => [x.slice(0, x.indexOf('=')), x.slice(x.indexOf('=') + 1)]),
  );
const format = (v) => Number(v || 0).toLocaleString('zh-CN');
const when = (v) =>
  +v
    ? new Date(+v * 1000).toLocaleString('zh-CN', {
        month: 'numeric',
        day: 'numeric',
        hour: '2-digit',
        minute: '2-digit',
        hour12: false,
      })
    : '—';
const set = (id, text) => {
  $(id).textContent = text;
};
const configKeys = ['sources', 'settings', 'white', 'black'];
let snapshot = {},
  feeds = [],
  info = {},
  editing = -1,
  locked = false,
  ready = false,
  toastTimer;
function toast(text) {
  clearTimeout(toastTimer);
  set('toast', text);
  $('toast').hidden = false;
  toastTimer = setTimeout(() => {
    $('toast').hidden = true;
  }, 4800);
}
async function task(fn, label = '正在读取模块…') {
  if (locked) return;
  locked = true;
  set('busy', label);
  $('busy').hidden = false;
  $('workspace').disabled = $('reload').disabled = true;
  try {
    await fn();
  } catch (e) {
    const dlg = document.querySelector('dialog[open]');
    if (dlg && dlg.id !== 'confirm') set(dlg.id + 'Error', e.message);
    else toast(e.message);
  } finally {
    locked = false;
    $('workspace').disabled = !ready;
    $('busy').hidden = true;
    $('reload').disabled = false;
  }
}
function ask(title, text, fn) {
  set('confirmTitle', title);
  set('confirmText', text);
  $('accept').onclick = () => {
    $('confirm').close();
    fn();
  };
  $('confirm').showModal();
}
function el(tag, text, cls) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (cls) node.className = cls;
  return node;
}
function modeChanged() {
  const m = $('mode').value;
  $('weekly').hidden = m !== 'weekly';
  $('daily').hidden = !['weekly', 'daily'].includes(m);
  $('intervalBox').hidden = m !== 'interval';
}
function loadForms() {
  $('white').value = snapshot.white;
  $('black').value = snapshot.black;
  const s = fields(snapshot.settings);
  for (const k of ['mode', 'weekday', 'interval']) $(k).value = s[k];
  $('wifi').checked = s.wifi === '1';
  $('clock').value = [s.hour, s.minute].map((v) => String(v).padStart(2, '0')).join(':');
  modeChanged();
}
function renderFeeds() {
  const host = $('sources');
  host.replaceChildren();
  if (!feeds.length) host.append(el('article', '还没有订阅源，可添加 HTTPS 地址。'));
  feeds.forEach(([on, name, url], i) => {
    const box = el('article', null, 'feed'),
      row = el('div', null, 'row'),
      toggle = el('input');
    toggle.type = 'checkbox';
    toggle.checked = on === '1';
    toggle.setAttribute('role', 'switch');
    toggle.setAttribute('aria-label', '启用 ' + name);
    toggle.onchange = () => {
      const enabled = toggle.checked;
      toggle.checked = !enabled;
      task(() => saveFeeds(feeds.map((f, j) => (i === j ? [enabled ? '1' : '0', name, url] : f))));
    };
    row.append(el('h3', name), toggle);
    const [mode, n, ts] = (info['src' + (i + 1)] || 'none,0,0').split(',');
    const state =
      { ok: '已下载', cached: '沿用缓存', failed: '下载失败', off: '已停用', none: '未同步' }[mode] ||
      '待确认';
    const tools = el('div', null, 'buttons');
    for (const [title, fn] of [
      ['单源同步', () => sync(i + 1)],
      ['编辑', () => openEditor(i)],
      [
        '删除',
        () =>
          ask('移除订阅源？', name + ' 将从列表移除。重新同步或离线应用后更新规则。', () =>
            task(() => saveFeeds(feeds.filter((_, j) => j !== i))),
          ),
      ],
    ]) {
      const btn = el('button', title, title === '删除' ? 'danger' : '');
      btn.onclick = fn;
      btn.disabled = title === '单源同步' && on !== '1';
      tools.append(btn);
    }
    box.append(
      row,
      el('p', url.split('?')[0].split('#')[0], 'address'),
      el('p', state + (+n ? ` · ${format(n)} 条记录 · ${when(ts)}` : '')),
      tools,
    );
    host.append(box);
  });
  $('add').disabled = feeds.length >= 24;
}
async function refresh(full = false) {
  info = fields(await api.run('status'));
  if (!info.version || !info.mount) throw Error('管理器返回的信息不完整');
  if (full) {
    const loaded = {};
    for (const key of configKeys) loaded[key] = await api.run('get', key);
    snapshot = loaded;
    loadForms();
  }
  feeds = snapshot.sources
    .trim()
    .split('\n')
    .filter(Boolean)
    .map((v) => v.split('|'));
  const labels = {
    active: '系统视图已匹配',
    pending: '已生成 · 待重启复核',
    conflict: '可能有其他 Hosts 模块',
    missing: '未匹配系统 Hosts',
    unknown: '暂时无法核实挂载',
  };
  const desc = {
    active: '仅确认当前系统视图。自行解析域名的应用可能不遵循 Hosts。',
    pending: '文件已保存，但系统仍引用旧文件。请在方便时重启并重新核对。',
    conflict: '请检查是否启用了多个修改 Hosts 的模块。不会自动停用其他模块。',
    missing: '请检查挂载开关；官方 KernelSU 3.0 及以上需要兼容的元模块。',
  };
  set('mount', labels[info.mount] || '待确认');
  set('mountHelp', desc[info.mount] || '当前环境无法读取系统 Hosts，请检查管理器权限。');
  $('hero').classList.toggle('warn', info.mount !== 'active');
  set('version', 'v' + info.version);
  set('enabled', feeds.filter((f) => f[0] === '1').length + '/' + feeds.length);
  for (const k of ['count', 'duplicates', 'skipped']) set(k, format(info[k]));
  set(
    'result',
    {
      ok: '上次同步成功',
      failed: '上次操作失败',
      partial: '有订阅源使用缓存',
      rollback: '已回滚',
      local: '已离线应用',
      deferred: '同步已延后',
      never: '尚未同步',
    }[info.result] || '待核对',
  );
  set('message', info.message || '');
  set('framework', info.framework);
  set('attempt', when(info.last_attempt));
  set('success', when(info.last_success));
  set(
    'next',
    +info.next ? (+info.next * 1000 <= Date.now() ? '等待下次检查' : when(info.next)) : '已关闭',
  );
  $('rollback').disabled = info.backup !== '1';
  renderFeeds();
  ready = true;
}
async function saveFeeds(next) {
  const raw = next.map((f) => f.join('|')).join('\n');
  await api.run('put', 'sources', raw);
  snapshot.sources = raw;
  if ($('edit').open) $('edit').close();
  await refresh();
  toast('已保存订阅源，请同步或离线应用');
}
function openEditor(i) {
  editing = i;
  const [on, name, url] = feeds[i] || ['1', '', ''];
  set('editTitle', i === -1 ? '添加订阅源' : '编辑订阅源');
  set('editError', '');
  $('srcName').value = name;
  $('srcUrl').value = url;
  $('srcOn').checked = on === '1';
  $('edit').showModal();
}
$('saveSource').onclick = () =>
  task(async () => {
    const name = $('srcName').value.trim(),
      url = $('srcUrl').value.trim();
    if (!name || /[|\r\n]/.test(name) || !/^https:\/\/[^\s|]+$/.test(url))
      throw Error('请填写名称和有效的 HTTPS 地址');
    if (feeds.some((f, i) => i !== editing && f[2] === url)) throw Error('该地址已存在');
    const next = feeds.slice();
    next[editing === -1 ? next.length : editing] = [$('srcOn').checked ? '1' : '0', name, url];
    await saveFeeds(next);
  });
async function operate(action, n) {
  let response;
  try {
    response = await api.run(action, n);
  } finally {
    await refresh();
  }
  toast(response.trim());
}
function sync(i) {
  return task(() => operate('update', i), '正在下载和校验规则，请稍候…');
}
$('update').onclick = $('syncAll').onclick = () => sync();
$('add').onclick = () => openEditor(-1);
$('rollback').onclick = () =>
  ask('回滚到上一版？', '将交换已生成的文件和备份，不改变订阅配置。后续同步仍会使用当前配置。', () =>
    task(() => operate('rollback'), '正在回滚…'),
  );
$('lookup').onclick = () =>
  task(async () => {
    set('answer', (await api.run('lookup', $('domain').value.trim())).trim());
  });
async function replaceConfig(values) {
  const changed = [];
  try {
    for (const key of Object.keys(values)) {
      if (values[key] === snapshot[key]) continue;
      await api.run('put', key, values[key]);
      changed.push(key);
    }
  } catch (e) {
    for (const key of changed.reverse()) {
      try {
        await api.run('put', key, snapshot[key]);
      } catch {
        throw Error('部分配置未恢复，请刷新核对');
      }
    }
    throw e;
  }
  Object.assign(snapshot, values);
}
function lists(apply) {
  task(async () => {
    await replaceConfig({ white: $('white').value, black: $('black').value });
    if (apply) await operate('apply');
    else toast('已保存，应用或同步后更新规则');
  }, '正在保存名单…');
}
$('saveLists').onclick = () => lists(false);
$('apply').onclick = () => lists(true);
$('mode').onchange = modeChanged;
$('saveTime').onclick = () =>
  task(async () => {
    if (!$('clock').value) throw Error('请填写有效时间');
    const [h, m] = $('clock').value.split(':').map(Number);
    const settings = `mode=${$('mode').value}\nhour=${h}\nminute=${m}\nweekday=${$('weekday').value}\ninterval=${$('interval').value}\nwifi=${+$('wifi').checked}\n`;
    await replaceConfig({ settings });
    await refresh();
    toast('更新计划已保存');
  });
function sheet(title, text, importing = false) {
  set('sheetTitle', title);
  set('sheetError', '');
  $('sheetText').value = text;
  $('sheetText').readOnly = !importing;
  set('sheetOk', importing ? '导入并替换' : '全选文本');
  $('sheetOk').onclick = importing
    ? importText
    : () => {
        $('sheetText').focus();
        $('sheetText').select();
      };
  $('sheet').showModal();
}
function importText() {
  task(async () => {
    const parsed = JSON.parse($('sheetText').value),
      values = {};
    if (parsed.format !== 'FuckAd/2' || !configKeys.every((k) => typeof parsed[k] === 'string'))
      throw Error('不是有效的 FuckAd 2 配置');
    for (const key of configKeys) values[key] = parsed[key];
    await replaceConfig(values);
    $('sheet').close();
    await refresh(true);
    toast('配置已导入，请重新同步');
  });
}
$('logBtn').onclick = () =>
  task(async () => sheet('最近日志', (await api.run('get', 'log')) || '暂无记录'));
$('export').onclick = () =>
  sheet('备份 · 仅已保存的配置', JSON.stringify({ format: 'FuckAd/2', ...snapshot }, null, 2));
$('import').onclick = () => sheet('粘贴备份 · 将覆盖现有配置', '', true);
for (const b of document.querySelectorAll('[data-close]'))
  b.onclick = () => {
    if (!locked) b.closest('dialog').close();
  };
for (const b of document.querySelectorAll('[data-page]'))
  b.onclick = () => {
    document.querySelectorAll('[data-page]').forEach((v) => v.removeAttribute('aria-current'));
    b.setAttribute('aria-current', 'page');
    document.querySelectorAll('section').forEach((s) => (s.hidden = s.id !== b.dataset.page));
    window.scrollTo(0, 0);
  };
function start() {
  $('unavailable').hidden = api.available();
  if (api.available()) task(() => refresh(true));
}
$('reload').onclick = () => (ready ? ask('重新读取配置？', '当前未保存的编辑将丢失。', start) : start());
start();
