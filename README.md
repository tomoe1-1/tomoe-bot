# tomoe-bot

<p align="center">
  <strong>阴阳师智能工作台 · <code>tomoe-ai</code> 独立 Windows 桌面客户端（Flutter）</strong><br/>
  中文对话优先 · 43 任务 Liquid CfC 调度 · 本地 ONNX PP-OCRv6 + OpenCV 融合 · 协同进化与热更新
</p>

> 当前版本：**`0.7.1+29`**（Windows 10 / 11 x64）  
> 配套后端引擎仓库：[**tomoe1-1/tomoe-ai**](https://github.com/tomoe1-1/tomoe-ai)（无源码绿色引擎与模型发行仓库）  
> 桌面外壳与主题派生自 OASX Flutter Shell，遵循原 [LICENSE](./LICENSE)。

---

## 一、项目简介

**tomoe-bot** 是面向 [`tomoe-ai`](https://github.com/tomoe1-1/tomoe-ai) 打造的独立桌面工作台，旨在把「自然语言对话、任务目标编排、OASX 风格实例调度、本地视觉诊断、液态小模型训练飞轮与模型热更新」整合到统一、克制、可验证的 Windows 桌面界面中。

### 核心设计原则

- **启动绝不自动开打**：打开客户端仅加载界面与只读状态，任何实机操作均须人工显式确认。
- **历史绝不重放执行**：聊天记录与目标历史仅作为只读资料展示，重启、刷新或重试都不会自动派发游戏点击。
- **安全护栏 fail-closed**：所有自动化决策、直接操作与遇卡自愈均受后端 `action_policy` 硬围栏约束（永久禁止充值、购买、商城消费、抽卡、分解、切换账号以及策略排除入口）。
- **彻底脱离 OAS 22268**：全面对接 `tomoe-ai` 内置的本地 ONNX `PP-OCRv6_medium` + `OpenCV` 融合视觉引擎（`:22271`），无需再运行旧版 OAS 22268 OCR 服务。

---

## 二、核心 UI 界面一览

> 完整界面按钮、快捷键、状态胶囊与交互细节请参阅 [**UI 界面详解（docs/UI_GUIDE.md）**](./docs/UI_GUIDE.md)。

### 0. 启动引导与全局外壳
- **6 步启动自检（BootGate）**：依次执行前端自检、服务检测、会话确认与任务目录读取，全程只读不自动开打；支持 `Enter`/`Space` 步进或 `Esc`/`SKIP ▸` 快速进入。
- **左侧导航栏 & 项目文件收纳夹**：提供 5 大工作空间切换、本地项目文件浏览与一键插入对话、底部「连接设置」（分别配置对话网关与控制端地址）。
- **顶部工具栏 & OASX 状态条**：提供对话服务一键启动、人物动态开关、**5 套原创/风格主题背景切换**（墨玉全息 / 蓝紫试作 / 银发月夜 / 银发科技 / 纯色深空）、实机循环启停按钮，以及实时展示「当前实例 · 当前任务 · 下个任务」的 OASX 风格顶部状态条。

### 1. 对话空间（中文回复优先 & 内容隔离）
- 默认经控制端 `POST /tomoe-ai/chat`（`grounded_chat`）转发至对话网关（默认 `:22300`），所有运行状态回复均绑定真实执行证据，拦截无证据的“已启动/已完成”幻觉文本。
- **毛玻璃输入框 & 快捷芯片**：支持 `Enter` 发送 / `Shift+Enter` 换行（兼容中文输入法 IME 组词），内置「添加图片」「中文回复优先」「人工确认 / 自动跑」切换芯片与推理模型一键切中文提醒；右下角悬浮角色气泡（`SceneMascot`）可随时选择模型。
- **内容隔离与气泡快捷动作**：自动折叠英文思考过程、非中文原文与 Python 异常堆栈（「查看过程」「查看原文」「查看技术详情」），支持单条重答，并在目标准备、权限变更与识图结果气泡中提供直达按钮。

### 2. 任务中心 & 目标回执 v5
- **顶部目标控制面板（GoalPanel）**：支持「人工确认 / 自动跑」模式切换、二次确认执行、暂停、人工核实解锁（重跑本步 / 进入下一步）、未完成搁置与只读回执对账（展示自动回庭院双帧核验、中文终态原因胶囊、遇卡自愈次数与凭证签发状态）。
- **操作栏与状态直达胶囊**：支持保存单任务目标、一键载入全部已支持任务、动作步数上限选择（10/20/45 推荐全流程/50/100）、关键词搜索与 4 档筛选；状态栏实时显示 `Liquid CfC` 覆盖率、`本地视觉 PP-OCRv6 + OpenCV（免 OAS 22268）`、`遇卡自愈` 及 `官方更新提示`（点击直达对应子面板）。
- **分组任务目录**：按游戏模块分组展示 60 项活动，标注中文名、「可确认派发」、实际加载模型（任务小模型 / 专项或通用回退）、CfC 验收等级与 Top-1 / 精度 / 覆盖率。

### 3. 运行记录
- 优先以中文摘要卡片呈现控制端/对话网关连接状态、原生 De-OAS 能力、本地 `PP-OCRv6 + OpenCV` 视觉引擎状态、已安装引擎/模型版本及近期运行记录列表（含「已确认完成」「已回庭院」徽章），底部保留可展开与一键复制的完整原始 JSON。

### 4. 流程与定时（OASX 风格工作台）
- **多实例管理**：左侧支持新建、编辑/重命名、删除配置实例并持久化至 `oasx-scheduler.json`。
- **三大调度视图**：「运行总览（正在运行 / 待执行 / 等待中 / 失败任务 + 全部立即执行/等待）」「任务管理与定时设置（右侧 Scheduler 参数编辑器）」「流程编排与定时触发（预设任务链、自定义多步链、De-OAS `/tomoe-ai/schedules` 同步与撤销保护）」。

### 5. 自动学习与本地视觉工作区（7 大子面板）
对齐 `tomoe-ai` 阶段一至阶段六以及最新视觉、权限与协同更新能力，内置 7 个子面板：

| 子面板 | 对应能力与后端接口 |
| --- | --- |
| **训练飞轮 · CfC** | 实时监控 `/tomoe-ai/train/status`、43 任务 Liquid CfC 验收总览与 shadow-only 门禁指标 |
| **本地视觉 · OCR** | 实时展示本地 ONNX `PP-OCRv6_medium` + `OpenCV` 健康/字库/缓存；支持上传本地截图只读验证 `/tomoe-ai/vision/recognize` 与 `/tomoe-ai/ocr/detect`（免 OAS 22268） |
| **新界面发现** | 只读上传截图执行 OOD 新界面检测，人工审核打标或忽略候选 |
| **安全策略与探索** | `action_policy` fail-closed 动作门禁在线测试、采集引导与只读安全轨迹审计 |
| **新任务注册** | 二次确认注册新学习任务（默认门禁 `NO_DATA`）与 Bootstrap 候选快照准备 |
| **混合决策与归档** | 三层混合决策离线模拟（`/tomoe-ai/hybrid/decide`）、实时截图识图（`GET /tomoe-ai/bot/screen`）、权限开关与二次确认门控的安全自愈（`POST /tomoe-ai/bot/self-heal`） |
| **协同进化 · 更新** | 默认关闭（严格 opt-in）的脱敏轨迹与本地迭代权重同步、脱敏文件预览、Hub URL / 静态 `update_manifest_url` 配置、SHA-256 校验在线热更新、待重启二进制切换提示与一键回滚 |

---

## 三、系统架构与端口约定

```mermaid
flowchart LR
    UI["tomoe-bot (Flutter Windows x64)"]
    CTRL["tomoe-ai Control (:22271 / $TOMOE_PORT)\nTasks · Goals · CfC · PP-OCRv6 + OpenCV · Sync/Update"]
    CHAT["Chat Gateway (:22300)\nKilo / OFM / Local LLM"]
    EMU["Emulator / ADB (1280×720)"]

    UI -->|"REST / WebSocket"| CTRL
    UI -->|"Models & Health"| CHAT
    CTRL -->|"Grounded Chat Relay"| CHAT
    CTRL -->|"User-Confirmed Runs / Read-Only Capture"| EMU
```

- **控制端地址**：默认 `http://127.0.0.1:22271`，自动识别环境变量 `TOMOE_CONTROL_URL` 或 `TOMOE_PORT`，也可在客户端「连接设置」中自定义。
- **对话网关地址**：默认 `http://127.0.0.1:22300`。
- **目录自发现**：自动兼容标准并列目录（`../tomoe-ai`）与无源码集成发行版目录布局（`../engine` + `bot/`）。

---

## 四、快速使用

### 方式 1：直接下载预编译部署包（推荐）

1. 前往本仓库 [**Releases 页面**](https://github.com/tomoe1-1/tomoe-bot/releases/latest) 下载 `tomoe-bot-0.7.1+29-win64.zip`。
2. 解压后可直接使用 `scripts/deploy.ps1`（包内根目录 `deploy.ps1`）安全覆盖升级，或双击 `启动-tomoe-bot.bat` 启动。
3. 详细部署、保留数据升级与回滚步骤见 [DEPLOY.md](./DEPLOY.md)。

### 方式 2：从源码编译（Windows 10 / 11）

前置环境：Flutter 3.35+（Dart SDK `>=3.9.0 <4.0.0`）+ Visual Studio C++ Desktop 构建工具。

```powershell
cd src
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```

编译产物位于 `src\build\windows\x64\runner\Release\`。

---

## 五、仓库结构

```text
tomoe-bot/
├── README.md                 # 项目总览与各 UI 界面说明
├── DEPLOY.md                 # 部署、安全升级与核验指南
├── LICENSE                   # 开源许可证（派生自 OASX）
├── docs/
│   └── UI_GUIDE.md           # 各 UI 界面、按钮与交互详解
├── scripts/
│   ├── deploy.ps1            # SHA-256 校验、自动备份与保留用户数据升级脚本
│   ├── start_model.py        # 可移植服务拉起脚本
│   └── 启动-tomoe-bot.bat    # Windows 一键启动器
└── src/
    ├── pubspec.yaml          # Flutter 依赖与资源声明（0.7.1+29）
    ├── assets/               # 立绘、线条动画与字体资源
    ├── lib/                  # 核心 Dart 源码（API、对话隔离、任务目标、OASX 调度、自动学习与本地视觉）
    ├── test/                 # 61 项单元与 Widget 自动化测试
    └── windows/              # Windows 桌面端 Runner 工程
```

---

## 六、隐私与安全说明

- 本仓库仅包含开源客户端源码、部署脚本与文档，**不包含任何个人聊天记录、模拟器配置、API 密钥或私有后端权重**。
- 客户端所有用户数据（`tomoe-bot-state.json`、`oasx-scheduler.json` 等）均保存在运行目录本地，升级脚本默认严格保留。
- 协同贡献功能默认关闭（`enabled: false`），未经用户主动勾选绝不上传任何数据。
