# 李跳跳 2.6 规则引擎笔记

来源：反编译 hello.litiaotiao.app 2.6 的 base.apk，主要类 f2.d1、f2.z0、f2.g0、hello.litiaotiao.app.b、LttService。

## 存储

- 用户规则：默认 MMKV 实例，键是 String.valueOf(packageName.hashCode())，值是 JSON 字符串
- 内置与云端规则：MMKV.h("litiaotiao.mmkv.me")，同样用包名 hashCode 作键
- 读取时两者合并，d1.g(pkg) 等于 p(内置, 自定义)，数组字段做拼接
- d1.k(pkg) 只读用户规则，d1.s(pkg, json) 只写用户规则

## 应用级字段

| 字段 | 含义 |
| --- | --- |
| ltt_service | 该 App 总开关，缺省取 whitelist_all_apps 的反值 |
| click_way | 点击方式，2147483647 表示关闭手势点击，走无障碍点击 |
| popup_rules | 弹窗规则数组 |
| filter_young_popups | 附加的青少年模式过滤 |
| search_times_popup、search_interval_popup、delay_popup | 扫描次数、间隔默认 200ms、延时 |

## 弹窗规则

    {"id":"a&b","action":"c","times":1}

- id 按 & 拆成多个条件，必须全部命中
- action 是点击目标
- times 同一控件最多处理次数，默认 1

## 匹配器

对每个可见控件依次判断：

1. viewIdResourceName 按斜杠拆分取后半段，与条件全等则命中
2. text 上，等于号开头全等、加号开头前缀、减号开头后缀，其余包含
3. contentDescription 同上
4. 条件形如 l,t,r,b 时按坐标匹配，可再加 ,1 或 ,0 表示 checked 状态

action 为 GLOBAL_ACTION_BACK 时执行全局返回，为 x:123y:456 时按坐标点击。

## 搜索流程

LttService.d.d(root) 从当前窗口根节点深度优先遍历，逐个匹配 id 条件，命中一个就从待匹配列表移除，列表清空后返回收集到的节点。随后在节点范围内找 action 命中的控件并点击，失败再尝试点可点击祖先或坐标。

## 导出与导入实现

- 导出：mmkv.allKeys() 全量遍历，逐键包成 {"键": 值} 放进数组，整体写剪贴板
- 导入：解析数组，每个元素取第一个键，字符串用 mmkv.e(key, value)，布尔用 mmkv.f(key, value)
- 因此导入是按键盘 upsert，天然增量；同键整体覆盖

## 踩坑

- 导出包含设置项，不是纯规则清单，别整包改
- 键是包名 hashCode，换包名要重新算
- 广告有频次上限，验证时可能几次冷启动都不出现
- Android 10 以后后台读剪贴板受限，cmd clipboard 通常不可用；这里改成粘到导入框再用 uiautomator dump 读出文本
- times 默认 1，同一控件实例只处理一次，反复出现的弹窗可调大

## 读取手机上的规则（没有 root 时）

李跳跳是 release 包，未 root 的设备读不到 /data/data/hello.litiaotiao.app，run-as 直接失败，adb backup 在 Android 12 以后对新 targetSdk 的 App 也不可用。可行路径只有两条：

1. 界面导出到剪贴板，再用导入框粘回来，uiautomator dump 读出文本
2. 自己写无障碍服务或 Root 环境直接读 MMKV

第一条已经脚本化：菜单「导出规则」→ 菜单「导入规则」→ 点输入框 → keyevent 279 粘贴 → dump 取 EditText 的 text → 点「算了」取消。

## 重新反编译 APK

    adb shell pm path hello.litiaotiao.app
    adb pull <path> lt.apk

用 jadx 1.4.7（需要 Java 8 以上）。它的启动脚本默认带 -XX:MaxRAMPercentage=70.0，Java 8u163 会直接报 Could not create the Java Virtual Machine，把 DEFAULT_JVM_OPTS 换成 -Xmx1536M 即可。

关键类：

| 类 | 作用 |
| --- | --- |
| f2/d1 | 存储键计算、规则加载、路径与工具方法 |
| f2/z0 | 单条弹窗规则的数据结构 |
| f2/g0 | 规则执行器，负责匹配和点击 |
| hello/litiaotiao/app/b | 各类匹配器实现 |
| hello/litiaotiao/app/LttService | 无障碍服务主流程 |
| hello/litiaotiao/app/MoreActivity | 导入导出菜单 |

## 内置规则

assets/t86 与 assets/tarm 是内置规则数据，体积约 279 KB 和 222 KB，内容是加密或压缩后的数据，直接解压读不出明文。运行时从 MMKV.h("litiaotiao.mmkv.me") 读，与用户规则按数组拼接合并。

## 已知限制

- 规则只能按包名生效，同一 App 的多个包名要分别写
- id 条件之间是 AND，控件可以在同一窗口的不同节点上
- 点击失败时会退化为点击可点击祖先，再退化为坐标点击，坐标准确性依赖屏幕分辨率
- 弹窗广告普遍有服务端频次控制，加完规则后不一定马上能复现
