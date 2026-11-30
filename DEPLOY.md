# tomoe-bot 0.7.2+30 部署指南（Windows x64）

本部署包对应 **`tomoe-ai`** 最新架构（含 43 任务 Liquid CfC 小模型、内置本地 ONNX `PP-OCRv6_medium` + `OpenCV` 视觉融合引擎、双向协同进化与 SHA-256 在线热更新 / 一键回滚、`TOMOE_PORT` 自定义端口及独立发行版目录布局 `engine/` + `bot/`）。

---

## 一、部署包内容

| 文件 / 目录 | 说明 |
| --- | --- |
| `tomoe-bot.exe` | Flutter Windows x64 Release 主程序（`0.7.2+30`） |
| `flutter_windows.dll` / `*_plugin.dll` | Flutter 桌面运行时与窗口插件依赖 |
| `data\` | AOT 运行时 `app.so`、`icudtl.dat` 与全部界面/立绘资源 |
| `start_model.py` | 可移植服务拉起脚本（自动识别 `TOMOE_BOT_HOME` / `TOMOE_AI_HOME` / `TOMOE_PORT` 及 `../engine`、`../tomoe-ai`） |
| `启动-tomoe-bot.bat` | 一键启动脚本：支持 `TOMOE_PORT` 自定义控制端口，按需拉起后端后启动桌面客户端 |
| `deploy.ps1` | 一键安全安装/覆盖升级脚本（自动备份旧版、校验 SHA-256、**完整保留用户数据**） |
| `manifest.json` | 版本元数据与全部产物 SHA-256 校验清单 |
| `README.md` / `LICENSE` | 使用说明与开源许可 |

---

## 二、快速部署（两种方式）

### 方式 A：覆盖升级到现有安装目录（推荐，自动备份并保留数据）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\deploy.ps1 -TargetDir "F:\tomoe-bot"
```

若旧版 `tomoe-bot.exe` 正在运行，先关闭窗口或追加 `-ForceStop -Launch` 自动切换：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\deploy.ps1 -TargetDir "F:\tomoe-bot" -ForceStop -Launch
```

> **数据保护保证**：`deploy.ps1` 仅替换可执行程序、DLL、`data\` 与启动脚本，**绝对不会覆盖**本地聊天记录、实例调度配置与任务状态文件。升级前会自动将旧版程序与 `data\` 备份至 `<TargetDir>\backups\pre-0.7.2+30-<时间戳>\`。

### 方式 B：绿色免安装 / 配合集成发行版使用

1. 将 `tomoe-bot-0.7.2+30-win64.zip` 解压到任意目录，或直接放于集成发行版 `<ReleaseRoot>\bot\` 目录中（自动识别同级 `..\engine`）。
2. 如需更换控制端端口，可设置环境变量 `TOMOE_PORT=22280`，或在客户端左下角「连接设置」中配置控制端地址。
3. 双击 `启动-tomoe-bot.bat`（仅打开前端，绝不自动触发游戏操作）。

---

## 三、部署后核验

1. **自动学习 → 协同进化 · 更新**：确认贡献同步默认关闭（未勾选不上传），可预览待上传脱敏文件明细、配置 Hub URL 或静态更新清单 `update_manifest_url`、检查更新并一键回滚。
2. **自动学习 → 本地视觉 · OCR**：确认本地 `PP-OCRv6_medium` + `OpenCV` 引擎在线，可离线上传截图测试联合识别。
3. **连接设置**：支持分别配置对话网关（默认 `:22300`）与控制端地址（默认跟随 `TOMOE_PORT` / `:22271`）。
4. **检查 Bot 更新**：在左侧栏比较当前客户端与 GitHub 的最新独立发行版，有新版时可打开发布页下载。此入口在 Tomoe AI 离线时也可使用。

---

## 四、回滚方法

如需回退，将 `<TargetDir>\backups\pre-0.7.2+30-<时间戳>\` 下的 `tomoe-bot.exe`、`*.dll` 与 `data\` 覆盖回 `<TargetDir>` 即可。
