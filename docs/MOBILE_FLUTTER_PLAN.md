# Delta · 轻迹 — 离线优先 Flutter 客户端规划（iOS 侧载为主 + Android）

> 目标：打造一套**完全可脱离服务端运行**的移动客户端（Offline-First），iOS 主力通过 **GitHub Actions 无签名打包 `.ipa`** 配合 **LiveContainer / SideStore** 侧载使用，兼顾 Android `.apk`；同时保留与现有 PBEM00 / Web 服务端 `.zip` 备份 100% 互通能力。

---

## 一、 核心设计原则与约束

1. **本地 SQLite 即唯一事实源（Local-First）**
   - 手机断网、不在家、未开 EasyTier 时，**录入、时间线筛选、编辑、÷2 折半、软删恢复、7 日均线与 14 日热量计算、查看历史对话**全部本地秒开完成。
   - **有网时 AI 直连**：手机端直接通过 OpenAI 兼容 HTTPS 协议调用 SenseNova / 智谱 / DeepSeek，不经家庭服务器中转；无网/超时时可先存为「待 AI 解析草稿」，联网后一键补全。
2. **与现有服务端零冲突互通**
   - 复用 [Contracts.cs](../backend/Delta.Api/Models/Contracts.cs) 中的 `ExportSnapshotDto`（`export.json` + `uploads/` 的 `.zip` 结构）与去重合并语义。
   - 数据库中仅存相对路径（如 `/uploads/202612/xxx.jpg`），绝不存 iOS 沙盒绝对路径（`/var/mobile/Containers/...`），防止 SideStore 重签或 LiveContainer 容器重建导致沙盒 UUID 变化后图片失效。
   - 第一阶段不搞实时双向增量同步状态机，本地预留 `sync_uuid` 与 `updated_at` 两列，后续需要时再平滑升级。
3. **LiveContainer / SideStore 侧载硬性约束**
   - **零受限 Entitlement**：第一阶段**不接入 Apple HealthKit**、iCloud CloudKit、Push Notifications、App Groups Widget，避免免费个人签名 / SideStore / LiveContainer 下因签名权限裁剪导致闪退或无法安装；Apple HealthKit 与 Android Health Connect 放在核心闭环稳定后的 **Phase 2**。
   - **不使用依赖专属 Keychain Group 的存储**：API Key、PIN 哈希与用户设置优先存入应用沙盒 `ApplicationSupport` / 本地 SQLite，保证在 LiveContainer 多容器切换或备份恢复时稳定可靠。
   - **开启文件可见性与直连明文白名单**：`Info.plist` 配置 `UIFileSharingEnabled`、`LSSupportsOpeningDocumentsInPlace`（配合系统文件选择器导入/导出 `.zip`），并配置 `NSAllowsArbitraryLoads` / 局域网访问说明以兼容通过 `http://10.126.126.1` 或 `http://192.168.x.x` 连接家庭 PBEM00。

---

## 二、 目录结构规划（位于当前仓库 `mobile/`）

```text
v:\Code\Delta\
├── backend/                         # 现有 .NET 10 服务端（保持兼容不动）
├── frontend/                        # 现有 Web/PWA 前端（保持兼容不动）
├── docs/
│   ├── PROJECT_SUMMARY.md
│   └── MOBILE_FLUTTER_PLAN.md       # 本文档
├── .github/workflows/
│   └── mobile-build.yml             # macos-latest 自动构建无签 .ipa 与 .apk
└── mobile/                          # 新增 Flutter 客户端
    ├── pubspec.yaml
    ├── lib/
    │   ├── main.dart
    │   ├── models/
    │   │   └── delta_models.dart    # 1:1 对齐 Contracts.cs 的不可变 Dart 模型
    │   ├── data/
    │   │   ├── app_db.dart          # sqflite 建表/迁移、日结统计、7日均线、上下文快照、合并去重导入
    │   │   ├── media_store.dart     # appDocDir/uploads/yyyyMM 压缩存储与孤儿图片清理
    │   │   └── backup_service.dart  # .zip (export.json + uploads/) 导入导出 & 可选 PBEM00 推拉
    │   ├── services/
    │   │   └── ai_client.dart       # OpenAI 兼容直连、双阶段多图 OCR、occurred_time/replace_entry_id 解析
    │   └── ui/
    │       ├── timeline_page.dart   # 顶栏今日能量、快捷录入/拍照、日历筛选、一键确认记录、行内编辑/÷2/AI重算/回收站
    │       ├── trends_page.dart     # 今日能量+宏量条、可点击体重与7日均线折线图、14日热量柱状图
    │       ├── chat_page.dart       # 按天分组复盘对话、Markdown 气泡、图片灯箱、点击关联栏跳回时间线卡片
    │       ├── settings_page.dart   # 个人目标、多渠道 AI 预设、本地 PIN 锁、.zip 备份导入导出、PBEM00 可选同步
    │       └── widgets/             # 共享日历条、图片灯箱、Markdown 渲染、手绘趋势图表
    ├── android/
    └── ios/
        └── Runner/
            └── Info.plist           # 相机/相册权限文案、Files 文件共享、本地网络与 HTTP 放行
```

---

## 三、 本地数据结构设计（与后端同构 + 离线增强）

1. **`entries` 表**
   - 主字段沿用服务端：`id`、`occurred_date`、`occurred_at`、`kind`、`raw_text`、`media_json`、`summary`、`payload_json`、`ai_comment`、`status`（`draft` / `confirmed` / `pending_ai`）、`created_at`、`deleted_at`。
   - 离线增强字段：`sync_uuid TEXT`、`updated_at TEXT`。
   - 新增状态说明：`pending_ai` 表示离线时无法即时调 AI 的暂存录入，联网后在时间线顶部一键「重试待解析 (N)」转成 `draft` 或 `confirmed`。
2. **`messages` 表**
   - `id`、`role`、`content`、`media_json`、`linked_entry_ids_json`、`created_at`、`sync_uuid TEXT`。
3. **`settings` 表（KV）**
   - `profile`（身高、BMR、TDEE、目标体重斤、每日预算、偏好）
   - `ai`（SenseNova / 智谱 / DeepSeek 预设与分渠道 Key、文本/视觉模型分流路由）
   - `security`（可选本地 4–6 位 PIN SHA-256 哈希）
   - `sync`（可选 PBEM00 服务地址与访问 PIN，用于手动推拉备份）

---

## 四、 核心依赖选型（精简无坑）

| 能力 | 选型 | 说明 |
| :--- | :--- | :--- |
| 本地数据库 | `sqflite` + `path` | 成熟稳定、零额外构建生成器 |
| HTTP 与 AI 请求 | `http`（或 `dio`） | 轻量、支持长超时与流式/JSON 请求 |
| 图片选择与压缩 | `image_picker` + `flutter_image_compress` | iOS 系统原生自动完成 HEIC -> JPEG 解码并压至 `<=1024px` |
| Markdown 渲染 | `flutter_markdown` | 与 Web 端 GFM 对话气泡对齐 |
| 图表绘制 | 自定义 `CustomPainter`（或 `fl_chart`） | 体重+7日均线、14日柱状图按点击/滑动精确交互，零冗余依赖 |
| 备份压缩/文件选择 | `archive` + `file_picker` + `share_plus` + `path_provider` | 生成并读写与服务端一致的 `.zip`（`export.json` + `uploads/`） |
| 加密哈希 | `crypto` | 本地 PIN 锁校验 |

---

## 五、 实施阶段规划

### Stage 1 · Flutter 工程骨架与本地数据内核
- 初始化 `mobile/` 工程与基础依赖，配置 `ios/Runner/Info.plist`（不含任何受限 Entitlement）。
- 实现 `delta_models.dart`、`app_db.dart`、`media_store.dart`（含孤儿图片清理与 7 日均线/14 日趋势本地聚合）。
- 实现 `backup_service.dart`：支持导入现有服务端导出的 `.zip` / `.json`，也支持导出标准 `.zip` 供服务端或他机恢复。

### Stage 2 · 直连 AI 客户端与离线待解析队列
- 1:1 移植 `AiClient.cs` 规则：营养锚点、`occurred_time` 精确时段、`replace_entry_id` 原位改单、`restore_ids` / `delete_ids`、历史 `[图:N]` 防丢图、多图（及 `>=3` 张单模型）并发 OCR 拆解。
- 实现离线队列：无网或 AI 超时失败时将图文存为 `pending_ai` 草稿并保留本地缩略图，恢复网络后一键重试解析。

### Stage 3 · 核心 UI 与交互闭环
- **时间线页**：今日能量进度条、快速录入栏（支持 AI 识别 / 纯手记切换、多图选择）、日历筛选条、当日摄入/消耗/体重小计、「全部确认 (N)」批量转正、行内编辑/÷2/AI 重算/改时间/回收站。
- **趋势页**：今日能量+宏量（蛋白/碳水/脂肪）卡片、触控可点体重与 7 日移动均线折线图、14 日热量对照柱状图。
- **AI 复盘页**：按天折叠归档、Markdown 气泡、图片灯箱、一键确认本轮草稿、**点击关联记录栏直接跳回时间线对应卡片并高亮**。
- **设置页**：个人目标、多模型渠道预设、本地 PIN 锁、`.zip` 导入导出与 PBEM00 一键推拉同步。

### Stage 4 · GitHub Actions 无签名打包与真机侧载验证
- 新增 `.github/workflows/mobile-build.yml`（`macos-latest`）：
  - iOS：执行 `flutter build ios --release --no-codesign`，将 `build/ios/iphoneos/Runner.app` 打包为 `Payload/` -> `Delta-ios-unsigned.ipa`。
  - Android：执行 `flutter build apk --release`，产物为 `Delta-android.apk`。
- 支持手动触发（`workflow_dispatch`）及 `mobile/**` 变更自动构建，上传为 Actions Artifact（及可选 Tag Release）。
- 在 LiveContainer / SideStore 导入 `.ipa` 验证安装、相册选 HEIC 图、离线录入与导入电脑端历史 `.zip`。

### Stage 5（二期扩展 · 核心稳定后再做）
- 评估 Apple HealthKit / Android Health Connect 步数、体重、骑行运动消耗自动读取（注意：接入 HealthKit 后需确认所用侧载/签名方式是否支持 HealthKit Entitlement）。
