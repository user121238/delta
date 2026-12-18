# Delta · 轻迹

> 记下三餐与风，静候微小的改变。

时间线优先（Journal-First）的个人减脂与生活日志应用，包含两套可独立运行且数据互通的客户端：
- **家庭服务端 / Web PWA 版**：`.NET 10` + `SQLite (WAL)` + `React` + `Tailwind CSS` + 可选 `EasyTier` Sidecar
- **离线优先移动客户端**（见 [mobile/README.md](mobile/README.md)）：`Flutter`（iOS 无签名 `.ipa` 侧载 + Android `.apk`），本地 SQLite 秒开，与服务端 `.zip` 备份 100% 互通

---

## Web 版核心特性

- **时间线优先（Journal-First）**：单表 `entries`（主干字段 + JSON `payload`）统一收纳饮食、运动、体重与随记；支持按天聚焦、`DateFilterBar` 日历筛选（今天 / 昨天 / 日历弹窗 / 全部）与回收站软删恢复。
- **AI 结构化解析与确认闭环**：
  - 发送文字或餐食/运动截图（单次最多 9 张，客户端自动完成 `.heic` / `.heif` 解码与压缩），并发 OCR 后按场景拆分为多条待确认草稿，并自动提取 `occurred_time` 精确时段。
  - 支持饮食 `÷2` 双人份一键折半、明细编辑、AI 热量重算、快捷纯手记（无 Key 可用）。
- **AI 复盘对话与算账趋势**：
  - 7 日体重移动均线双折线图、14 日热量摄入与运动消耗柱状图、今日宏量营养与高钠提示；AI 复盘自动注入精简动态状态快照（含回收站 `#id`，支持对话内恢复误删记录）并支持完整 GFM Markdown 渲染。
- **多渠道 OpenAI 兼容路由**：内置 **商汤 SenseNova / Kimi K3 / 智谱 GLM-4 + 4V / DeepSeek** 预设与独立 Key 管理，无图走主模型、传图自动切视觉模型；支持 `.env` 默认配置与「恢复 `.env` 默认」。
- **访问门禁与全量备份迁移**：
  - 可选 `DELTA_ACCESS_PIN` 单用户访问门禁（Cookie / `X-Delta-Pin` 保护 `/api/*` 与 `/uploads/*`）。
  - 一键导出包含 SQLite 热备库 `delta-backup.db`、`export.json` 与全部 `uploads/` 的 `.zip` 备份包，支持 `.zip` / `.json` / `.db` 增量合并去重或整库覆盖恢复，并支持添加为手机 PWA 主屏幕应用。

---

## Docker 部署（家庭 Linux + EasyTier）

```bash
cp .env.example .env
# 编辑 .env，填入 DELTA_PORT / DELTA_ACCESS_PIN 与 AI 接口配置
docker compose up -d --build
```

如宿主机尚未运行 EasyTier，可同时启用内置 EasyTier Sidecar（先在 `.env` 配好 `EASYTIER_NETWORK_NAME` 与 `EASYTIER_NETWORK_SECRET`）：

```bash
docker compose --profile easytier up -d --build
```

查看 EasyTier 分配到的虚拟内网 IP：

```bash
docker exec delta-easytier easytier-cli peer
```

手机或电脑加入同一 EasyTier 网络或家庭局域网后，浏览器访问 `http://<宿主机IP>:<DELTA_PORT>` 即可使用。

---

## 本地开发（WSL / Windows / Linux）

1. **后端（`.NET 10`，默认监听 `http://localhost:5080`）**：
   ```bash
   dotnet run --project backend/Delta.Api --urls http://localhost:5080
   ```
2. **前端热更新（另开终端，代理 `/api` 与 `/uploads` 到 `5080`）**：
   ```bash
   cd frontend && npm install && npm run dev
   ```
3. **打包前端静态资源进 `.NET wwwroot`**：
   ```bash
   cd frontend && npm run build
   ```

---

## 移动版客户端（iOS 侧载 / Android）

离线优先移动版位于 [`mobile/`](mobile/README.md)，安装包由 GitHub Actions 自动构建并发布至 [Releases](https://github.com/user121238/delta/releases)（`Delta-v*-ios-unsigned.ipa` 与 `Delta-v*-android.apk`）。
更多开发、侧载与迁移说明请查看 [mobile/README.md](mobile/README.md)。
