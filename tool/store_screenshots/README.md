# 应用商店截图

一条命令截出全部原始截图：英文、简体中文 × iPhone 18 Pro、iPad 13"、iPhone Duo 外屏和内屏。
只出纯截图，不加文案和边框。所有内容都是自制的演示数据，不登录任何账号。

## 截图要求

- **资源库必须混合四种来源**：本地、共享、播客、网盘合集都要有，首屏就能看到四种标签，不能全是本地。来源在 `content.json` 的 `source` 里设置。
- 封面和图标全部加载完再截，不能出现本该有封面却显示默认图标的画面。
- 内容要充实，不能空荡荡；不能有报错、加载中或多余的系统横条。
- 教程录屏用的是同一套数据，改了数据要两边一起更新。

## 截哪些屏

| 序号 | 屏幕 | 说明 |
| --- | --- | --- |
| 01 | 资源库 | 10 个合集，含本地、共享、播客和网盘四种来源 |
| 02 | 学习计划 | 首次学习已完成 3/4 |
| 03 | 学习页 | 今日时长、本周图表、待复习 |
| 04 | 逐句精听 | 点「听不太懂」后的解析、翻译、意群 |
| 05 | 难句跟读 | 录音中 |
| 06 | 段落复述 | 录音中，仅可见词 |
| 07 | 收藏 | 词汇列表 |
| 08 | 闪卡 | 单词背面和 AI 查词 |
| 09 | 随心听 | 视频和字幕列表 |
| 10 | 学习日历 | |
| 11 | 逐句精听（横屏） | 仅 iPad，左右分栏 |

App Store 每种尺寸最多放 10 张，iPad 有 11 张，要挑掉一张。
设备和尺寸在 `shoot.py` 的 `DEVICES` 里，加机型就加一行（如 18 Pro Max：`iPhone-18-Pro-Max`，1320×2868）。

## 准备（每台电脑一次）

- 工具：Xcode 27.2+、Flutter、ffmpeg、Google Chrome（渲染封面）、Maestro（装在 `~/.maestro`）。
- 模拟器运行时：`xcodebuild -downloadPlatform iOS -architectureVariant arm64`。
  - 会先后下载两份，各约 8 GB：通用版和 iPhone Duo 专用版（版本号以 `s` 结尾）。
  - 先下到系统盘。如果下完报 `Cannot open source file without following a symlink`，手动导入即可：
    `xcrun simctl runtime add /System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime/<哈希>.asset/AssetData/Restore/<文件>.dmg`
- 给终端授予「辅助功能」权限：展开 iPhone Duo 只能点 Device Hub 窗口里的按钮，由 `duo_posture.applescript` 完成。
  Device Hub 里要选中 “Shot iPhone Duo”，窗口标题含 iPhone Duo 才找得到。
  Device Hub 有时进程还在但没有窗口（报「不能获得 window 1」），先强制退出它，再重跑；仍没有窗口时手动打开一次。

## 步骤

在 App 仓库根目录执行，`WORK` 是放中间文件的目录，不要放在仓库里。

```bash
WORK=/path/to/work
OUT=/path/to/output

# 1. 语音、封面、短视频（文案或插画变了才需要重做）
python3 tool/store_screenshots/build_media.py "$WORK/media"

# 2. 截图专用包：在源码副本上打补丁再构建，补丁不进仓库
rsync -a --exclude build --exclude .dart_tool --exclude .git ./ "$WORK/app/"
(cd "$WORK/app" \
  && patch -p1 < tool/store_screenshots/screenshot_build.patch \
  && mkdir -p build/ios/SourcePackages build/macos/SourcePackages \
  && flutter build ios --simulator --debug --dart-define-from-file=.dev.env \
       --dart-define=DISTRIBUTION_CHANNEL=app_store --dart-define=STORE_SCREENSHOTS=true)

# 3. 演示数据：日期都相对当前时间，每次截图前重新生成
for l in en zh; do
  FIXTURE_OUT="$WORK/fixture-$l" FIXTURE_MEDIA="$WORK/media" FIXTURE_LOCALE=$l \
    flutter test tool/store_screenshots/build_fixture_test.dart
done

# 4. 截图
python3 tool/store_screenshots/shoot.py \
  --app "$WORK/app/build/ios/iphonesimulator/Runner.app" --fixtures "$WORK" --out "$OUT"
```

只重截一部分：`--device iphone --locale zh --only 05 06`。
输出在 `$OUT/<语言>/<设备>/<序号-屏幕>.png`，脚本会核对尺寸、去掉透明通道；不合规或导航失败的会在最后列出。
**截完要逐张看一遍**：脚本只保证走到了对应的页面，不检查画面内容。

## 截图包和正式版的差异

`screenshot_build.patch` 只影响截图专用包：

- 模拟器没有音频输出设备，播放器改用空输出，播放进度才会走。
- 不登录也能点「听不太懂」，并从预置缓存显示 AI 查词；画面与登录用户看到的一致。

翻译、意群、解析和查词的内容写在 `content.json`，由 `build_fixture_test.dart` 写进本地缓存。

## 容易踩的坑

- 同一时间只能开一台截图模拟器，否则 Maestro 会连错设备。脚本会自动关掉其他 “Shot” 开头的模拟器，别的要自己关。
- 共享合集和播客的封面由 `shoot.py` 在本机 8910 端口提供，端口被占用时脚本会直接报错。
- 脚本安装 App 时会把播客和网盘合集标记为刚刷新过；去掉这一步，超过一小时的数据会显示「刷新失败」。
- 学习页出现新的运营横幅时，把它的 id 加进 `simulator.py` 的 `BANNERS`。
- 新增功能引导时，把名字加进 `simulator.py` 的 `GUIDE_FLOWS`。
- iPhone Duo 展开后 Maestro 点不到内屏，所以脚本先在外屏导航，再展开截图；重启模拟器后会恢复成合上。
- 界面文案改了，要同步改 `shoot.py` 的 `LABELS`。
- 新装运行时后第一次启动模拟器可能超时，脚本会自动重试。
