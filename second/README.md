# 二代 · Android 与 Mac 显示和声音

本地测试环境为 Apple Silicon、Android Emulator 33.1.1、Android 4.1.2 ARMv7。安卓负责运行游戏，Mac 窗口负责绘制、键盘和声音。高清模式保留原像素比例，内部画面为 400×240。

## 准备

1. 安装 Apple Command Line Tools、可用的 `/usr/bin/python3` 与 pip、OpenSSL、Java 17。需要时用 `JAVA_HOME` 指向 Java 17。
2. 准备独立的 [Android SDK](https://developer.android.com/studio) 目录，包含 platform-tools、[模拟器](https://developer.android.com/studio/emulator_archive) macOS arm64 33.1.1（9529220）和 Android 4.1.2（API 16）默认 armeabi-v7a 镜像修订版 6。其他版本尚未验证。不要把个人安卓虚拟设备或数据盘放进项目。
3. 在 `second/inputs/` 放入自己的 `WildFrontier2.apk` 和 [Apktool 3.0.3](https://github.com/iBotPeaches/Apktool/releases/tag/v3.0.3) 的 JAR 文件。JAR 重命名为 `apktool.jar`。

| 输入 | SHA-256 |
| --- | --- |
| WildFrontier2.apk | `06e345090a7bec3b0036492466022804a46064981f0e4649c1451a7c1cbf20e5` |
| apktool.jar | `dbf930b076c6b9be08d57c449cacefc3bdd6b71ebd59b3066fc0e1f5b14f9423` |

从仓库根目录进入二代目录，把环境变量设为这套 SDK 的绝对路径。脚本在 `work/sdk` 创建本地链接，后续复用该目录。构建会将 Python 依赖安装在 `work/pixel/packages`。

```sh
cd second
export WF2_SDK="$HOME/Library/Android/sdk"
bash build.sh
./Play.command
```

SDK 目录中应有以下文件。

```text
emulator/emulator
emulator/lib/emulator_controller.proto
platform-tools/adb
system-images/android-16/default/armeabi-v7a/system.img
```

## 构建选项

| 命令 | 效果 |
| --- | --- |
| `bash build.sh` | 使用原韩文输入，保留原商店 |
| `bash build.sh --gold` | 启用离线金币商店，28 种商品每件 1 金币 |
| `bash build.sh --zh` | 使用已有的配套简中包与字形表，可以同时指定 `--gold` |
| `./Play.command --sharp` | 使用普通整数倍像素窗口，保留声音和键盘 |

简中选项还需要自己已有的 `inputs/WF2-ZH-Full.apk` 和 `inputs/glyphs.json`。只支持 [prepare.py](prepare.py) 中列出的校验值。仓库不含完整汉化文本，单独使用韩文原包会保留韩文。

## 首次进入游戏

- 如果出现白底的「안내 / Touch the Screen」，点一下画面，关闭窗口，待模拟器退出后再次运行。只需重启虚拟设备。
- 点击标题。认证提示选择右侧「아니오（N）」并再点一次确认。主菜单左上「시작하기」进入游戏。
- 移动用 WASD 或方向键。J 或空格用于攻击、交谈。K、U、L、I、O、P 或 1–6 使用技能，Q 切换快捷栏，M 打开菜单，X 返回，V 存档。看到保存成功再退出。
- ⌘E 在高清与原始像素之间切换，⌘0 适合屏幕，⌘F 全屏。游戏设置「환경설정」内可以分别打开音乐和音效。保持启动终端开启。
- 原声由 Mac 根据本地游戏发出的编号播放。只在本机使用 `WF2Sound` 标记的事件。单独把构建产物装到手机上无法获得这套 Mac 显示和音频功能。

## 环境与备份

专用模拟器使用 `WF2Mac`，端口为 5147、5576 和 18576。启动脚本限制模拟器的外网访问，并在虚拟设备中使用与原韩文版本匹配的运营商设置。不会更改 Mac 系统音量。

关闭游戏后备份 `work/home/.android/avd/` 和 `work/signing/`。前者有角色数据，后者为首次构建生成的本地签名。保留原签名才能覆盖更新。不要上传这两处内容。运行日志位于 `logs/`。

## 验证范围

测试过从原韩文 APK 构建，以及金币版在空白数据盘上的安装、首次重启、标题、菜单输入和音频事件。声音测试覆盖 96 段非静音采样。源码测试不用游戏文件。未覆盖所有机型、长时间运行和完整剧情。
