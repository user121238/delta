# Delta · 轻迹

> 记下三餐与风，静候微小的改变。

**100% 纯本地（Local-First）** 的个人减脂与生活日志移动应用（当前版本 **`v2.0.1+10`**），基于 **Flutter + 本地 SQLite（WAL）** 构建，零服务器运维、直连 OpenAI 兼容多模态 API，并支持离线 `.zip / .json` 备份与恢复。

最新版安装包可在仓库 [Releases](https://github.com/user121238/delta/releases) 下载：
- **iOS（无签名侧载）**：`Delta-v*-ios-unsigned.ipa`（适配 LiveContainer / SideStore，零受限 Entitlement）
- **Android**：`Delta-v*-android.apk`

---

## 核心特性

### 1. 纯本地离线优先
- 全部记录、复盘对话、本地图片、天气印记、食物校准库与趋势计算（7 日体重移动均线 / 14 日热量节奏 / 拟合速率与预计达标日期）均在本机 SQLite（`WAL` 模式，`schema v2`）完成，共 5 张核心表：`entries`、`messages`、`settings`、`daily_weather`、`calibrated_foods`。
- 无网或 AI 超时时可先暂存为 `pending_ai` 待解析草稿，联网后顶部一键批量补全。

### 2. 暖燕麦有机 UI、双主题与全局可读性
- **暖燕麦有机设计语言**：浅色 / 深色双主题与跟随系统实时切换；长正文采用 `Inter + MiSans`，数值采用等宽 `JetBrainsMonoDigits`。
- **全局字号与体重单位**：设置页内置 **字体大小**（实时预览 + 滑杆 + 5 档预设，`0.85–1.40`）与 **体重单位**（`斤 / kg` 自动换算，底层存储与备份保持统一口径）。
- **传统底栏与统一 BottomSheet**：停靠式底栏搭配居中圆形「+」记一笔入口；月历、外观、字号、体重单位及全部数值/小数滚轮选择器统一为暖燕麦 `Modal BottomSheet` 样式（拖拽条、键盘输入切换、底部等宽取消/确定按钮）。

### 3. 精简时间线、Hero 卡片与手势体验
- **Hero 卡片**：左上日期轻点弹出原生 `Modal BottomSheet` 月历（加宽年月标题、锁定未来日期）；右上展示天气与节气印记；中区剩余热量与百分比圆环分置两端（轻点 `Tooltip` 查看有效预算明细与摄入占比解释）；下方依次为运动轨迹微条、独立体重行（上升红 / 下降绿）及可横向滚动的每日状态微标签。
- **底部每日一诗（纯离线）**：内置 60 句精选诗库与基于天文黄经的二十四节气算法；节气日优先触发专属诗句与微印记，每日一诗居中置底于时间线末尾（轻点复制）。
- **读写分离详情页**：单击进入只读详情，编辑态支持饮食单品明细增删改、运动时长/平均心率编辑、补传/删图、多图滑动灯箱（`1 / N`）与 AI 重算；长按支持快捷菜单（编辑 / `÷2` 折半 / 再记一次 / 移入回收站并带 3 秒撤销）。

### 4. AI 直连、多图拆解与校准库
- **直连 OpenAI 兼容多模态 API**：内置商汤 SenseNova / Kimi / 智谱 GLM / DeepSeek 预设，支持自定义端点、独立 Key 与真实单 Token 测速；单次最多 9 张图并支持双阶段视觉 OCR 分流。
- **AI 重算纠错优先**：手动修改饮食/运动内容后点击 AI 重算，会携带实时编辑快照与变更清单，并支持「附带原图 / 只按文字重算」切换，防止退回旧的错误识别结果。
- **个人食物热量校准库**：饮食详情支持单品/整餐一键「存为校准」，设置中心提供独立增删改查管理；AI 拆解、重算与复盘优先注入关键词匹配及最近更新的最多 30 项基准。
- **AI 复盘与轻量建议**：按天归档对话并支持 Markdown 渲染、一键周复盘、「上下文已同步」摘要查看，以及「下一餐吃什么 / 今日营养缺口」快捷胶囊。

### 5. 天气印记、趋势页与全局搜索
- **天气轻印记（免定位权限）**：使用 Open-Meteo 城市搜索与天气接口，每 3 小时节流静默刷新；支持手动微调/清除（防自动覆盖）、注入 AI 上下文及随备份合并。
- **趋势分析**：支持 `14天 / 30天 / 90天 / 全部` 切换，集中呈现今日能量账本、三大营养素进度条、体重与 7 日均线折线图、14 日摄入/消耗柱状图；计算公式与图例说明统一收进轻点 `Tooltip`。
- **全局搜索与设置中心**：搜索支持关键词检索与分类筛选，一键跳回时间线高亮定位。设置页按 **个人与记录 / 显示与氛围 / AI 与数据 / 关于 Delta** 分组；「个人目标与偏好」中的 **运动消耗折算额度** 支持 `0–100%` 滚轮与任意整数键盘输入。

### 6. 离线备份与隐私锁
- **`Isolate.run()` 离线备份**：支持导出/导入 `.zip / .json` 备份（可选是否含 AI 配置与 Key），记录本机 `lastBackupAt` 并在超过 14 天未备份时提示。
- **本机隐私锁**：支持 4–6 位数字 PIN 锁与切后台 ≥15 秒自动重锁。

---

## 代码结构概览

当前移动端（`mobile/`）共 **34 个源码文件 / 22,094 行 Dart 代码**，**7 个测试文件 / 2,240 行测试代码**（32 项测试）。

```text
mobile/lib/
├── main.dart                     # 启动入口、主题/字号/体重单位 Scope、底栏壳与生命周期锁
├── models/delta_models.dart      # 核心数据模型与 AI/天气/校准库序列化
├── data/
│   ├── app_db.dart               # SQLite (WAL, schema v2) 持久化、统计聚合、备份合并与搜索
│   ├── backup_service.dart       # Isolate.run() ZIP/JSON 编解码
│   ├── media_store.dart          # 本地图片与缩略图存储
│   ├── solar_terms.dart          # 二十四节气天文黄经计算
│   └── daily_poems.dart          # 60 句离线精选诗库
├── services/
│   ├── ai_client.dart            # OpenAI 兼容多模态请求、OCR 分流、纠错优先重算
│   └── weather_service.dart      # Open-Meteo 城市搜索与天气拉取
└── ui/
    ├── timeline_page.dart        # 时间线容器、搜索入口、分类页签与底部诗句
    ├── timeline/                 # Hero 卡片、Modal 月历、录入抽屉、条目行、天气微调面板
    ├── entry_detail_page.dart    # 读写分离详情页、明细编辑、多图灯箱与 AI 重算
    ├── trends_page.dart          # 能量账本、三大营养素、体重折线图与热量柱状图
    ├── chat_page.dart            # AI 复盘对话、草稿卡片与快捷建议胶囊
    ├── search_page.dart          # 全局搜索与时间线定位
    ├── settings_page.dart        # 分组设置主页与外观/字号/体重单位弹窗
    ├── settings/                 # 9 个二级设置页（目标、校准库、标签、AI、备份、回收站、安全、天气、关于）
    └── widgets/shared_widgets.dart # 动态色板、体重换算、Tooltip、统一滚轮 BottomSheet 与 Toast
```

---

## 文档导航

- [CHANGELOG.md](CHANGELOG.md)：各版本更新日志（至 `v2.0.1`）
- [mobile/README.md](mobile/README.md)：移动端开发、真机调试与 CI 打包说明
- [docs/MOBILE_FEATURES.md](docs/MOBILE_FEATURES.md)：历史功能清单参考
- [docs/PROJECT_SUMMARY.md](docs/PROJECT_SUMMARY.md)：项目架构总结与演进记录
- [docs/MOBILE_FLUTTER_PLAN.md](docs/MOBILE_FLUTTER_PLAN.md)：移动端核心设计约束与规划

---

## 快速开始

```bash
cd mobile
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run --no-pub
```

在 `mobile/pubspec.yaml` 递增版本号并推送至主分支（或推送 `v*` 标签 / 手动触发）时，`.github/workflows/mobile-build.yml` 会自动构建无签名 `.ipa` 与 `.apk`，并结合 [`CHANGELOG.md`](CHANGELOG.md) 自动发布 GitHub Release。
