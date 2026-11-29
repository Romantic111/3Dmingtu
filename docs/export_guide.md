# 导出测试版

用 Godot 4.7.2 打开工程，并在 **编辑器 → 管理导出模板** 安装与编辑器版本一致的模板。

## Windows

在工程根目录运行以下命令，或在编辑器的 **项目 → 导出** 中选择 **Windows Desktop Debug (exe)**。

```powershell
New-Item -ItemType Directory -Force ../build/windows-duel | Out-Null
godot --headless --path . --export-debug "Windows Desktop Debug (exe)"
```

预设固定输出 `../build/windows-duel/yixue-mingtu-nameplate.exe`。每次导出更新同一路径，内嵌卡库、预组与游戏资源。执行导出前关闭正在运行的旧版 EXE。

## Android

Android 调试预设需要本机配置 Android SDK 和调试签名。安装后可从编辑器选择 **Android Debug (apk)**。Windows 测试版与 Android 产物均存放在源码目录外。
