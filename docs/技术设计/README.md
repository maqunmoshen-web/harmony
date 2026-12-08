# 空间造物局——模块技术设计

| 项目 | 内容 |
| --- | --- |
| 版本与日期 | V1.1 / 2026-11-10 |
| 需求基线 | [软件需求说明书 V1.0](../软件需求说明书.md) |
| 当前状态 | M-01～M-06 核心实现与 138 项领域/契约测试已通过；M-07 已加入统一验证、独立设备测试 HAP 和三阶段恢复协调，模拟器已安装并启动主应用；设备验收逐项结果见[验收报告](../验收报告.md) |
| 团队信息 | 姓名、GitHub 账号和实际人数继续保留空位，不代填 |

> 前端视觉、页面结构、动效规范与实现验证记录见[前端设计说明](../前端设计/README.md)。

## 1. 阅读顺序与模块目录

先阅读本页和共享模型，再按责任阅读模块文档；接口、数据字段与需求参数保持一致。模块编号用于技术追踪，不代替需求中的 FR、IF、TC 编号。

| 模块 ID | 模块文档 | 关联需求 | 关联接口 | 关联业务测试 | 基准负责人 |
| --- | --- | --- | --- | --- | --- |
| M-01 | [共享模型与目录](01-共享模型与目录.md) | FR-001, FR-002, FR-009, FR-012 | IF-001 | TC-005, TC-008, TC-010 | 成员 B |
| M-02 | [编辑器状态与撤销重做](02-编辑器状态与撤销重做.md) | FR-003, FR-004, FR-005, FR-006, FR-007, FR-011 | IF-002, IF-003, IF-004, IF-005 | TC-001, TC-002, TC-003, TC-012 | 成员 A |
| M-03 | [画布渲染与手势](03-画布渲染与手势.md) | FR-003, FR-004, FR-005, FR-008, FR-010 | IF-010 | TC-001, TC-009, TC-011 | 成员 A；C 对接组件 |
| M-04 | [几何计算与冲突检测](04-几何计算与冲突检测.md) | FR-004, FR-005, FR-008 | IF-006 | TC-002, TC-004 | 成员 A |
| M-05 | [方案持久化与恢复](05-方案持久化与恢复.md) | FR-009, FR-010, FR-011, FR-012 | IF-007, IF-008, IF-009 | TC-006, TC-007, TC-008, TC-011 | 成员 B |
| M-06 | [页面流程与方案管理](06-页面流程与方案管理.md) | FR-001, FR-002, FR-003, FR-005, FR-006, FR-007, FR-008, FR-009, FR-010, FR-011, FR-012 | IF-002, IF-007, IF-008, IF-009, IF-010 | TC-009, TC-010, TC-011, TC-012 | 成员 C |
| M-07 | [测试集成与交付](07-测试集成与交付.md) | FR-001, FR-002, FR-003, FR-004, FR-005, FR-006, FR-007, FR-008, FR-009, FR-010, FR-011, FR-012 | IF-001, IF-002, IF-003, IF-004, IF-005, IF-006, IF-007, IF-008, IF-009, IF-010 | TC-001, TC-002, TC-003, TC-004, TC-005, TC-006, TC-007, TC-008, TC-009, TC-010, TC-011, TC-012 | 成员 C 统筹，全员执行 |

## 2. 技术基线与待确认环境

采用 Stage 模型的 ArkTS/ArkUI 应用，首版一个 entry 模块，逻辑按目录隔离，避免为小型作业引入跨 HAP 通信。业务模型、编辑器、几何计算不依赖 UI 或平台文件接口；通过依赖注入接入时钟、ID、存储和渲染调度器。

| 环境项 | 约定 |
| --- | --- |
| DevEco Studio、SDK/API、签名配置 | DevEco Studio 5.0.13.230；目标与兼容 SDK 均为 5.0.5(17)；主 HAP 未配置真机签名，已在本机模拟器安装运行 |
| bundleName、EntryAbility 名称 | 核对时为 com.desk.spacestudio / EntryAbility；测试脚本从实际配置读取，变更时同步记录 |
| 测试设备、系统版本 | Huawei_Phone，API 17，x86_64，hdc 127.0.0.1:5555；设备实测 OpenHarmony-5.0.5.165，配置 guest 标记 HarmonyOS 5.0.1.120(SP3) |
| ArkUI 状态方案 | 首版采用 V1：页面持有 @State 快照，顶层替换；不混用 V1/V2 装饰器 |
| 画布单位 | Canvas 默认 vp，领域数据使用逻辑单位；屏幕 px 输入在适配层换算一次 |
| 运行依赖 | 核心闭环离线；不引入服务端、Web Canvas、npm 浏览器 API |

`@State` 不应被当作任意深度对象的自动监听器，因此本设计以新快照替换页面顶层状态，具体平台规则见 [官方 @State 说明](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/arkts-state/)。下文接口代码是设计草案，最终以选定 SDK 的 ArkTS 检查和构建结果为准。

## 3. 分层架构与数据流

```mermaid
flowchart TD
    UI[ArkUI 页面和组件] --> APP[AppController / EditorStore]
    APP --> EDITOR[编辑与历史逻辑]
    APP --> REPO[PlanRepository]
    EDITOR --> GEO[Geometry / LayoutValidator]
    EDITOR --> MODEL[共享模型与目录]
    REPO --> MODEL
    REPO --> FS[FileStore 平台适配层]
    APP --> RENDER[SceneRenderer / PreviewRenderer]
    RENDER --> GEO
    RENDER --> MODEL
```

一次编辑的数据流为：用户事件 → 坐标归一化 → Store 守卫 → 编辑指令 → 新布局与历史 → 冲突计算与脏状态计算 → 发布快照 → 页面与 Canvas 更新。

一次保存的数据流为：名称校验 → 锁定编辑并复制布局 → 仓储事务 → 成功提交文件 → 更新保存快照 → 解除锁定并刷新列表。失败路径不更新保存快照、不导航退出。

## 4. 实际工程目录

以下为前端与核心逻辑的实际源码落位；模型、目录、编辑器、几何检测、仓储与主要页面已实现并通过构建，设备 UI 测试与部分异常路径的实机验证仍需后续补齐。实际构建配置以工作区工程文件为准。

```text
entry/src/main/ets/
  entryability/EntryAbility.ets
  pages/Index.ets
  components/PlanCard.ets, LayoutCanvas.ets, ItemPalette.ets, EditorToolbar.ets
  components/SavePlanDialog.ets, UnsavedDialog.ets, ConflictBanner.ets
  model/SpacePlan.ets, Errors.ets, Validation.ets
  catalog/TemplateCatalog.ets, ItemCatalog.ets
  domain/EditorEngine.ets, HistoryManager.ets, Geometry.ets, LayoutValidator.ets
  state/EditorStore.ets, AppController.ets  # 状态订阅、导航与保存协调
  render/SceneRenderer.ets, PreviewRenderer.ets, InputAdapter.ets, ItemGlyph.ets
                                  # Viewport 在 domain/Geometry.ets
  repository/PlanRepository.ets, PlanCodec.ets
  platform/FileStore.ets, Ids.ets, FrameScheduler.ets
entry/src/main/resources/        # 以工程生成目录为准
entry/src/ohosTest/ets/test/      # 核心、真实沙箱、UI、恢复与性能测试
entry/src/ohosTest/ets/testrunner/OpenHarmonyTestRunner.ets
docs/技术设计/                   # 本技术文档集
tests/                          # 领域/契约、交付工具测试及文档校验
tools/verify.mjs                 # 集成检查和 JSON / Markdown 报告
tools/device-tests.mjs           # 常规设备用例与真实运行结果判定
tools/restart-recovery.mjs       # A/B/C 恢复阶段与宿主进程验证
tools/merge-device-evidence.mjs  # 同设备证据校验与合并
```

## 5. 跨模块固定约定

| 参数 | 唯一取值 |
| --- | --- |
| schemaVersion | 1 |
| 模板 | dorm：600 × 400；booth：400 × 300 |
| 物件 | bed、desk、chair、cabinet、display、plant |
| 位置锚点 | 物件中心；原点左上、X 向右、Y 向下 |
| 缩放 | 0.5～2.0；按钮步长 0.1 |
| 旋转 | 0、90、180、270 度，顺时针 |
| 历史 | 最近 50 次有效编辑；拖动按一次事务提交 |
| 越界容差 | 0.001 逻辑单位 |
| 重叠阈值 | 交叠面积严格大于 1 逻辑平方单位 |
| 名称 | trim 后 1～30 个 Unicode 码点；允许同名，使用 ID 寻址 |
| 恢复范围 | 最近提交到本地文件的布局；草稿不保证跨进程恢复 |

这些参数沿用需求，集中在共享模型常量中，其他模块不能复制出不同的数值。人员和账号仍按[需求分工表](../软件需求说明书.md)保留位置。

## 6. 开发与集成顺序

1. 成员 B 定义模型、目录和仓储端口；A、C 审阅契约并编写固定数据。
2. A 完成基础编辑与几何；C 先对接“新建—添加—保存—打开”闭环。
3. A 加入手势事务和历史；B 完成备份恢复与异常隔离；C 加入真实预览及保存流程。
4. 各成员落实所属 TC，执行全量集成和真实杀进程恢复测试。
5. 记录工程版本、测试证据、截图和录屏，按 [agent.md](../../agent.md) 提交每次改动。

## 7. 当前文档验证方式

在仓库根目录用 PowerShell 7 执行：

```powershell
pwsh -NoProfile -File ./tests/Validate-Requirements.ps1
pwsh -NoProfile -File ./tests/Validate-TechnicalDocs.ps1
```

[技术文档校验脚本](../../tests/Validate-TechnicalDocs.ps1)核对模块完整性、本地链接、需求与接口引用以及参数表。上述命令仅验证文档；业务代码和设备测试的执行方法见[测试模块](07-测试集成与交付.md)。

统一交付入口为 `node tools/verify.mjs`，输出每条命令、退出码、耗时与原始日志。设备证据缺项时总体状态保持 INCOMPLETE；`--strict` 会以非零退出码阻止把未完成验收当作成功。真实进程恢复由宿主单独执行 `node tools/restart-recovery.mjs --device 127.0.0.1:5555 --run`，不在恢复阶段重装应用。
