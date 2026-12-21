# Delta · 轻迹 — 纯本地 Flutter 客户端设计约束与演进规划

> 定位：100% 纯本地（Local-First）、零服务器运维的个人减脂与生活日志客户端，iOS 主力通过 **GitHub Actions 无签名打包 `.ipa`** 配合 **LiveContainer / SideStore** 侧载使用，兼顾 Android `.apk`。

---

## 一、核心设计原则与约束

1. **本地 SQLite 即唯一事实源（Local-First）**
   - 录入、时间线筛选、编辑、`÷2` 折半、软删恢复、7 日均线与 14 日热量计算、全局搜索、历史复盘对话全部本地完成。
   - **有网时 AI 直连**：手机端直接通过 OpenAI 兼容 HTTPS 协议调用商汤 SenseNova / Kimi K3 / 智谱 / DeepSeek 或自定义端点；无网或超时先存为 `pending_ai` 待解析草稿，联网后一键补全。
2. **纯本地离线备份与历史兼容**
   - 使用离线 `.zip`（`export.json` + `uploads/`）与 `.json` 实现跨设备迁移与容灾恢复，编解码运行在 `Isolate.run()`。
   - 数据库中仅存相对路径（如 `/uploads/202612/xxx.jpg`），绝不存沙盒绝对路径，防止重签或容器重建后图片失效。
   - 本机 `lastBackupAt` 仅存本地 `settings` 表，不随备份导入被覆盖；反序列化旧版备份时自动忽略已下线的同步字段，确保历史备份 100% 可用。
3. **LiveContainer / SideStore 侧载约束**
   - **零受限 Entitlement**：当前阶段不接入 Apple HealthKit、iCloud CloudKit、Push Notifications 或 App Groups Widget，避免免费个人签名 / LiveContainer 权限裁剪闪退。
   - **无专属 Keychain Group 强依赖**：设置与备份隔离在应用沙盒内，保证容器重建或备份恢复行为一致。
   - **文件共享支持**：iOS `Info.plist` 开启 `UIFileSharingEnabled` 与 `LSSupportsOpeningDocumentsInPlace`，配合系统文件选择器完成离线备份导入/导出。

---

## 二、当前架构概览（`mobile/`）

- `lib/main.dart`：5 格底部导航壳、切后台 15s 清栈重锁、跨零点自动滚动日期。
- `lib/models/delta_models.dart`：不可变模型、AI 预设、Mifflin-St Jeor 代谢估算、`ExportSnapshot`。
- `lib/data/app_db.dart`：SQLite（WAL）、settings 串行写队列、原子事务导入导出、双指针 MA7 趋势计算、`lastBackupAt`、自定义每日状态标签。
- `lib/data/backup_service.dart`：`Isolate.run()` 离线 `.zip / .json` 导出（自动更新 `lastBackupAt`）与增量合并/整库覆盖导入。
- `lib/data/media_store.dart`：本地图片存储、DataURL 转换与孤儿文件清理。
- `lib/services/ai_client.dart`：OpenAI 兼容多模态解析、双阶段 OCR、重算与离线补解析 `media_indexes` 路由。
- `lib/ui/`：时间线（模块化拆分至 `ui/timeline/`）、读写分离详情页、全局搜索、趋势页、AI 复盘对话与 7 个独立设置二级页（`ui/settings/`）。

---

## 三、阶段进度

- [x] **Stage 1 · 本地数据内核与离线备份**：SQLite（WAL）、媒体相对路径存储、`.zip / .json` 备份与历史兼容。
- [x] **Stage 2 · AI 直连与离线待解析队列**：多模型路由、双阶段 OCR、`pending_ai` 批量补解析与图片索引保护。
- [x] **Stage 3 · 核心 UI 与交互闭环**：时间线 1:1 手势、悬浮月历、详情页读写分离与单品编辑、全局搜索、趋势多维度、周复盘、自定义每日状态标签、关于页与往期日志。
- [x] **Stage 4 · 仓库收口为纯本地客户端**：移除 Web/Backend/Docker 与家庭服务器同步，增加 `lastBackupAt` 与超期轻提醒。
- [x] **Stage 5 · 双主题外观**：支持浅色 / 深色 / 跟随系统三档实时切换与暗色对比度适配（仅本机生效，不污染备份）。
- [x] **Stage 6 · GitHub Actions 自动打包**：自动构建并发布无签名 `.ipa` 与 `.apk`。
- [ ] **Stage 7 · 后续可选增强**：AI Key 按 provider `id` 隔离、PIN 随机盐 + PBKDF2 / 安全存储、流式 ZIP 编解码、按需评估 HealthKit / Health Connect。
