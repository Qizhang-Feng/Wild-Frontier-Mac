# 参与开发

先阅读目标版本目录的说明。一代补丁以指定的 touchHLE 提交为基线，二代的运行时和输入文件在本地生成。修改源码时保留版本校验和原件只读的约定。

1. 在独立分支开发，给关键变更添加不用游戏资源的测试。
2. 用具体路径暂存需要的文件。运行 `git diff --cached --stat` 和 `git diff --cached --check`，再运行以下检查。
3. 在拉取请求中写明测试版本、运行环境、复现方式、验证范围。只提交源代码、文档、测试和必要的许可证文件。

```sh
python3 -B tools/audit.py
python3 -B -m unittest discover -s tests -v
```

不要提交 IPA、APK、拆包目录、完整译文、截图、音频、生成的字库、SDK、模拟器数据、存档、签名文件或密钥。报告问题时优先使用文字复现步骤，摘录日志前请移除本机路径、用户名和认证信息。

## Contributing

Keep patches source-only and test with synthetic fixtures when possible. Stage only the intended paths, run the checks above, and describe the platform and scope of testing. Never submit game data, proprietary binaries, credentials, signing identities or personal saves.
