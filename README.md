# Delta · 轻迹

时间线优先的个人减脂与生活日志应用（.NET 10 + SQLite + React + Tailwind + EasyTier Sidecar）。

## 核心特性

- **时间线优先（Journal-First）**：单表 `entries`（主干字段 + JSON `payload`）统一收纳饮食、运动、体重与睡眠/体感随记。
- **AI 结构化解析 + 轻量确认**：发送文字或餐食/运动截图，AI 拆解为待确认草稿；支持饮食 `÷2` 双人份一键折算、在线编辑、快捷纯手记（无 Key 也可用）。
- **SQLite 算账与趋势**：7 日体重移动均线双折线图、14 日热量摄入与运动消耗柱状图；AI 对话自动注入精简动态状态快照，避免塞爆上下文。
- **便宜/免费模型友好**：支持 OpenAI 兼容接口，内置 **DeepSeek + 智谱免费视觉（`glm-4v-flash`）** 自动分流路由（无图走主模型，传图自动切视觉模型）。
- **家庭 Linux + EasyTier 穿透**：仓库自带 `docker-compose.yml`，以 Sidecar 方式与 EasyTier 编排，零云服务器迁移成本。

## 家里 Linux 一键部署（Docker + EasyTier）

```bash
cp .env.example .env
# 编辑 .env，填入 AI Key 与自己的 EASYTIER_NETWORK_NAME / EASYTIER_NETWORK_SECRET
docker compose up -d --build
```

查看 EasyTier 分配到的虚拟内网 IP：

```bash
docker exec delta-easytier easytier-cli peer
```

手机与电脑安装 EasyTier 客户端加入同一个 `network-name` 和 `network-secret` 后，浏览器访问 `http://<分配的虚拟IP>:5080` 即可使用（纯 HTTP 下也可直接点拍照/相册上传）。

> 本地仅调试应用不启动穿透时，可执行 `docker compose up -d --build delta`。

## WSL / 本地开发

1. 后端（默认监听 `http://localhost:5080`）：
   ```bash
   dotnet run --project backend/Delta.Api --urls http://localhost:5080
   ```
2. 前端热更新（另开终端，代理 `/api` 与 `/uploads` 到 5080）：
   ```bash
   cd frontend && npm install && npm run dev
   ```
3. 打包前端静态资源进 `.NET wwwroot`：
   ```bash
   cd frontend && npm run build
   ```
