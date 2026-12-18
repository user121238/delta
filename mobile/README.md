# Delta · 轻迹（移动端离线客户端）

离线优先（**Local-First**）的个人减脂与生活日志客户端，基于 Flutter + 本地 SQLite 构建，专为 **iOS 无签名侧载（LiveContainer / SideStore）** 与 **Android** 设计，并保留与家庭 Web 服务端 `.zip` 备份及局域网 / EasyTier 推拉互通能力。

最新版安装包可在仓库 [Releases](https://github.com/user121238/delta/releases) 直接下载：
- **iOS（无签名侧载）**：`Delta-v*-ios-unsigned.ipa`（适配 LiveContainer / SideStore，零受限 Entitlement）
- **Android**：`Delta-v*-android.apk`

---

## 核心特性

- **完全离线可用（Local-First）**：
  - 所有记录、对话、压缩缩略图、7 日体重移动均线、14 日热量节奏、7 日小结统计全部在本地 SQLite 完成。
  - 无网或 AI 超时时可先保存为 `pending_ai` 待解析草稿，联网后顶部一键批量补全。
- **极简时间线与 1:1 手势交互**：
  - 5 格底部导航集成中央「+ 记一笔」抽屉入口，支持「AI 智能拆解」与「快捷手记」切换，支持多图上传（最多 9 张，横向缩略条带 `1 / 2 / 3` 序号角标防串图）与任意往期日期补记。
  - 周日历条、日期 Hero 卡片与分类列表（全部 / 饮食 / 运动 / 体重 / 随记）均支持 1:1 跟手左右滑动；顶部居中月份可展开固定 6 行悬浮月历，空白往期与未来日期自动锁定防误触。
  - Hero 底部内置轻量「身体状态微标签」（`晚睡` / `酸痛` / `高钠` / `储水`），持久化入库并自动关联至 AI 复盘上下文与体重趋势点位提示。
  - 支持饮食 `÷2` 折半、行内编辑、时间修改、AI 重算、长按二次确认删除（带 3 秒撤销 SnackBar）与回收站恢复。
- **趋势页与设置体验**：
  - 趋势页提供今日能量账本、三大营养素进度条、`7日距离 · 均心率 · 7日均重` 周小结条、目标「已达标」态切换、交互式体重 7 日均线图及 14 日热量节奏柱状图。
  - 设置页采用 iOS 分组卡片收纳为 5 个二级页面（个人目标与偏好、AI 模型设置、数据同步与备份、回收站、隐私锁与安全）；核心指标与营养素支持 iOS 滚轮选择（可一键切换精准键盘输入）。
  - 支持配置「运动消耗折算额度」（`0% 不吃回 / 50% 稳健 / 100% 全吃回`），支持添加/长按删除 AI 供应商、一键恢复默认预设与 **测试连接** 连通性检测。
- **AI 复盘与安全迁移**：
  - 按天归档复盘对话、支持 Markdown 气泡、图片灯箱、草稿确认与点击关联记录栏跳回时间线对应卡片。
  - `.zip` 离线备份与 Web 服务端 100% 互通；导出时可自选「不含 AI 密钥」或「含 AI 配置与密钥一并导出」，增量合并导入同名/同配置供应商时自动追加数字后缀（`2`、`3`…）并保留各自独立 Key；向家庭服务器推送默认隔离 API 密钥。

---

## 本地开发与校验

环境要求：Flutter `3.44.8`（stable），项目版本号在 [pubspec.yaml](pubspec.yaml) 中维护（例如 `1.0.1+2`）。

```bash
cd mobile
flutter pub get
flutter analyze --no-fatal-infos
flutter test --timeout 20s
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

在 [pubspec.yaml](pubspec.yaml) 递增新版本号并推送至主分支（或推送 `v*` 标签 / 手动触发）时，`.github/workflows/mobile-build.yml` 会自动构建 `Delta-v<version>-ios-unsigned.ipa` 与 `Delta-v<version>-android.apk`，并结合根目录 [`CHANGELOG.md`](../CHANGELOG.md) 自动发布对应 GitHub Release；日常代码或文档提交不会重复触发打包。
