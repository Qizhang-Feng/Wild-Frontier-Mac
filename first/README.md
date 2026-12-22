# 一代 · touchHLE 适配

适用于 Apple Silicon 原生环境，应用的最低部署目标是 macOS 13。需要 Apple Command Line Tools、Git、Python 3、Rust / Cargo、CMake 和 Boost 头文件。参考[上游构建说明](https://github.com/touchHLE/touchHLE/blob/8eb3418b3343bc1e3d1a330b55cb1d708a015721/dev-docs/building.md)。本地验证使用 CMake 3.31 和 Boost 1.81。

## 构建

把自己的 v1.01 中文 IPA 放在 `first/inputs/Wild_Frontier_v1.01.ipa`。支持文件的 SHA-256 为 `45b0eb6ec4af1cffe93217039ac1832680e52921bd83838c992b59122f123b9d`。

从仓库根目录运行以下命令。首次构建会下载 touchHLE v0.3.0 的固定提交及其依赖。

```sh
cd first
bash build.sh
open "work/Wild Frontier.app"
```

脚本核对上游提交和补丁，构建 ARM64 运行时，读取 IPA 内的帮助页，在本地完成应用签名和验证。若已有的 touchHLE 工作树有其他修改，脚本会停止。手动管理 Boost 时，可以把解包后含 `boost/version.hpp` 的目录放入 `work/touchHLE/vendor/boost` 后重试。

### 可选的离线金币商店

先构建普通版。在 `first` 目录运行 `python3 -B gold.py`。独立结果位于 `work/Gold/Wild Frontier Gold.app`。该版本为单机背包增加用游戏内金币购买的货架。只写入新生成的本地副本。

## 操作与存档

| 操作 | 按键 |
| --- | --- |
| 移动、菜单选择 | WASD 或方向键 |
| 确认、攻击、交谈 | 回车、空格或 J |
| 取消、返回 | Esc 或 K |
| 菜单、快捷槽、切换页 | M、1–4、Tab |
| 手册滚动、翻页 | 滚轮或上下键、左右键 |

在地图上按 M，进入齿轮菜单，选择存档，看到保存完成再退出。普通版和金币版各自使用应用旁的 `Wild Frontier Data`。关闭游戏后备份整个数据目录，不要用应用包代替存档。

## 验证范围

本次从未修改的上游提交应用补丁，重新构建普通版和金币版，检查了 ARM64 架构、应用签名和本地打包流程。运行时补丁包含画面通道、文字、虚拟触控和重复播放音效时的音源回收修复。构建结果没有在所有关卡重新跑完。
