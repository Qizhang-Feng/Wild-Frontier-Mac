# Wild Frontier Mac ｜ 荒凉国度

[![Source checks](https://github.com/Qizhang-Feng/Wild-Frontier-Mac/actions/workflows/source.yml/badge.svg)](https://github.com/Qizhang-Feng/Wild-Frontier-Mac/actions/workflows/source.yml)

在 Apple Silicon Mac 上使用自己持有的《荒凉国度》一代或二代。两个版本独立构建，可以只选其中一个。仓库仅提供兼容工具，不包含游戏本体、原厂源码、完整译文或美术音频资源。

Independent, unofficial compatibility tools for Wild Frontier I and II on Apple Silicon. Bring your own matching game package. The repository contains build tools and emulator adaptations only. No game downloads are performed.

| 选择 | 本地输入 | 主要功能 |
| --- | --- | --- |
| [一代 · 构建指南](first/README.md) | iOS 1.01 中文 IPA | touchHLE 补丁、横屏、中文输入显示、键盘、帮助页和战斗音频修复 |
| [二代 · 构建指南](second/README.md) | Android 韩文 APK | 独立安卓环境、键鼠、Metal 像素增强、原声播放和可选简中输入 |

两代都可以选装离线金币商店。无需连接旧游戏服务器。游戏、模拟器、工具链和构建产物不会随仓库发布。

## 开始使用

在原生 arm64 终端准备 Apple Command Line Tools、Git 和 Python 3。下载代码后，按照所选版本的构建指南准备依赖和输入文件。

```sh
git clone https://github.com/Qizhang-Feng/Wild-Frontier-Mac.git
cd Wild-Frontier-Mac
mkdir -p first/inputs second/inputs
```

构建脚本先校验输入。不同版本的程序布局可能不同，校验失败时请先核对文件版本。输入文件放在各自的 `inputs/`，输出、个人签名和存档保存在 `work/`。启动新构建会使用独立进度，已有玩家可以继续使用旧目录。

## 开发和验证

无需安装游戏即可运行以下检查。测试会检查提交文件范围、脚本语法、补丁结构、错误输入、压缩往返，并在 Mac 上用合成音频验证混音和切歌。

```sh
python3 -B tools/audit.py
python3 -B -m unittest discover -s tests -v
```

提交前请阅读[贡献指南](CONTRIBUTING.md)。用户报告问题时请标明一代或二代、macOS 版本、芯片、发生位置及最短复现步骤，不要上传游戏或私人数据。

## 许可与来源

项目自编代码和 touchHLE 的修改按 [MPL 2.0](LICENSE) 发布。游戏的名称、程序、翻译和素材不在该许可范围内。上游项目和第三方组件各自的许可说明见 [NOTICE](NOTICE.md)。
