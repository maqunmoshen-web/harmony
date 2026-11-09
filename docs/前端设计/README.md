# 空间造物局 · 前端设计说明

| 项目 | 内容 |
| --- | --- |
| 版本与日期 | V1.0 / 2026-11-09 |
| 需求基线 | [软件需求说明书 V1.0](../软件需求说明书.md) |
| 技术基线 | [模块技术设计](../技术设计/README.md) |
| 实现范围 | ArkTS / ArkUI 前端界面、Canvas 场景渲染、编辑交互、弹窗与动效 |
| 当前状态 | 构建通过；领域测试通过；设备 UI 测试待执行 |

## 1. 设计概念：纸张与尺规

空间布置是一件很日常、也很需要秩序的事。界面不追求“工具感”的冷硬，也不做装饰性的繁复，而是把屏幕当成一张温暖的纸：

- **暖纸底色**：`#F4F2EC` 作为全局背景，像摊开的草图纸；卡片用更亮的 `#FBFAF6` 浮在纸面上。
- **尺规线条**：房间边界、网格、分割线都是细而确定的线条，颜色取自墨色与纸边，不用粗重描边。
- **一点绿**：只保留鼠尾草绿作为“可操作”的颜色，出现在选中、主按钮、已选择状态；警告用陶土橙，危险用更深的砖红。
- **克制的动效**：短、轻、有方向。动画只解释“刚才发生了什么”，不延迟点击，也不改变业务状态。

三个关键词：**安静、准确、可触摸**。

## 2. 视觉系统

### 2.1 色彩

所有颜色集中在 [`theme/Tokens.ets`](../../entry/src/main/ets/theme/Tokens.ets) 的 `AppColors` / `SceneColors` 中，页面不写散落的色值。

| Token | 取值 | 用途 |
| --- | --- | --- |
| `bg` | `#F4F2EC` | 全局暖纸背景 |
| `bgDeep` | `#EDEAE1` | 画布卡片底、缩略图衬底、骨架块 |
| `surface` | `#FBFAF6` | 卡片、弹窗、工具条 |
| `surfaceRaised` | `#FFFFFF` | 浮动工具条 |
| `ink` | `#24261F` | 主文字、主按钮、房间墙线 |
| `inkSoft` | `#5E6157` | 次级文字 |
| `inkFaint` | `#92958A` | 提示文字、弱化图标 |
| `line` | `#E1DCD0` | 1px 分隔线、卡片描边 |
| `lineStrong` | `#CFC9BA` | 虚线框、选中描边辅助 |
| `accent` | `#5C7F65` | 选中轮廓、已选择、活动点 |
| `accentDeep` | `#3F5D48` | 主操作按钮、确认按钮 |
| `accentSoft` | `#E6EDE4` | 已选择胶囊、轻强调底 |
| `warning` | `#B06A3F` | 越界/重叠提示、未保存标记 |
| `warningSoft` | `#F6E9DE` | 冲突横幅底 |
| `danger` | `#A94F42` | 删除、失败提示 |
| `scrim` | `#6624261F` | 弹窗遮罩（约 40% 墨色） |

场景绘制使用独立的 `SceneColors`：房间纸面 `#FCFAF4`、墙线 `#2C2E26`、网格 `#E8E3D8`；家具按类型使用低饱和的米色、灰绿与陶土色，避免界面与内容争夺注意力。

### 2.2 字号与字重

| 层级 | 字号（vp） | 字重 | 使用场景 |
| --- | --- | --- | --- |
| Hero | 34 / 行高 44 | Medium | 首页主张 |
| Display | 28 / 行高 36 | Medium | 新建空间标题 |
| Title | 22 | Medium | 弹窗标题 |
| Headline | 18 | Medium | 区块标题、底图名 |
| Body | 14 | Regular / Medium | 正文、按钮 |
| Small | 12 | Regular | 辅助信息、操作 |
| Micro | 10 | Regular | 标签、计数、英文 eyebrow（字距 1.2–2.6） |

字体使用系统 HarmonyOS Sans 系列，不引入额外字体文件。英文 eyebrow（`SPACE STUDIO`）只作为结构标记，不承担信息传达。

### 2.3 间距、圆角与阴影

- 页面左右留白 24vp；区块间距 16 / 24 / 32；卡片内边距 12–24。
- 圆角：小控件 10、卡片 16、主卡片 22、大卡片 28、胶囊 999。
- 阴影只用于“浮起来”的层级：卡片 `radius 16 / y 5 / 6% 墨色`，浮动工具条 `radius 20 / y 8 / 10%`，弹窗 `radius 32 / y 14 / 20%`。
- 描边优先于阴影：多数卡片是 1px `line` 描边 + 极浅阴影，保持纸面感。

### 2.4 图形语言

- 图标为 24×24 栅格的线性图标，1.7vp 描边、圆角端点，使用 Canvas 绘制（[`components/UiIcon.ets`](../../entry/src/main/ets/components/UiIcon.ets)），不依赖图片资源。
- 家具图形为俯视几何图形，边角圆润、细节最少：床有枕头与床头板，桌子有抽屉线，椅子有靠背，柜子有双开门，展示架有层板，绿植有花盆与叶簇。
- 底图固定元素：宿舍有门弧、两扇窗；社团展位有入口缺口、虚线引导和向内箭头。

## 3. 页面流程与布局

```mermaid
flowchart LR
    H[方案首页] -->|新建空间| T[新建空间]
    T -->|开始布置| E[空间编辑]
    H -->|点击方案卡片| E
    E -->|保存| S[命名保存弹窗]
    E -->|返回且未保存| U[未保存离开弹窗]
    S -->|成功| E
    E -->|返回且已保存| H
    U -->|保存后退出| S
    U -->|放弃修改 / 继续编辑| H
```

页面切换由 `pages/Index.ets` 统一编排，不依赖系统路由；系统返回键通过 `onBackPress` 映射到同一套返回逻辑。

### 3.1 方案首页

```text
┌──────────────────────────────┐
│ [logo] 空间造物局        V 1.0 │
│                              │
│ 把空间，                      │
│ 变成你想要的样子。             │
│ 选择底图，摆放心爱的物件……      │
│ 3 份方案 · 最近更新 · 2 小时前  │
│                              │
│ [ ＋  新建空间          → ]    │
│                              │
│ 你的方案                  3    │
│ ┌────────┐  ┌────────┐       │
│ │ 预览    │  │ 预览    │       │
│ │ 名称    │  │ 名称    │       │
│ └────────┘  └────────┘       │
│ ┌────────┐  ┌────────┐       │
│ │ 预览    │  │ ＋新建  │       │
│ └────────┘  └────────┘       │
│        SPACE STUDIO           │
└──────────────────────────────┘
```

- 首屏顺序：品牌 → 主张 → 说明 → 统计 → 主操作 → 方案列表。
- 方案卡片：Canvas 真实布局缩略图（非模板图）、名称、底图类型、物件数、冲突提示、更新时间。
- 状态：加载中（两块骨架）、空列表（虚线房间插画 + 创建入口）、正常列表、读取异常（错误卡片 + 重试，同时保留已读取的方案）。
- 卡片入场：透明度 0→1、位移 16→0，按索引每张延迟 55ms，总时长 380ms。

### 3.2 新建空间

- 顶部返回圆钮、居中标题、右侧步骤 `1 / 2`。
- 两张纵向大卡：宿舍 600×400、社团展位 400×300；卡片内绘制**带示例家具的底图**，帮助用户理解空间尺度。
- 选中状态：2vp 鼠尾草绿描边、右上角对勾胶囊、阴影加深；“已选择 / 选择”胶囊随状态切换。
- 底部固定栏显示当前底图与主按钮；未选择时按钮禁用（灰底、不可点），选择后才能“开始布置”。

### 3.3 空间编辑

```text
┌──────────────────────────────┐
│ (←) 周末阅读角        [保存]   │
│     宿舍 · 5 件 · 未保存       │
│ ┌──────────────────────────┐ │
│ │ [! 1 处越界 · 1 对重叠] [↺][↻]│
│ │                          │ │
│ │       600 × 400 画布       │ │
│ │                          │ │
│ └──────────────────────────┘ │
│ · 床 已选中 · 拖动调整位置      │
│      [－ 100% ＋ | ↻ | 🗑]     │
│  物件库            点击添加…   │
│  [床][桌][椅][柜][展][植]      │
└──────────────────────────────┘
```

- 顶部：返回、方案名 / 底图 / 件数 / 未保存标记、保存按钮（保存中显示“保存中”并禁用）。
- 画布卡片：白纸底、28vp 圆角、1px 描边；左上冲突横幅，右上撤销/重做浮动胶囊，空画布时居中提示。
- 底部：选中物件时显示比例、旋转、删除工具栏；未选中时显示操作提示。物件库为 6 个横滑 chip，点击添加并自动选中，chip 有 120ms 的轻微放大反馈。
- 保存、未保存离开为底部弹层 / 居中弹窗，均带遮罩与入场动画；保存失败时保留布局、保留输入、显示原因，不退出。

## 4. 组件清单

| 组件 | 文件 | 职责 |
| --- | --- | --- |
| `HomeScreen` | `pages/HomeScreen.ets` | 首页布局、空态、加载态、读取异常、卡片网格 |
| `TemplateScreen` | `pages/TemplateScreen.ets` | 底图选择、步骤栏、固定底部操作 |
| `EditorScreen` | `pages/EditorScreen.ets` | 编辑页编排、画布、工具栏、弹窗与 toast 层 |
| `LayoutCanvas` | `components/LayoutCanvas.ets` | 编辑 Canvas、视口适配、点击命中、拖动事务、点击涟漪 |
| `PreviewCanvas` | `components/PreviewCanvas.ets` | 方案缩略图、模板示例布局 |
| `PlanCard` | `components/PlanCard.ets` | 方案卡片、缩略图、元信息、按压与入场 |
| `TemplateCard` | `components/TemplateCard.ets` | 底图卡片、尺寸标签、选中态 |
| `ItemPalette` | `components/ItemPalette.ets` | 物件库横滑列表 |
| `EditorToolbar` | `components/EditorToolbar.ets` | 缩放、旋转、删除浮动工具条 |
| `ConflictBanner` | `components/ConflictBanner.ets` | 越界 / 重叠数量与“仍可保存”提示 |
| `SavePlanDialog` | `components/SavePlanDialog.ets` | 命名、码点计数、校验、保存中状态 |
| `UnsavedDialog` | `components/UnsavedDialog.ets` | 保存后退出 / 放弃 / 继续编辑 |
| `ToastBar` | `components/Toast.ets` | 成功与失败反馈 |
| `UiIcon` | `components/UiIcon.ets` | 线性图标系统 |

组件不各自持有方案副本：页面只接收 `EditorViewState` 快照，通过回调提交编辑指令；Canvas、工具栏与页面读取同一份快照。

## 5. 动效规范

| 动效 | 时长 | 曲线 | 实现 |
| --- | --- | --- | --- |
| 页面切换 | 130ms 淡出 + 240ms 淡入 | `EaseIn` / `Friction` | `Index.go`：透明度 + 10–14vp 位移 |
| 首页内容入场 | 420ms | `Friction` | 标题、说明、按钮整体位移淡入 |
| 方案卡片入场 | 380ms，间隔 55ms | `Friction` | 每张卡片 `setTimeout` + `animateTo` |
| 卡片按压 | 150ms | `Friction` | `scale 1 → 0.975`（方案卡）/ `0.985`（底图卡） |
| 主按钮按压 | 150ms | `Friction` | `scale → 0.985` |
| 物件库 chip | 170ms | `Friction` | 按压 `0.94`，添加时短暂 `1.06` |
| 画布点击涟漪 | 460ms | `EaseOut` | 以点击点为圆心的 48vp 圆环放大并淡出 |
| 弹窗入场 | 240ms | `Friction` | 底部弹层位移 48→0；居中弹窗 `scale 0.94→1` |
| Toast | 240ms，停留 2.3s | `Friction` | 透明 + 12vp 位移 |
| 保存中 | 持续 | — | 按钮降透明、显示 loading，阻止重复提交 |

约定：

- 动画不改变业务状态，不延迟点击响应；按钮的点击处理与视觉反馈解耦。
- 不使用常驻循环动画；画布只在数据变化或视口变化时重绘，不做“呼吸”闪烁。
- 选中反馈由 Canvas 轮廓 + 点击涟漪共同表达，不对物件 `scale` 做补间，避免与真实尺寸混淆。

## 6. Canvas 渲染规范

- 视口：`Viewport.fit` 计算 `s = min((Cw-2p)/W, (Ch-2p)/H)`，居中偏移；默认留白 20vp（预览 8vp / 模板 18vp）。
- 绘制顺序：清屏 → 纸面与网格 → 墙体、门、窗/入口 → 投影 → 家具（平移→旋转→缩放）→ 冲突虚线 → 选中轮廓与四角手柄。
- 线宽按 `vp / s` 换算，保证不同适配比例下轮廓不过粗。
- 选中：鼠尾草绿 1.8vp 实线外扩 5vp，四角白色圆形手柄；冲突：砖红 1.8vp 虚线 + 右上角“!”圆标；文字提示由 ArkUI 组件负责，Canvas 内不画小字。
- 命中：按 `items` 逆序检测实际占地矩形，叠放时优先最上层；90°/270° 时宽高互换。
- 预览复用同一 `SceneRenderer`，`preview = true` 时隐藏选中、冲突与投影，但保留底图与家具的真实布局。

## 7. 状态、手势与持久化

- 编辑状态由 `EditorEngine` 独占：`READY / DRAGGING / SAVING / DISPOSED`；每个命令返回新的 `EditorViewState`，页面 `@State` 顶层替换，Canvas 通过 `@Prop @Watch` 重绘。
- 拖动：按下缓存命中实例 → Pan 开始进 `DRAGGING` → 按累计位移 / 视口比例更新 → 结束写**一条**历史；取消回滚到本次拖动起点；拖动期间保存与变换入口禁用。
- 历史：`HistoryManager` 最多 50 条；撤销后新编辑清空重做栈；删除撤销恢复原 ID、属性与绘制顺序。
- 脏状态：与最近一次成功保存的 `savedPlan` 比较名称、模板与顺序化物件字段；保存成功后更新快照，失败不更新。
- 保存：`Index.confirmSave` 先校验名称、进入 `SAVING`，调用 `PlanRepository.save`；仓储写入临时文件、替换主文件，失败保留旧文件并回到编辑态。
- 持久化：`FilePlanStore` 使用应用私有目录 `plans/<planId>.json`，编码器校验版本、ID、模板、时间、数值与变换；损坏文件隔离，不影响其他方案。

## 8. 适配与可访问性

- 全量使用 vp；逻辑坐标与屏幕像素解耦，视口变换只在渲染/输入适配层进行一次。
- 手机竖屏优先，卡片双列在 360vp 宽度下仍保持 24vp 页边距与 14vp 列距；长名称单行省略，不挤压操作区。
- 所有可点击图标视觉尺寸 ≥ 34vp，主按钮高度 48–58vp；文字对比度按暖纸底与墨色/次级灰控制。
- 冲突不只依赖颜色：同时提供虚线轮廓、“!”圆标与文字计数；保存带冲突方案是允许的，并明确显示“仍可保存”。
- 图标均带 `accessibilityText`；工具栏和物件库使用稳定组件标识，便于后续 UI 自动化。

## 9. 前端目录

```text
entry/src/main/ets/
  pages/
    Index.ets              页面渲染、动效与 toast
    HomeScreen.ets         首页
    TemplateScreen.ets     新建空间
    EditorScreen.ets       编辑器页面与弹窗层
  components/
    LayoutCanvas.ets  PreviewCanvas.ets  PlanCard.ets  TemplateCard.ets
    ItemPalette.ets  EditorToolbar.ets  ConflictBanner.ets
    SavePlanDialog.ets  UnsavedDialog.ets  Toast.ets  UiIcon.ets
  theme/Tokens.ets         色彩、字号、间距、圆角、动效 token
  render/                  SceneRenderer / ItemGlyph
  domain/                  EditorEngine / HistoryManager / Geometry / LayoutValidator
  state/                   AppController 页面流程 / EditorStore 编辑命令
  model/ catalog/          共享模型与目录
  repository/ platform/    PlanRepository / PlanCodec / FilePlanStore
```

## 10. 需求映射

| 需求 | 界面落点 |
| --- | --- |
| FR-001 新建空间 | 首页“新建空间”→ 底图选择页；两种底图卡片 |
| FR-002 物件库 | 编辑页底部 6 个物件 chip，图形 + 名称 |
| FR-003 添加与选中 | 点击 chip 添加并自动选中；画布点击切换/取消选中 |
| FR-004 拖动调整 | Canvas PanGesture，中心钳制在底图内 |
| FR-005 缩放与旋转 | 选中工具条 `－ / ＋`（0.5–2.0，步长 0.1，边界禁用）与旋转（90°） |
| FR-006 删除物件 | 工具条删除按钮；删除后清空选中并刷新冲突 |
| FR-007 撤销与重做 | 画布右上浮动胶囊；空历史/保存中禁用 |
| FR-008 冲突反馈 | 红色虚线轮廓 + “!” + 顶部冲突横幅 + 卡片“N 处提示” |
| FR-009 命名保存 | 底部命名弹层，实时码点计数与错误提示，保存中/失败反馈 |
| FR-010 多方案列表 | 首页双列卡片，真实布局缩略图、底图、件数、更新时间 |
| FR-011 重新打开 | 点击卡片读取完整方案并恢复编辑 |
| FR-012 进程恢复 | 私有目录 JSON 文件；启动扫描生成列表 |

## 11. 验证与已知限制

已完成：

- `node tools/deveco-mcp.mjs build`：通过 DevEco MCP 调用 `build_project`，`assembleHap` 构建成功。
- `node tools/deveco-mcp.mjs sync`：通过 DevEco MCP 调用 `project_sync` 成功。
- `node tests/run-domain-tests.mjs`：业务与渲染契约测试通过；M-01～M-06 接入与边界处理已补齐，新增几何、存储事务恢复、页面协调与组件生命周期覆盖，视觉设计保持原样。
- 设计预览由 [`design/preview.html`](../../design/preview.html) 渲染为 [`design/preview.png`](../../design/preview.png)。

未完成 / 未声明：

- `check_ets_files` 在本机返回 `received no diagnostics within 20000ms`，未取得 LSP 诊断；ArkTS 校验以 Hvigor 构建结果为准。
- 本机无 HarmonyOS 真机或模拟器，未生成应用运行截图、未执行 UI 自动化与进程重启恢复测试。
- HAP 未签名，未在设备上安装。
- 设计预览是静态 HTML 示意图，不能替代真实运行截图与录屏。
