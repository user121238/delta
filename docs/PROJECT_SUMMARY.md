# Delta · 轻迹 — 项目总结与待完善清单

> 副标题：**记下三餐与风，静候微小的改变**  
> 定位：时间线优先（Journal-First）的个人减脂、通勤骑行、饮食、体重与生活随记应用。

---

## 一、技术栈与仓库结构

- **后端**：.NET 10（`net10.0` Minimal API） + SQLite（WAL 模式）
- **前端**：React + TypeScript + Vite + Tailwind CSS（静态构建后直接托管于 `backend/Delta.Api/wwwroot`）
- **关键前端依赖**：`heic-to`（`1.6.7` / `libheif 1.23.7`，浏览器端直接解码苹果 HDR/tmap `.heic`/`.heif` 并压至 `<=1024px` JPEG）、`react-markdown` + `remark-gfm`
- **AI 接入**：OpenAI 兼容协议，支持文本主模型与视觉模型分流路由（当前默认：商汤 `sensenova-6.9-flash`；内置 SenseNova / 智谱 / DeepSeek 多渠道预设与独立 Key 记忆）
- **部署与内网穿透**：Docker（`linux/arm64`，`network_mode: host`） + EasyTier

### 核心文件清单

```text
v:\Code\Delta
├── backend/Delta.Api/
│   ├── Program.cs                 # 入口、静态资源、PIN 门禁中间件、全量 .zip 备份导出及 /api/* 路由
│   ├── Data/DeltaDb.cs            # SQLite WAL 建表/迁移、在线热备、账本聚合、趋势计算、动态上下文快照
│   ├── Models/Contracts.cs        # 前后端 DTO 与配置/鉴权/导出模型
│   └── Services/
│       ├── AiClient.cs            # OpenAI 兼容客户端、双阶段识图 OCR、热量重算与复盘对话（含 occurred_time）
│       └── MediaStore.cs          # /uploads/yyyyMM 媒体存储与 DataURL 转换
├── frontend/
│   ├── index.html                 # 页面入口、站点图标与 PWA 元标签
│   ├── public/                    # manifest.webmanifest / favicon.svg / favicon.ico / apple-touch-icon.png / icon-192.png
│   └── src/
│       ├── api.ts                 # API 客户端、PIN 401 处理、图片批压缩进度回调、HEIC 解码、备份导出
│       ├── types.ts               # 前端类型定义
│       └── components/
│           ├── TopSummaryBar.tsx  # 吸顶顶栏（Delta 徽标、当日热量/消耗/体重概览、待确认提醒）
│           ├── ComposerBar.tsx    # AI 智能入账（分阶段进度提示）/ 快捷纯手记、日期选择、多图上传（最多 9 张）
│           ├── TimelineFeed.tsx   # 时间线卡片流、分类筛选、回收站、行内编辑/AI 重算、÷2 与二次确认删除
│           ├── ChatDrawer.tsx     # AI 复盘对话（手机端全高卡片、按天分组、气泡 Markdown、关联草稿确认、细滚动条）
│           ├── DateFilterBar.tsx  # 共享日历筛选条（今天 / 昨天 / 日历弹窗 / 全部）
│           ├── TrendsPanel.tsx    # 今日宏量营养汇总、7 日体重移动均线图、14 日热量柱状图
│           ├── SettingsModal.tsx  # 个人目标、AI 渠道预设与 Key 来源识别/恢复默认、备份导出与锁定按钮
│           └── MarkdownView.tsx   # 气泡 Markdown 渲染组件
├── scripts/
│   └── package-arm64.ps1          # 本地编译前端 + dotnet publish linux-arm64 打包脚本
├── Dockerfile                     # 多阶段源码构建镜像
├── Dockerfile.prebuilt            # 基于本地 publish 产物的轻量 ARM64 运行时镜像
└── docker-compose.yml             # Delta 主服务与可选 EasyTier Sidecar 编排
```

---

## 二、当前已实现能力

1. **单表核心数据结构（SQLite WAL）**
   - `entries`：主干字段（`occurred_date`、`occurred_at`、`kind`、`status`、`summary`、`deleted_at`）+ 弹性 JSON `payload`，统一覆盖 `meal`（饮食明细与热量）、`workout`（运动消耗）、`weight`（体重 `kg` 与自动换算 `斤`）、`note`（睡眠/体感/随记）。
   - `messages`：AI 复盘会话持久化，支持最多拉取 500 条及单轮关联多条记录（`linked_entry_ids`）。
   - `settings`：用户目标（身高、目标体重、每日热量预算）与 AI 模型配置持久化。

2. **AI 结构化入账与安全确认闭环**
   - **草稿机制**：AI 抽取的新记录默认为 `draft`，待用户在时间线或对话气泡内点击确认后转为 `confirmed` 并计入当日总账与趋势统计；快捷手记直接保存为 `confirmed`。
   - **双人份与卡路里编辑**：饮食卡片支持一键 `÷2` 折半、`items` 明细增删改自动汇总，以及「AI 重算」按描述/图片重新估算。
   - **多图事件拆分**：支持单次最多上传 9 张图片（含 iOS `.heic`/`.heif`），并发 OCR 后按场景拆分为多条独立记录并绑定各自的 `media_indexes`。
   - **软删除与恢复**：前端删除需两步确认，删除后进入「回收站」支持「恢复」与「彻底删除」；AI 复盘上下文自动注入回收站 `#id`，支持在对话中通过 `restore_ids` 找回误删记录。

3. **时间线、趋势与移动端交互**
   - 时间线与 AI 复盘对话共享 `DateFilterBar` 日历筛选（默认聚焦单日、非吸顶日期头、切日期不触发外层页面跳动）。
   - 手机端 AI 复盘卡片撑满视口至底部导航栏，气泡与 `aiComment` 支持完整 Markdown（GFM）渲染。
   - 趋势页提供 7 日体重 + 7 日移动均线双折线图，以及 14 日热量摄入/运动消耗对照柱状图。

---

## 三、当前运行与部署拓扑（PBEM00 家用服务器）

- **宿主机**：OPPO R17（PBEM00，Android 10 / 4.9.337 内核 / Debian 12 ARM64 容器环境）
- **运行方式**：
  - 容器 `delta`（`mcr.microsoft.com/dotnet/aspnet:10.0` ARM64，`restart: unless-stopped`，`network_mode: host`）
  - 内存限制：`DOTNET_GCHeapHardLimit=0x18000000`（384 MB）
  - 监听端口：`DELTA_PORT=80`（`ASPNETCORE_URLS=http://0.0.0.0:80`）
  - 数据卷挂载：`./data:/app/data`（持久化 `delta.db` 与 `uploads/`）
  - 敏感环境变量存放于宿主机 `.env`（`chmod 600`，不入 Git）
- **双通道访问**：
  - **EasyTier 虚拟内网**：`http://10.126.126.1`（复用 Debian 侧已有 `easytier` 容器）
  - **家庭局域网直连**：`http://192.168.31.59`（通过 Android 侧 `/data/linux/bin/linux_ctl.sh expose 80 tcp` 映射至 `wlan0` 80 端口，已清理早期 5080 规则）

---

## 四、后续待完善清单（Roadmap）

### P0 · 数据安全与备份（优先落地）
- [x] **单用户访问门禁**：`DELTA_ACCESS_PIN` 环境变量控制，未配置时默认放行；配置后校验 `delta_auth` Cookie 或 `X-Delta-Pin` 请求头保护 `/api/*` 与 `/uploads/*`，前端提供 PIN 解锁界面与「锁定离开」入口。
- [x] **一键导出与双向导入恢复**：后端 `GET /api/export` 通过 SQLite `BackupDatabase` 在线热备生成一致库文件，打包 `delta-backup.db` + `export.json` + 全部 `uploads/` 为 `.zip` 下载；`POST /api/import` 支持 `.zip` / `.json` / `.db` 双向导入（支持「增量合并去重」与「整库覆盖恢复」，覆盖前自动保留还原前快照），设置弹窗内置导入导出操作区。
- [ ] **宿主机定时自动热备**：在 PBEM00 增加 cron 定时备份脚本并通过 EasyTier 同步至主力机/NAS（待宿主机上线后配置）。

### P1 · 移动端体验与 AI 精度
- [x] **PWA 主屏幕全屏支持**：已补充 `frontend/public/manifest.webmanifest` 及 `apple-mobile-web-app-capable` 元标签，添加到手机主屏幕可全屏使用。
- [x] **补记精准发生时间（`occurred_time`）**：AI 抽取支持可选 24 小时制 `occurred_time`（`HH:mm`），`Program.cs` 入库优先采用该时间，未提及再回退当前时刻。
- [x] **窄屏滚动条与加载反馈**：为 `ChatDrawer` 消息区应用 `.thin-scrollbar` 细滚动条；`ComposerBar` 与 `ChatDrawer` 复用 `compressImageFiles` 展示图片处理进度与 AI 识图阶段提示。
- [x] **API Key 来源提示与恢复默认**：`AiConfigView` 返回 `primarySource` / `visionSource` / `hasDbOverride`，设置弹窗标注来源（`.env` / 数据库覆盖）并提供 `POST /api/settings/reset-ai`（「恢复 .env 默认」）。

### P2 · 宿主机运维与长期稳定性
- [ ] **部署新版 ARM64 产物并验证整机重启自恢复**：本地 `dist/pbem00-delta` 已重新打包完成；待 EasyTier/局域网连通 PBEM00 后同步升级（保留线上 `.env` 与 `data/`）并验证重启后 `tcp 80` 规则自恢复。
- [ ] **资源水位观察**：持续使用数周后检查一次 `uploads/` 磁盘增长与 `docker stats` 内存表现，评估是否需要更激进的图片分辨率或旧图归档策略。

### P3 · 离线移动客户端（Flutter · iOS 侧载为主）
- [ ] **落地 Flutter Offline-First 客户端**：规划文档见 [MOBILE_FLUTTER_PLAN.md](MOBILE_FLUTTER_PLAN.md)（本地 SQLite + `.zip` 与 PBEM00 互导 + 直连 AI + GitHub Actions 无签名 `.ipa` 供 LiveContainer / SideStore 侧载；二期再评估 Apple HealthKit）。
