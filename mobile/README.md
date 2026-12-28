# Delta · 轻迹

**100% 纯本地（Local-First）**、零服务器运维的个人减脂与生活日志客户端（当前版本 **`v2.0.2+11`**），基于 Flutter + 本地 SQLite（WAL）构建，直连 OpenAI 兼容多模态 API，专为 **iOS 无签名侧载（LiveContainer / SideStore）** 与 **Android** 设计。

最新版安装包可在仓库 [Releases](https://github.com/user121238/delta/releases) 下载：
- **iOS（无签名侧载）**：`Delta-v*-ios-unsigned.ipa`（适配 LiveContainer / SideStore，零受限 Entitlement）
- **Android**：`Delta-v*-android.apk`

---

## 核心功能

### 1. 纯本地优先与多模态智能录入
- **100% 离线可用**：所有记录、复盘对话、本地图片、天气印记、校准库与趋势计算全部在本机 SQLite（WAL，`schema v2`）完成，无服务端依赖。
- **传统底栏与快捷记一笔**：停靠式底栏搭配居中圆形「+」记一笔入口，支持 **「AI 智能拆解」** 与 **「快捷手记」**；单次最多 9 张图（带序号角标）、任意往期日期补记及常记高频一键复记；弱网支持暂存为 `pending_ai` 待解析队列。

### 2. 暖燕麦有机 UI、双主题与全局可读性
- **双主题与 `DeltaPalette`**：浅色 / 深色 / 跟随系统实时切换，通过 `ThemeExtension<DeltaPalette>` 管理色板；正文采用 `Inter + MiSans`，数值采用等宽 `JetBrainsMonoDigits`。
- **全局字号与体重单位**：设置页内置 **字体大小**（实时预览 + 滑杆 + 5 档预设）与 **体重单位**（`斤 / kg` 自动换算，底层存储与备份保持统一口径）。
- **统一 BottomSheet 交互**：月历、外观、字号、体重单位及全部数值/小数滚轮选择器统一为暖燕麦 `Modal BottomSheet`（居中拖拽条、左侧标题、键盘切换与底部等宽取消/确定按钮）。

### 3. 精简时间线、Hero 卡片与读写分离详情
- **Hero 卡片**：左上日期轻点弹出原生 `Modal BottomSheet` 月历（加宽年月标题、锁定未来日期）；右上显示天气与二十四节气；中区剩余热量与百分比圆环分置两端（轻点 `Tooltip` 查看明细）；下方依次为运动轨迹微条、独立体重行（升红 / 降绿）与横向状态微标签。
- **底部每日一诗（纯离线）**：内置 60 句精选诗库与天文黄经二十四节气算法；节气日优先触发专属诗句与微印记，每日一诗居中置底于时间线末尾（轻点复制）。
- **读写分离详情页**：单击进入只读详情，编辑态支持饮食单品明细增删改、运动时长/心率编辑、补传/删图、多图滑动灯箱（`1 / N`）与 AI 重算；长按支持编辑、`÷2` 折半、再记一次、软删 3 秒撤销与回收站恢复。

### 4. AI 直连、纠错优先重算与食物校准库
- **多供应商独立 Key**：支持商汤 / Kimi / 智谱 / DeepSeek 预设与自定义 OpenAI 兼容端点；`providerKeys` 按供应商 `id` 隔离存储（兼容旧版 URL 索引），同端点多配置互不覆盖。
- **AI 重算纠错优先**：手动修正记录后点击 AI 重算，携带编辑后实时快照与变更清单，并支持「附带原图 / 只按文字重算」切换。
- **个人食物热量校准库**：饮食详情一键「存为校准」，设置中心独立管理；AI 拆解、重算与复盘按关键词优先注入最多 30 项基准。
- **AI 复盘与轻量建议**：按天归档对话、一键周复盘、「上下文已同步」摘要，以及「下一餐吃什么 / 今日营养缺口」快捷胶囊。

### 5. 趋势、搜索、流式备份与隐私锁
- **多维趋势与全局搜索**：支持 `14天 / 30天 / 90天 / 全部` 切换，公式与图例说明收进轻点 `Tooltip`；「个人目标与偏好」的 **运动消耗折算额度** 支持 `0–100%` 滚轮与键盘任意整数输入；全局搜索支持关键词检索与高亮跳转。
- **流式离线备份**：在 `Isolate.run()` 中基于文件流编解码 `.zip` 备份，避免大量高清照片导致内存暴涨；可选是否包含 AI 配置与 Key，并追踪 14 天未备份提醒。
- **本机隐私锁**：4–6 位数字 PIN 采用 **PBKDF2-HMAC-SHA256**（随机 16 字节盐 + 常量时间比对，旧版 SHA-256 解锁时自动无感升级）及切后台 ≥15 秒自动重锁。

---

## 本地开发与构建

```bash
cd mobile
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run --no-pub -d <device_id>
```

### Android / iOS 构建

```bash
cd mobile
flutter build apk --release
flutter build ios --release --no-codesign
```

在 [pubspec.yaml](pubspec.yaml) 递增版本号并推送至主分支（或推送 `v*` 标签 / 手动触发）时，`.github/workflows/mobile-build.yml` 会自动构建 `Delta-v<version>-ios-unsigned.ipa` 与 `Delta-v<version>-android.apk`，并结合根目录 [`CHANGELOG.md`](../CHANGELOG.md) 自动发布 GitHub Release。
