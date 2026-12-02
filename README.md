# litiaotiao-rule-adder

给安卓「李跳跳 2.6」加自定义跳过规则的小工具，附带规则引擎的逆向笔记。

## 安装

把整个目录放到 Codex 的 skills 目录：

    C:\Users\<你的用户名>\.codex\skills\litiaotiao-rule-adder

或直接在本地当普通脚本用。

## 用法

    powershell -ExecutionPolicy Bypass -File .\scripts\Add-LttRule.ps1 -Package com.example.app -Id 控件id -Action 点击目标

参数说明、匹配语义、手动导入导出流程见 SKILL.md，逆向细节见 reference/rule-engine.md。

## 注意

- 只改目标 App 对应的那一个键，其它规则不受影响
- 需要手机开 USB 调试并授权 adb
- 脚本文件必须保持 UTF-8 带 BOM
- 个人使用，与李跳跳官方无关

## 规则备份

rules/litiaotiao_rules.json 是从李跳跳导出的完整规则快照，共 332 条，包含各 App 的自定义规则和全局开关。
恢复时打开李跳跳 → 更多 → 右上角三个点 → 导入规则，把文件内容整体粘贴进去保存即可。
