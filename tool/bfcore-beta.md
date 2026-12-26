# BFClash Beta 的可选 BFCore 构建

常规 Beta 继续用 Go。在原 Beta 检出目录初始化 core/Clash.Meta 子模块，按原来的 pre 流程构建即可。无需运行取包工具或登录 BFCore 私库。保持 BFCORE_ANDROID 未设置。构建钩子在没有环境变量和本地覆盖文件时选 Go，也接受显式 BFCLASH_CORE_ENGINE=go。请勿跨内核复用构建目录。

## 为单次 Rust 测试指定版本

在工具分支运行以下命令。需要 Python 3.10+、Git、可读取私库的 GitHub CLI。将 BETA_SRC 指向已提交的、具有 BFCore 构建钩子的 Beta 检出，OUT 指向本机一个全新的目录。以已挂载并核验的 BFData 为例。

```sh
OUT=/Volumes/BFData/Codex/Work/bfcore-android-dev1
python3 tool/bfcore_beta.py --source "$BETA_SRC" --out "$OUT" \
  --platform android --version v0.11.0-dev.1
cd "$OUT/src"
flutter pub get
flutter build apk --release --target-platform android-arm64 --split-per-abi \
  --dart-define=APP_ENV=pre --dart-define=APP_BETA=true --dart-define=BFCORE_ANDROID=true
```

- 平台参数为 android、macos、windows，分别对应 arm64-v8a、Apple Silicon、x64。在实际构建主机上准备，生成的路径是绝对路径。
- macOS 继续使用 Beta 的 Distribution.generated.xcconfig、Beta 标识与更新通道。Windows 沿用 pre 流程。工具只准备内核和源码，客户端签名、打包和发布仍由原流程负责。
- 首版摘要已固定。新版本要传入独立核对过的压缩包摘要 `--sha256 <64位小写十六进制>`。只支持 full 包。指定版本、平台、摘要或内部文件校验失败时停止。
- 工具只导出指定检出的 HEAD。未提交改动、原本的本地配置和 Go 子模块内容不会带入。输出包含 source.txt、core/ 和 src/。仅该副本的 .dart_tool/bfcore_override.json 选择 BFCore。不要把副本目录用于 Go 或正式包。不要在后续构建时设置其他 BFCLASH_CORE_ENGINE 或 BFCLASH_BFCORE_* 变量。
- 此工具不改变已安装应用的内核，也不支持运行时切换。正式版不调用它。
