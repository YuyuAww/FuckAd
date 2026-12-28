# Executed by the framework installer. Do not change webroot labels recursively.
SKIPUNZIP=0
ui_print '- FuckAd 2.0 · 初始化及迁移用户配置'
for path in "$MODPATH"/*.sh "$MODPATH"/scripts/*.sh "$MODPATH/bin/curl"; do
    set_perm "$path" 0 0 0755
done
sh "$MODPATH/scripts/api.sh" install || abort '配置迁移失败或同步正在执行，请检查后重试'
set_perm "$MODPATH/system/etc/hosts" 0 0 0644 u:object_r:system_file:s0
ui_print '- 升级请检查旧订阅、白名单及日志，纯 IP 映射不再生效'
ui_print '- 官方 KernelSU 3+ 通过 system 挂载需要兼容元模块'
ui_print '- 重启后可在 WebUI 或操作日志中核对状态'
