---
name: litiaotiao-rule-adder
description: 给安卓「李跳跳 2.6」增加、修改、排查自定义跳过规则（弹窗、开屏、按钮），并处理规则导入导出与备份。当需要给某个 App 加一条点击规则、规则没生效要定位原因、或要读写李跳跳规则库时使用。依赖 ADB 连接手机。
---

# 李跳跳规则维护

## 能做什么

- 给任意 App 加一条「出现 A 就点 B」的弹窗规则
- 读出某个 App 现有规则，改完再写回
- 排查规则为什么不生效
- 通过剪贴板通道导出、恢复整份规则

## 前置条件

- adb 可用，adb devices 显示 device（默认取 %USERPROFILE%\tools\platform-tools\adb.exe，可用 -Adb 指定或装进 PATH）
- 手机已开 USB 调试并授权
- 李跳跳无障碍服务在运行，settings get secure enabled_accessibility_services 里应含 hello.litiaotiao.app/.LttService

## 最快路径：用脚本

    powershell -ExecutionPolicy Bypass -File .\scripts\Add-LttRule.ps1 -Package com.taou.maimai -Id adshow_close -Action adshow_close

脚本流程：打开李跳跳 → 导出当前全部规则 → 找到目标 App 的键 → 合并新规则 → 只写回这一条键 → 重新导出校验 → 把最新规则写回 litiaotiao_rules.json。

参数：

- -Package 目标 App 包名，必填
- -Id 触发条件，必填
- -Action 点击目标，默认与 -Id 相同
- -Times 同一控件最多点几次，默认 1；反复出现的广告可设 5 到 10
- -NoVerify 跳过导入后的回读校验

## 手动流程

1. 打开李跳跳，主页点「更多」
2. 右上角三个点，里面是「导入规则」和「导出规则」
3. 导入：把 JSON 粘进输入框，点「保存」
4. 导出：把全部规则写进剪贴板，提示「已导出到剪贴板」

## 规则格式

存储键是 String.valueOf(包名.hashCode())，值是该 App 的规则对象：

    {"popup_rules":[{"id":"adshow_close","action":"adshow_close"}]}

导入时传只含该键的数组：

    [{"-1431590866":"{\"popup_rules\":[{\"id\":\"adshow_close\",\"action\":\"adshow_close\"}]}"}]

## 导入是增量，但同键整体覆盖

导入实现是遍历数组，每个元素取第一个键，调用 mmkv.e(key, value)。

- 数组里没出现的键完全不动，所以只填一个键不会影响其它 App
- 同一个键是整体覆盖，必须把该键原有字段一起带上，否则会丢掉 click_way 等设置
- 脚本会先读手机上的当前值再合并，不要手写整个值

## 匹配语义

- id 命中：控件资源名（去掉包名前缀）全等；否则比文本和描述，等号开头全等，加号开头前缀，减号开头后缀，其余为包含
- 多个条件用 & 连接，必须全部命中
- action 走同一套匹配，命中的控件被点击；GLOBAL_ACTION_BACK 表示返回，x:123y:456 表示坐标点击
- 只有当前前台包名等于目标包名时才生效

## 定位控件

    adb shell uiautomator dump /sdcard/ui.xml
    adb pull /sdcard/ui.xml

看 resource-id 里 id/ 后面的部分、text、content-desc、bounds。优先用资源名。

## 验证

1. 脚本默认回读校验，确认该键已更新
2. 真机验证：adb shell am force-stop 包名，再打开，等弹窗出现看是否被点掉
3. 广告有频次上限，短时间反复冷启动可能不复现，没观察到不等于规则失效

## 回滚

把该键改回原值再导入。例如脉脉：

    [{"-1431590866":"{\"click_way\":2147483647,\"filter_young_popups\":false}"}]

或删掉 popup_rules 字段。只动这个键。

## 踩过的坑

### PowerShell 与脚本

1. .ps1 必须是 UTF-8 带 BOM。Windows PowerShell 5.1 会按系统编码读脚本，没有 BOM 时中文变成乱码，直接报 Unexpected token。用 pwsh 7 运行可绕开，但发布给别人时仍然要带 BOM。
2. 不要在脚本顶层设置 ErrorActionPreference = Stop 之后直接调用 adb。adb 和 monkey 会往 stderr 写东西，PowerShell 会包成 NativeCommandError 并当成终止错误，脚本在第一次启动 App 时就挂。
3. 2>$null 不能解决问题，它同样产生错误记录。正确做法是临时把 ErrorActionPreference 设成 Continue 再把 2>&1 的结果丢进 Out-Null。
4. 修改脚本后如果用了会重写文件的工具，BOM 可能被抹掉，改完要复查首三字节是不是 239,187,191。

### 界面自动化

5. 导入框弹出后会拉起软键盘，窗口被顶起，dump 里拿到的按钮坐标已经过期，直接点会点在键盘上。先按 BACK 收起键盘，再重新 dump 取坐标。
6. 判断键盘是否弹出可以看 dumpsys input_method 里的 mInputShown=true，不要盲目发 BACK，键盘没开时 BACK 会把对话框关掉。
7. 点按钮后要复查对话框是否真的关闭，没关就重试。软键盘收起的瞬间布局还会跳一次。
8. uiautomator dump 能扛住 5 万字符的文本，但导出一次 dump 文件约 65 KB，读回来要 1 到 2 秒，脚本里要留等待。
9. 李跳跳主界面点「更多」之后，页面标题也叫「更多」，找控件时不能用文字判断当前位置，要用右上角 content-desc 为「更多选项」的按钮来确认已经在更多页。
10. 校验规则时只读不写，读完点「算了」取消；点「保存」会把当前输入框内容当成规则导入。

### 剪贴板

11. Android 10 以后后台读剪贴板受限，adb shell cmd clipboard 在新系统上直接返回 No shell command implementation，service call clipboard 也不可靠。可行做法是把内容粘进导入框，再用 uiautomator dump 把文本读出来。
12. 导出走的是系统剪贴板通道。经微信、QQ、输入法剪贴板历史中转会被截断，这也是「导出规则不全」的常见原因，不是李跳跳本身的限制。
13. 脚本会覆盖系统剪贴板内容，跑之前提醒一下当前剪贴板里有用的东西。

### 规则本身

14. 导出的数组不只是规则，还包含全局设置键（如 whitelist_all_apps、toast_text）。不要整包改完再灌回去。
15. 同一个键整体覆盖，手写回滚时漏掉 click_way 会把这个 App 的手势点击设置清掉。
16. 键是包名 hashCode，可能是负数，例如脉脉是 -1431590866。换包名（国内版、国际版）要重新算，规则不通用。
17. times 默认 1，同一个控件实例只处理一次。弹窗反复出现时需要调大，否则第二次就不点了。
18. 文本条件是包含匹配，不是全等。写「广告」会命中所有含这两个字的控件，容易误点，能写资源名就别写文本。

### 数据访问

19. 李跳跳是 release 包，run-as 直接报 package not debuggable，没有 root 也进不去 /data/data，所以只能走界面和剪贴板，不要指望 pull 数据库。
20. adb backup 在 Android 12 以后对新版本 targetSdk 的 App 基本失效，不要把它当备份手段。

### 需要重新分析 APK 时

21. jadx 1.4.7 的启动脚本带 -XX:MaxRAMPercentage，Java 8u163 不认这个参数，会报 Could not create the Java Virtual Machine。把 DEFAULT_JVM_OPTS 改成 -Xms128M -Xmx1536M 即可。
22. 内置规则在 assets/t86 和 assets/tarm 里，是加密或压缩过的数据，直接读是乱码；运行时和用户规则在 MMKV 里合并。

## 案例：脉脉小广告

- 弹窗根节点 com.taou.maimai:id/adRootCl，关闭按钮 com.taou.maimai:id/adshow_close
- 键 -1431590866，写入 {"popup_rules":[{"id":"adshow_close","action":"adshow_close"}]}
- 该广告有频次限制，加完后连续冷启动多次都没复现，隔一段时间才再次出现
