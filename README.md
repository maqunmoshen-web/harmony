# 空间造物局 · Space Studio

面向宿舍与社团展位的二维空间布置 App。选择底图、添加物件、拖动 / 缩放 / 旋转、检查越界与重叠，并把可继续编辑的方案保存在本地。

本仓库交付 ArkTS / ArkUI 应用、核心领域逻辑及 M-07 测试集成工具：Canvas 场景渲染、手势编辑、撤销重做、冲突检测、方案编解码与本地持久化均已接入。主 HAP 已通过 Hvigor 构建，并在本机 `Huawei_Phone` 模拟器安装、启动；设备自动化、真实进程恢复和性能的逐项结果见[验收报告](docs/验收报告.md)。

## 设计预览

![空间造物局前端设计预览](design/preview.png)

> 图示为 `design/preview.html` 渲染的**静态设计预览**，用于展示配色、版式、图形与动效结构，不是应用运行截图。实际界面由 `entry/src/main/ets` 中的 ArkUI 代码实现。

设计说明见[前端设计文档](docs/前端设计/README.md)。

## 已实现范围

| 需求 | 状态 | 实现位置 |
| --- | --- | --- |
| FR-001 新建空间（2 种底图） | 已实现 | `pages/TemplateScreen.ets`、`catalog/TemplateCatalog.ets` |
| FR-002 物件库（6 种物件） | 已实现 | `components/ItemPalette.ets`、`catalog/ItemCatalog.ets` |
| FR-003 添加与选中 | 已实现 | `pages/EditorScreen.ets`、`components/LayoutCanvas.ets`、`domain/EditorEngine.ets` |
| FR-004 拖动调整 | 已实现 | `components/LayoutCanvas.ets`、`domain/EditorEngine.ets` |
| FR-005 缩放与旋转 | 已实现 | `components/EditorToolbar.ets`、`domain/EditorEngine.ets` |
| FR-006 删除物件 | 已实现 | `components/EditorToolbar.ets`、`domain/EditorEngine.ets` |
| FR-007 撤销与重做（50 步） | 已实现 | `domain/HistoryManager.ets`、`domain/EditorEngine.ets` |
| FR-008 越界 / 重叠反馈 | 已实现 | `domain/LayoutValidator.ets`、`render/SceneRenderer.ets` |
| FR-009 命名保存 | 已实现（设备待验证） | `components/SavePlanDialog.ets`、`repository/PlanRepository.ets` |
| FR-010 多方案列表与预览 | 已实现（设备待验证） | `pages/HomeScreen.ets`、`components/PlanCard.ets` |
| FR-011 重新打开继续编辑 | 已实现（设备待验证） | `state/AppController.ets`、`domain/EditorEngine.open` |
| FR-012 进程重启恢复 | 已实现（设备待验证） | `platform/FileStore.ets`、`repository/PlanCodec.ets` |

## 技术栈与环境

| 项目 | 版本 / 说明 |
| --- | --- |
| 开发工具 | DevEco Studio 5.0.13.230 |
| HarmonyOS SDK | 5.0.5（API 17），`compatibleSdkVersion = targetSdkVersion = 5.0.5(17)` |
| 构建系统 | Hvigor 5.17.5、ohpm 5.0.19 |
| 语言与框架 | ArkTS / ArkUI（状态管理 V1）、Canvas 2D |
| 工程模型 | Stage 模型，单 `entry` HAP |
| 构建产物 | `entry/build/default/outputs/default/entry-default-unsigned.hap`（未配置签名） |
| 当前模拟器 | Huawei_Phone，x86_64，1260 × 2720，API 17，hdc `127.0.0.1:5555` |
| 设备实测系统 | `param get const.ohos.fullname`：OpenHarmony-5.0.5.165；HVD 配置 guest 标记 HarmonyOS 5.0.1.120(SP3) |
| 设备测试 | Hypium 1.0.18，独立 `entry_test` 模块，构建 target `entry@ohosTest` |

## 运行方式

### DevEco Studio

1. 使用 DevEco Studio 打开仓库根目录。
2. 等待 Sync 完成（或执行 `ohpm install`）。
3. 连接 HarmonyOS 真机 / 启动模拟器，选择 `entry` 模块运行。

工程没有预置签名配置；真机安装前需在 DevEco Studio 中配置自动签名。

本机模拟器已验证可正常安装未签名主 HAP。此结果不表示该 HAP 已获得真机安装签名，也不修改设备的安全设置。

### 命令行（通过 DevEco MCP）

仓库内的 `tools/deveco-mcp.mjs` 会启动本机已安装的 DevEco CodeGenie MCP Server，完成同步、ArkTS 检查与构建：

```powershell
node tools/deveco-mcp.mjs list
node tools/deveco-mcp.mjs sync
node tools/deveco-mcp.mjs build
node tools/deveco-mcp.mjs build --clean
node tools/deveco-mcp.mjs check entry/src/main/ets/pages/Index.ets
```

默认读取环境变量 `DEVECO_PATH`，未设置时使用 `C:\Program Files\Huawei\DevEco Studio`；工程路径默认取当前目录，可用 `--project <dir>` 覆盖。

本次交付实际调用了 DevEco MCP 的 `project_sync` 与 `build_project`，构建成功。`check_ets_files` 会先同步工程并等待 ArkTS 语言服务；本机语言服务返回 `received no diagnostics within 20000ms`，未能给出诊断结果，因此以 Hvigor 的 `assembleHap` 编译结果作为 ArkTS 类型与语法验证，`check` 命令保留给 DevEco Studio 正常启动后的环境使用。

## 测试与验证

```powershell
# M-07 统一入口：文档、领域/契约、宿主工具测试与 SDK 构建，输出原始日志和报告。
node tools/verify.mjs --output artifacts/verification/latest

# 领域逻辑测试（Node + DevEco 自带 TypeScript 编译器）
node tests/run-domain-tests.mjs
node tests/delivery-tools.test.mjs

# 构建（通过 DevEco MCP）
node tools/deveco-mcp.mjs build

# 文档校验
pwsh -NoProfile -File ./tests/Validate-Requirements.ps1
pwsh -NoProfile -File ./tests/Validate-TechnicalDocs.ps1
pwsh -NoProfile -File ./tests/Validate-DesignDocs.ps1

# 重新渲染设计预览（需要 Edge / Chrome）
pwsh -NoProfile -File ./design/render-preview.ps1
```

当前结果：

- 业务与渲染契约测试：**138 项通过，0 失败**（原有领域 27 项、共享模型 15 项、编辑器与 Store 18 项、画布 12 项、跨模块集成 9 项、几何与冲突 12 项、持久化恢复 18 项、页面控制器 22 项、组件契约 5 项）。新增覆盖提交点前后中断恢复、备份回滚、UTF-8 短写与 flush、操作串行化、同名方案、重复保存、三种离开分支和迟到回调隔离。
- 构建：`assembleHap` **BUILD SUCCESSFUL**，产物为未签名 HAP。
- 设计预览：`design/preview.png` 已由 `design/preview.html` 渲染生成。
- M-07：已加入设备 Hypium / UITest 测试、真实沙箱测试、三阶段重启协调器与 JSON / Markdown 验证报告；运行结果、截图和录屏状态按[验收报告](docs/验收报告.md)记录。最终应用截图与闭环录像检视后再提供，测试代码存在不等于设备验收通过。

设备测试 HAP 构建并安装后，可运行：

```powershell
# 同步并构建测试 HAP，产物目录 entry/build/default/outputs/ohosTest/。
node tools/deveco-mcp.mjs sync
node tools/deveco-mcp.mjs build --module entry@ohosTest

$hdcPath = 'C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
& $hdcPath -t 127.0.0.1:5555 shell aa test -b com.desk.spacestudio -m entry_test -s unittest /ets/testrunner/OpenHarmonyTestRunner -s timeout 180000

# 常规设备测试与原始报告，TC-011 另由下面的分阶段脚本执行。
node tools/device-tests.mjs --device 127.0.0.1:5555 --run --output artifacts/acceptance/m07-device/ordinary

# 默认只生成执行计划；--run 才运行 A → 强停/启动 → B → 强停/启动 → C。
node tools/restart-recovery.mjs --device 127.0.0.1:5555 --dry-run
node tools/restart-recovery.mjs --device 127.0.0.1:5555 --run --output artifacts/acceptance/m07-device/restart

# 合并同设备真实证据，再严格检查；缺项、跳过均不会被记为通过。
node tools/merge-device-evidence.mjs --ordinary artifacts/acceptance/m07-device/ordinary/evidence.json --restart artifacts/acceptance/m07-device/restart/device-evidence.json --output artifacts/acceptance/m07-device/combined.json
node tools/verify.mjs --device-evidence artifacts/acceptance/m07-device/combined.json --strict --output artifacts/acceptance/m07-final
```

恢复脚本不安装、不卸载、不清理应用数据；阶段 B/C 不能用会卸载应用的构建测试快捷任务替代。宿主验证成功但缺少设备证据时报告仍为 INCOMPLETE；`--strict` 返回 2，检查失败返回 1。

## 目录

```text
AppScope/                         应用级配置与图标
entry/src/main/ets/
  entryability/EntryAbility.ets   入口 Ability，注入 filesDir
  pages/Index.ets                 页面渲染、切换动效与通知
  pages/HomeScreen.ets            方案首页（列表 / 空态 / 读取异常）
  pages/TemplateScreen.ets        新建空间底图选择
  pages/EditorScreen.ets          空间编辑页与弹窗层
  components/                     Canvas、物件库、工具栏、卡片、弹窗、图标
  domain/                         编辑器、历史、几何、冲突检测
  state/EditorStore.ets            独立快照订阅与编辑命令入口
  state/AppController.ets          导航、异步会话、保存与离开守卫
  render/                         场景、物件、预览绘制与手势输入适配
  model/ catalog/ repository/     共享模型、目录、方案编解码与仓储
  platform/                       文件存储、时钟、ID 与单次帧调度
  theme/                          颜色、字号、间距、圆角、动效 token
entry/src/ohosTest/               Hypium runner、核心、真实沙箱、UI、恢复与性能测试
design/                           静态设计预览与渲染脚本
docs/                             需求、技术设计、前端设计文档
docs/验收报告.md                  环境、TC/AC/NFR 结果和证据索引
tests/                            领域/契约、交付工具测试与文档校验
tools/deveco-mcp.mjs              DevEco MCP 客户端
tools/verify.mjs                  集成检查与 JSON / Markdown 报告
tools/device-tests.mjs            常规设备用例、结果判定和性能日志收集
tools/restart-recovery.mjs        宿主三阶段真实进程恢复协调
tools/merge-device-evidence.mjs   验证同设备、证据与阶段后合并验收结果
artifacts/                       每次验证的原始日志、报告和设备证据
```

## 已知限制

- 当前模拟器已启动并安装主 HAP，真机仍未验收。每项设备测试以报告与原始日志为准，静态设计预览不代替运行截图或真实录屏。
- HAP 未配置真机签名；模拟器上的未签名安装成功不代表真机可直接安装。
- 进程恢复必须有完整 A/B/C 与两次宿主强停证据，不能用返回首页或重建内存对象代替。
- 文件适配器采用单应用进程、单仓储写入者下的同步新文件检查与串行操作；不承诺多个进程同时写入的原子排他创建，也不承诺整机断电的硬件持久性。
- 团队人数、姓名、GitHub 账号和成员实际贡献仍由团队自行补齐，未代填。

## 文档

- [软件需求说明书](docs/软件需求说明书.md)
- [模块技术设计](docs/技术设计/README.md)
- [前端设计说明](docs/前端设计/README.md)
- [验收报告](docs/验收报告.md)
- [开发与交付约定](agent.md)
