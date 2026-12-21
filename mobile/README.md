# Delta · 轻迹（纯本地 Flutter 客户端）

离线优先（**Local-First**）、零服务器运维的个人减脂与生活日志客户端，基于 Flutter + 本地 SQLite（WAL）构建，直连 OpenAI 兼容多模态 API，专为 **iOS 无签名侧载（LiveContainer / SideStore）** 与 **Android** 设计。

最新版安装包可在仓库 [Releases](https://github.com/user121238/delta/releases) 直接下载：
- **iOS（无签名侧载）**：`Delta-v*-ios-unsigned.ipa`（适配 LiveContainer / SideStore，零受限 Entitlement）
- **Android**：`Delta-v*-android.apk`

---

## 核心特性

- **100% 纯本地可用（Local-First）**：
  - 所有记录、对话、压缩缩略图、7 日体重移动均线、14 日热量节奏、7 日小结统计全部在本地 SQLite 完成。
  - 无网或 AI 超时时可先保存为 `pending_ai` 待解析草稿，联网后顶部一键批量补全。
- **极简时间线与 1:1 手势交互**：
  - 5 格底部导航集成中央「+ 记一笔」抽屉入口，支持「AI 智能拆解」与「快捷手记」切换，支持常记一键复记、多图上传（最多 9 张，横向缩略条带 `1 / 2 / 3` 序号角标）与任意往期日期补记。
  - 周日历条、日期 Hero 卡片与分类列表（全部 / 饮食 / 运动 / 体重 / 随记）均支持 1:1 跟手左右滑动；顶部居中月份可展开固定 6 行悬浮月历，未来日期自动锁定防误触。
  - Hero 底部内置自定义「每日状态标签」（默认 `晚睡 / 酸痛 / 高钠 / 储水`），可在设置页新增、重命名（同步历史记录）、删除与恢复默认。
  - 详情页采用读写分离设计，支持食物单品明细增删改、运动时长/心率编辑、补传/删图、AI 重算、`÷2` 折半、多图滑动灯箱、长按快捷菜单、3 秒撤销删除与回收站恢复。
- **趋势页、全局搜索与 AI 复盘**：
  - 趋势页支持 `14天 / 30天 / 90天 / 全部` 切换，展示今日能量账本、三大营养素进度条、`7日距离 · 均心率 · 7日均重` 周小结条、周均变化速率与预计达标日期、目标「已达标」徽标、交互式体重 7 日均线图及 14 日热量节奏柱状图。
  - 全局搜索支持按标题、原文、食物明细、AI 点评与日期分词检索并跳回时间线高亮定位。
  - AI 复盘支持按天归档、顶栏一键「周复盘」、Markdown 气泡、图片灯箱、草稿确认与点击关联记录卡片直达详情页。
- **设置、离线备份与安全**：
  - 设置页采用 iOS 分组卡片收纳为 7 个二级页面：个人目标与偏好、每日状态标签、AI 模型设置、数据备份与恢复、回收站、隐私锁与安全、关于 Delta。
  - 离线 `.zip / .json` 备份与恢复使用 `Isolate.run()` 编解码，导出可选「不含 AI 密钥」或「含 AI 配置与密钥」；导出后持久化记录本机 `lastBackupAt`（不随备份导入被覆盖），一级设置页实时显示 `尚未备份 / 今天已备份 / N 天前备份`；导入旧版含同步字段的备份时自动兼容忽略。
  - 支持 4~6 位纯数字本机 PIN 锁、切后台 ≥15 秒自动清栈上锁与跨零点自动刷新。

---

## 本地开发与校验

环境要求：Flutter `3.44.8`（stable），版本号在 [pubspec.yaml](pubspec.yaml) 中维护。

```bash
cd mobile
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

### Android 真机调试与打包

```bash
cd mobile
flutter run -d <device_id>
flutter build apk --release
```

### iOS 无签名包（macOS / CI）

```bash
cd mobile
flutter build ios --release --no-codesign
```

在 [pubspec.yaml](pubspec.yaml) 递增新版本号并推送至主分支（或推送 `v*` 标签 / 手动触发）时，`.github/workflows/mobile-build.yml` 会自动构建 `Delta-v<version>-ios-unsigned.ipa` 与 `Delta-v<version>-android.apk`，并结合根目录 [`CHANGELOG.md`](../CHANGELOG.md) 自动发布对应 GitHub Release。
