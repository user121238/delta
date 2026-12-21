# Delta · 轻迹 — 项目总结

> 副标题：**记下三餐与风，静候微小的改变**  
> 定位：100% 纯本地（Local-First）、零服务器运维的个人减脂与生活日志 Flutter 客户端。

---

## 一、技术栈与仓库结构

- **客户端**：Flutter（Dart `^3.12.2`）+ 本地 SQLite（`sqflite` + `WAL` 模式）
- **AI 接入**：直连 OpenAI 兼容协议（支持文本主模型与视觉模型分流路由；内置商汤 SenseNova / Kimi K3 / 智谱 GLM-4 + 4V / DeepSeek 预设与自定义端点）
- **备份与迁移**：离线 `.zip / .json` 导入导出（`archive` + `Isolate.run()`），导出后记录本机 `lastBackupAt` 提醒备份；兼容忽略旧版备份中的历史同步字段
- **分发构建**：GitHub Actions（`.github/workflows/mobile-build.yml`）自动构建无签名 iOS `.ipa`（适配 LiveContainer / SideStore）与 Android `.apk`

> 注：早期 Web 前端（`frontend/`）、.NET 10 后端（`backend/`）、Docker 与家庭服务器局域网同步方案已下线并从仓库移除，当前仅保留纯本地 `mobile/` 客户端。

### 核心文件清单

```text
v:\Code\Delta
├── .github/workflows/mobile-build.yml  # CI 自动构建 iOS 无签 .ipa 与 Android .apk
├── CHANGELOG.md                        # 版本更新日志
├── docs/                               # 项目文档（功能清单、总结与约束）
└── mobile/
    ├── pubspec.yaml                    # 版本号与精简依赖
    ├── lib/
    │   ├── main.dart                   # 入口、双主题监听、5 格底栏壳、切后台 15s 清栈重锁、跨零点刷新
    │   ├── models/delta_models.dart    # 数据模型、AI 预设、BMR/TDEE、Backup 快照序列化
    │   ├── data/
    │   │   ├── app_db.dart             # SQLite(WAL)、串行写队列、搜索、MA7 双指针、主题与标签持久化、原子导入导出
    │   │   ├── backup_service.dart     # Isolate 离线 ZIP 编解码与 lastBackupAt 记录
    │   │   └── media_store.dart        # appDocDir/uploads/yyyyMM 相对路径存储与孤儿图清理
    │   ├── services/ai_client.dart     # OpenAI 兼容直连、双阶段 OCR、重算、补解析图片路由
    │   └── ui/
    │       ├── timeline_page.dart      # 时间线容器与手势协调
    │       ├── timeline/               # hero_band / week_calendar_strip / month_calendar_overlay /
    │       │                           # timeline_entry_row / record_composer_sheet / timeline_models
    │       ├── entry_detail_page.dart  # 读写分离详情页、单品明细编辑、AI 重算与图片管理
    │       ├── search_page.dart        # 全局防抖搜索（含请求序号防乱序）与分类筛选
    │       ├── trends_page.dart        # 能量/宏量、体重 MA7 折线图、14 日热量节奏柱状图
    │       ├── chat_page.dart          # AI 复盘对话、一键周复盘与关联记录小票
    │       ├── settings_page.dart      # 一级设置导航（含 backup 状态轻提醒）
    │       ├── settings/               # personal_goal / body_tags / ai_model / data_backup /
    │       │                           # trash / security / about / settings_shared
    │       └── widgets/shared_widgets.dart # 动态明暗双主题令牌、iOS 滚轮选择器、Markdown 气泡、多图灯箱
    └── test/                           # 数据库/备份单测与核心页面 Widget 测试
```

---

## 二、当前核心能力

1. **离线优先 SQLite（WAL）数据内核**：`entries`（单表主干字段 + JSON `payload`）、`messages` 与 `settings`（个人目标、自定义状态标签选项、AI 配置、本机 PIN 哈希、`lastBackupAt`）。
2. **完整记录闭环**：AI 智能拆解（最多 9 张图、双阶段 OCR、无网进 `pending_ai` 队列）、快捷手记、常记一键复记、饮食 `÷2` 折半、详情页读写分离与单品编辑、AI 重算、软删 3 秒撤销与回收站彻底清空。
3. **趋势与全局检索**：14天 / 30天 / 90天 / 全部体重趋势与 7 日均线、周均速率与预计达标日期、14 日热量节奏（动态匹配运动折算系数）、全局分词搜索与时间线高亮定位。
4. **隐私、主题与备份**：4~6 位纯数字本机 PIN 锁（切后台 ≥15s 自动清栈上锁）；**浅色 / 深色 / 跟随系统**三档外观主题实时切换与持久化（覆盖日历选中态、趋势图表与提示胶囊、空日期占位柱、吸顶筛选栏与系统栏亮暗色）；离线 `.zip / .json` 导入导出（支持是否包含 AI 配置与 Key）、一级设置页备份超期轻提醒（>14 天或从未备份且有记录时呈琥珀色提示）。

---

## 三、后续可选演进

- **AI 密钥模型升级**：`providerKeys` 从按 `normalized baseUrl` 索引升级为按 provider `id` 隔离，进一步杜绝同域名多账号耦合。
- **本机安全增强**：PIN 改用随机盐 + PBKDF2 / 平台安全存储，修改或关闭 PIN 前验证旧密码。
- **大容量备份优化**：当历史图片量显著增长时，为 `BackupService` 引入流式 ZIP 编解码降低内存峰值。
- **系统健康数据（二期可选）**：评估 Android Health Connect / iOS HealthKit（需结合侧载签名权限约束）。
