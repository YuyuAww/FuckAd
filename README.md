# FuckAd 2.0

适用于 Android 的 Systemless Hosts 去广告模块。使用框架挂载 `system/etc/hosts`，不改系统分区，不占 VPN，不启动 HTTP 服务。一个安装包，支持手动操作、低频定时检查和离线 WebUI。

**当前为本地开发候选版。** 刷入前请备份旧配置。新生成的文件不一定已经挂载；请分别查看「同步记录」与「系统视图」。

## 安装与升级

1. 选择为管理器构建的 `FuckAd-2.0.0.zip`，不要把 GitHub 的 Source code ZIP 当作安装包。可将 ZIP 与 `.zip.sha256` 放在同一目录执行 `sha256sum -c FuckAd-2.0.0.zip.sha256`。
2. 升级前保存 `/data/adb/modules/FuckAd/` 下的 `source.ini`、`whitehosts.ini`、`blackhosts.ini`。避免同时启用多个挂载 hosts 的模块。无需修改其他模块或关闭 SELinux。
3. 在 Root 管理器中安装并按其提示重启。首次配置只打开秋风广告源，保留原项目三条本地黑名单与十条白名单。首次启动网络可用时尝试同步，断网保留基础规则并重试。
4. 打开 WebUI，或使用模块「操作」按钮立即同步。如果管理器没有原生 WebUI，可直接用下面的命令。功能不依赖额外 App。

| 框架 | 运行前提 |
|---|---|
| [Magisk](https://topjohnwu.github.io/Magisk/guides.html) | 需要模块挂载；v28+ 可使用动作按钮。界面可用支持 KernelSU JS 桥的第三方宿主，如 [MMRL](https://github.com/MMRLApp/MMRL)。 |
| [官方 KernelSU](https://kernelsu.org/zh_CN/guide/module.html) | 3.0 起挂载 `system/` 需兼容的元模块，例如 meta-overlayfs。脚本能运行不等于已挂载。 |
| [APatch](https://apatch.dev/zh_CN/apm-guide.html) | 依据版本及设置启用兼容的挂载方式。可使用支持 `ksu.exec` 的内置 WebUI。 |

需要框架 BusyBox（包括 `ash`、`flock`、`awk`、`sha256sum` 和支持 `-d` 的 `date`）。优先使用系统 `/system/bin/curl`，否则检查随包的 Android ARM64 动态 curl，详见 `bin/NOTICE.txt`。无兼容下载器、系统证书不受信任或网络不可达时保留旧规则，不降级到 HTTP 或跳过证书验证。其他 ABI 依赖系统 curl。不同分支、版本、机型的挂载行为须单独验证。

### 从 1.x 迁移

保留 `id=FuckAd`。安装时仅在尚无 2.x 配置且旧文件可读时自动迁移，保留原始 `backup/*.ini.v1`，冲突域名列入 `backup/conflicts.txt`。无法读取旧目录时请从备份人工导入。旧列表中非 HTTPS、重复或超限条目不会自动启用。已知纯 GitHub IP 映射源保留为停用，混合源只取拦截行。自定义纯映射源应手动停用。配置一旦迁移，修改旧 ini 不再生效。

## 使用

- **概览**：核对当前文件是否一致，查看最近尝试、最近一次完整成功、下次计划、日志和回滚。回滚交换前一版生成文件，**不会恢复配置或订阅缓存**。若需暂停自动应用，先关闭定时。
- **订阅**：添加、启停或单独更新。更改源后请完整同步。单源更新仍需要其他启用源已有可用缓存；只更新目标源，不重置全量计划。删除源时清理该源的缓存。
- **规则**：每行一个完整域名，无通配符。系统保留项 > 用户白名单 > 用户黑名单 > 订阅。保存配置后同步或「保存并离线应用」。明确关闭所有源时，离线应用只生成本地名单。查询针对生成文件，不代表应用实际 DNS 行为。
- **计划**：默认本地时间周日 12:30，也可每天、每隔 6/12/24 小时或关闭。仅 Wi-Fi 限制同时作用于手动更新，无法识别默认网络（包括部分 VPN/ROM）时延后。配置导出为文本，可能含私人订阅地址，请勿公开。

### 状态说明

更新先获取进程锁，独立下载、解析和校验每个源，必要时使用该 URL 最近一次有效缓存。全部请求失败、缺少所需缓存、校验失败或无法安全写入时，不替换原文件。部分成功使用缓存时显示提示并退避重试。完整更新成功后才刷新「完整成功」时间。无变化不重复替换目标文件。

`active` 仅表示当前运行环境可见的 `/system/etc/hosts` 与模块文件一致。绑定挂载可能继续引用旧文件，更新后显示 `pending` 时请在方便时重启，再次核对。`missing` 意味着当前不一致，检查元模块和挂载开关；`conflict` 表示同时发现其他 hosts 模块；`unknown` 表示无法读取系统文件。本模块不会尝试强行重挂载、自动重启设备或跨应用清理 DNS 缓存。自带 DNS、DoH 或直接请求 IP 的应用可能不遵守 Hosts。

脚本通过私有 `crond` 每 5 分钟检查是否到期，未能启动或通过首次回调检查时切换到 300 秒休眠循环。使用本地墙钟和持久化记录，重启或休眠错过计划会补一次，不保证准点、不强唤醒；失败重试间隔为 15、30、60、120 分钟，之后上限为两小时。关闭计划不会再自动下载，但仍有低频计划检查。更新期间其他写操作会提示稍后重试。

### 规则范围与限制

- 支持标准 Hosts 中的 `0.0.0.0`、`127.0.0.1`、`::`、`::1` 拦截行和纯域名列表。兼容多别名、末尾点、大小写、行尾注释、BOM、CRLF 和末行无换行。仅支持 ASCII 域名（国际化域名须转为 Punycode）；不是 Adblock 或 DNS 重写引擎。
- 始终保留 IPv4/IPv6 localhost；每个被拦截域名生成一对 IPv4/IPv6 记录。首页显示唯一域名数，源卡片显示去重前的记录数。无效项和普通 IP 映射计入跳过记录。
- 最多 24 个 HTTPS 源；单份配置最多 48 KiB；每源下载最多 12 MiB、50 万条解析记录，连接超时 10 秒，单源总超时 60 秒。旧缓存至少 100 条时拒绝比原来减少超过一半的结果。全部订阅合并前最多 70 万条或 24 MiB。大列表会显著增加排序内存和系统解析开销。

## 配置与排查

持久化目录为 `/data/adb/fuckad/`。`config/` 保存用户配置，`cache/` 分源存储，`backup/` 存放上一版及旧配置，`state/` 为状态和升级镜像，`logs/update.log` 为限量日志。不要在更新时直接改文件。卸载前请导出配置；卸载脚本只清理本模块私有目录。若恰逢更新被锁定，将保留数据而不是强删。

以下命令在设备 Root shell 下手动使用：

```sh
API=/data/adb/modules/FuckAd/scripts/api.sh
sh "$API" status         # 实际挂载、规则数、时间戳和各源状态
sh "$API" get log        # 最近 100 行
sh "$API" get settings   # 查看计划
sh "$API" update         # 完整同步
sh "$API" update 1       # 同步第一条源，其余用缓存
sh "$API" apply          # 仅使用本地名单和缓存重新生成
sh "$API" rollback       # 交换上一版与当前文件
```

配置文件 `sources.list` 格式为 `1|名称|https://example.org/hosts`（0 停用），黑白名单为 `blacklist.txt`、`whitelist.txt`。`settings.conf` 格式见 [默认配置](defaults/settings.conf)，星期日为 0。`put settings|sources|white|black` 后接**整份**配置 UTF-8 Base64（空配置用 `-`），`lookup` 后接单个域名的 Base64。建议通过 WebUI 修改。仅使用可信订阅，日志不打印完整 URL。

## 开发与验证

依赖 Python 3、BusyBox、Node.js 18+、unzip、sha256sum。离线测试在隔离副本运行，使用本地模拟下载器，不读取设备真实模块数据。

```sh
sh tools/verify.sh
python3 tools/build.py --tag v2.0.0
```

`dist/` 包含安装 ZIP、ZIP 校验文件、包内文件清单 `MANIFEST.sha256`、候选 `update.json`。相同环境连续构建比对一致，脚本末尾应显示 `REPRODUCE_OK`。可选 UI 交互测试使用临时安装的 jsdom：

```sh
tmp=$(mktemp -d)
npm install --prefix "$tmp" --ignore-scripts jsdom@26.1.0
NODE_PATH="$tmp/node_modules" node tests/ui.js
```

仓库根 `update.json` 始终代表已发布版本，不指向未发布 ZIP。正式发布流程要求新标签与 `module.prop`、变更日志一致，版本码递增。先测试构建，上传后重新下载核验，最后才更新 main 的 OTA 元数据。受保护分支仍需相应仓库权限。

## 致谢

感谢酷安网友老时光_0、[秋风广告规则](https://github.com/TG-Twilight/AWAvenue-Ads-Rule)、[10007](https://github.com/lingeringsound/10007_auto)、[AdHosts](https://github.com/samyansan/AdHosts)、[AD886](https://github.com/qq5460168/AD886)、[SMAdHosts](https://github.com/2Gardon/SM-Ad-FuckU-hosts)。订阅内容由上游维护，遵循各自许可；本项目代码使用 [Apache-2.0](LICENSE)。
