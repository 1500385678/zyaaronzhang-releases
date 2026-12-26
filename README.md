# zyAaronZhang Desktop Releases

此仓库用于托管 **zyAaronZhang Desktop（Windows & macOS）** 的安装包与 `electron-updater` 自动更新元数据（`latest.yml` / `latest-mac.yml` / `.blockmap`）。

- **下载地址**：前往 [Releases](https://github.com/1500385678/zyaaronzhang-releases/releases/latest) 下载对应系统的安装包：
  - **Windows (x64)**：`zyAaronZhang-Setup-<version>.exe`
  - **macOS (Apple Silicon M1/M2/M3/M4)**：`zyAaronZhang-<version>-mac-arm64.dmg`
  - **macOS (Intel x64)**：`zyAaronZhang-<version>-mac-x64.dmg`
- **自动更新**：桌面客户端内置 `electron-updater`，启动后自动检测本仓库最新 Release 并后台静默下载增量更新。
- **macOS 首次打开提示**：未签名安装包首次打开如遇“无法验证开发者”，在「系统设置 → 隐私与安全性」中点击“仍要打开”，或在终端执行 `xattr -cr "/Applications/zyAaronZhang Desktop.app"` 即可。
