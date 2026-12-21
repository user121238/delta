# Delta · 轻迹

> 记下三餐与风，静候微小的改变。

**100% 纯本地（Local-First）** 的个人减脂与生活日志移动应用，基于 **Flutter + 本地 SQLite（WAL）** 构建，零服务器运维、直连 OpenAI 兼容多模态 API，并支持离线 `.zip / .json` 备份与恢复。

最新版安装包可在仓库 [Releases](https://github.com/user121238/delta/releases) 下载：
- **iOS（无签名侧载）**：`Delta-v*-ios-unsigned.ipa`（适配 LiveContainer / SideStore，零受限 Entitlement）
- **Android**：`Delta-v*-android.apk`

---

## 核心特性

- **纯本地离线优先**：全部记录、对话、缩略图、趋势计算（7 日体重移动均线 / 14 日热量节奏 / 周变化速率与预计达标日期）均在本地 SQLite 完成，无网或 AI 超时可先暂存 `pending_ai` 待解析队列。
- **时间线与手势体验**：周日历条、日期 Hero 卡片与分类列表 1:1 跟手左右滑动，悬浮固定 6 行月历，支持自定义「每日状态标签」（新增 / 重命名同步历史 / 删除 / 恢复默认）。
- **AI 直连与多图拆解**：支持直连 OpenAI 兼容多模态接口（商汤 SenseNova / Kimi K3 / 智谱 GLM-4 + 4V / DeepSeek 或自定义端点），单次最多 9 张图并支持双阶段视觉 OCR 分流与实时进度反馈。
- **读写分离详情与全局搜索**：详情页默认只读，编辑态支持饮食单品明细增删改、运动时长/心率编辑、补传/删图及 AI 重算；全局搜索支持关键词分词检索、分类筛选与一键跳回时间线高亮定位。
- **离线备份与隐私锁**：`Isolate.run()` 打包/解包 `.zip` 备份（可选是否含 AI 配置与 Key），记录本机 `lastBackupAt` 并在一级设置页展示备份提醒（超过 14 天或从未备份柔和琥珀色提示）；支持 4~6 位数字本机 PIN 锁与切后台 15 秒自动重锁。

---

## 文档导航

- [mobile/README.md](mobile/README.md)：移动端开发、真机调试与 CI 打包说明
- [docs/MOBILE_FEATURES.md](docs/MOBILE_FEATURES.md)：移动端当前完整功能清单
- [docs/PROJECT_SUMMARY.md](docs/PROJECT_SUMMARY.md)：项目架构总结与演进记录
- [docs/MOBILE_FLUTTER_PLAN.md](docs/MOBILE_FLUTTER_PLAN.md)：移动端核心设计约束与规划

---

## 快速开始

```bash
cd mobile
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

在 `mobile/pubspec.yaml` 递增版本号并推送至主分支（或推送 `v*` 标签 / 手动触发）时，`.github/workflows/mobile-build.yml` 会自动构建无签名 `.ipa` 与 `.apk`，并结合 [`CHANGELOG.md`](CHANGELOG.md) 自动发布 GitHub Release。
