# Delta · 轻迹 — 项目总结与待完善清单

> 副标题：**记下三餐与风，静候微小的改变**  
> 定位：时间线优先（Journal-First）的个人减脂、通勤骑行、饮食、体重与生活随记应用。

---

## 一、技术栈与仓库结构

- **后端**：.NET 10（`net10.0` Minimal API） + SQLite（WAL 模式）
- **前端**：React + TypeScript + Vite + Tailwind CSS（静态构建后直接托管于 `backend/Delta.Api/wwwroot`）
- **关键前端依赖**：`heic-to`（`1.6.7` / `libheif 1.23.7`，浏览器端直接解码苹果 HDR/tmap `.heic`/`.heif` 并压至 `<=1024px` JPEG）、`react-markdown` + `remark-gfm`
- **AI 接入**：OpenAI 兼容协议，支持文本主模型与视觉模型分流路由（当前主力方案：智谱免费组合 `glm-4-flash-250414` 负责 JSON/对话 + `glm-4v-flash` 负责单图 OCR；亦兼容 DeepSeek 混合模式）
- **部署与内网穿透**：Docker（`linux/arm64`，`network_mode: host`） + EasyTier

### 核心文件清单

```text
v:\Code\Delta
├── backend/Delta.Api/
│   ├── Program.cs                 # 入口、静态资源与全部 /api/* 路由、.env 加载
│   ├── Data/DeltaDb.cs            # SQLite WAL 建表/迁移、账本聚合、趋势计算、动态上下文快照
│   ├── Models/Contracts.cs        # 前后端 DTO 与配置模型
│   └── Services/
│       ├── AiClient.cs            # OpenAI 兼容客户端、双阶段识图 OCR、热量重算与复盘对话
│       └── MediaStore.cs          # /uploads/yyyyMM 媒体存储与 DataURL 转换
├── frontend/
│   ├── index.html                 # 页面入口与图标声明
│   ├── public/                    # favicon.svg / favicon.ico / apple-touch-icon.png / icon-192.png
│   └── src/
│       ├── api.ts                 # API 客户端、9 图限制、HEIC 解码与 Canvas 压缩、日期工具
│       ├── types.ts               # 前端类型定义
│       └── components/
│           ├── TopSummaryBar.tsx  # 吸顶顶栏（Delta 徽标、当日热量/消耗/体重概览、待确认提醒）
│           ├── ComposerBar.tsx    # AI 智能入账 / 快捷纯手记、日期选择、多图上传（最多 9 张）
│           ├── TimelineFeed.tsx   # 时间线卡片流、分类筛选、回收站、行内编辑/AI 重算、÷2 与二次确认删除
│           ├── ChatDrawer.tsx     # AI 复盘对话（手机端全高卡片、按天分组、气泡 Markdown、关联草稿确认）
│           ├── DateFilterBar.tsx  # 共享日历筛选条（今天 / 昨天 / 日历弹窗 / 全部）
│           ├── TrendsPanel.tsx    # 今日宏量营养汇总、7 日体重移动均线图、14 日热量柱状图
│           ├── SettingsModal.tsx  # 个人目标、AI 渠道预设（智谱免费组合 / DeepSeek 混合）配置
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
- [ ] **单用户访问门禁**：目前 `/api/*` 与 `/uploads/*` 在局域网 80 端口与 EasyTier 上无鉴权暴露。增加可选环境变量 `DELTA_ACCESS_PIN` + 轻量 Cookie/Token 校验（未配置时默认放行，兼容现有无密码调试习惯）。
- [ ] **自动化热备与一键导出**：在 PBEM00 增加定时 `sqlite3 .backup` + `uploads/` 增量同步（通过 EasyTier 备份至主力机/NAS），并在后端提供 `/api/export` 导出完整压缩包或 JSON。

### P1 · 移动端体验与 AI 精度
- [ ] **PWA 主屏幕全屏支持**：补充 `frontend/public/manifest.webmanifest` 及 `apple-mobile-web-app-capable` 元标签，添加到手机主屏幕后隐藏浏览器地址栏。
- [ ] **补记精准发生时间（`occurred_time`）**：目前跨天补记（如“昨天不到 12 点就睡了”）入库时 `occurred_at` 时间部分固定取当前 `DateTime.Now`，容易让昨天的卡片显示为当前时刻；改为允许 AI 输出可选 `HH:mm`，未提及再回退当前时间。
- [ ] **窄屏滚动条与加载反馈**：收细或隐藏手机端聊天列表内部原生滚动条；多图（6–9 张）上传识别时展示分阶段进度（“压缩图片 → 识图解析 → 整理入账”），避免弱网或免费接口限流时误判卡死。
- [ ] **API Key 来源提示**：在设置弹窗中明确区分“当前使用 `.env` 环境变量”与“数据库已覆盖 Key”，并提供一键恢复使用环境变量。

### P2 · 宿主机运维与长期稳定性
- [ ] **验证手机整机重启自恢复**：确认 PBEM00 断电重启后 `/data/linux/exposed_ports.conf` 中的 `tcp 80` 规则是否由启动脚本自动重新下发（保障重启后局域网 `192.168.31.59` 仍可用）。
- [ ] **资源水位观察**：持续使用数周后检查一次 `uploads/` 磁盘增长与 `docker stats` 内存表现，评估是否需要更激进的图片分辨率或旧图归档策略。
