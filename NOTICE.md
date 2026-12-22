# Sources and notices

This is an unofficial compatibility project. It is independent of the game publishers and the maintainers of the tools below.

- The project's source is offered under the [Mozilla Public License 2.0](LICENSE). SPDX identifier for the original tooling is `MPL-2.0`.
- The patch in `first/` modifies [touchHLE v0.3.0](https://github.com/touchHLE/touchHLE/tree/8eb3418b3343bc1e3d1a330b55cb1d708a015721). touchHLE © 2023–2026 touchHLE project contributors. Its [licensing section](https://github.com/touchHLE/touchHLE/blob/8eb3418b3343bc1e3d1a330b55cb1d708a015721/README.md#license) distinguishes MPL 2.0 source from GPL v3 or later binaries. The local packager includes the [GPL v3 text](first/GPL-3.0.txt) from the upstream distribution. This repository ships no emulator executable.
- The second adapter uses separately installed [Android SDK tools](https://developer.android.com/studio), [Apktool](https://github.com/iBotPeaches/Apktool), [gRPC](https://github.com/grpc/grpc) and [Protocol Buffers](https://github.com/protocolbuffers/protobuf). The generated protocol bindings are built locally from the installed emulator. Apple frameworks and system typefaces come from the host.
- The Wild Frontier names, game programs, dialogue, graphics, sounds and any separately supplied translations remain outside this project's license. Only supply packages you are entitled to use. Keep outputs local. No third-party game data is required to run the source checks.
