# MyTesla Windows 24h 服务端部署手册

本手册帮助你在家里 24 小时开机的 Windows 电脑上部署 **PostgreSQL + TeslaMate + MyTesla FastAPI 后端**，并通过 **Tailscale** 让 iPhone 随时随地加密回连（¥0 服务器费、¥0 API 费、免备案、免审核）。

---

## 第一步：配置 WSL2 内存上限与 Docker Desktop

1. 安装 **Docker Desktop for Windows**（后端使用 WSL2）。
2. 将 `windows\.wslconfig.example` 复制到 `C:\Users\<你的用户名>\.wslconfig`（限制 WSL2 最高占用 `2GB` 内存，避免长期运行膨胀）。
3. 打开 Docker Desktop → `Settings` → `General`，勾选 **Start Docker Desktop when you sign in to your computer**。
4. 在项目根目录复制 `.env.example` 为 `.env`，修改其中的密码与随机密钥：
   - `TM_DB_PASS`：强密码
   - `TM_ENCRYPTION_KEY`：32 位随机字符
   - `API_AUTH_TOKEN`：自定义 API 密钥（稍后填入 iPhone App）
   - `AMAP_API_KEY`（可选）：留空亦可，iPhone 端会自动调用苹果 `CLGeocoder` 解析中文地址并回传缓存。

---

## 第二步：一键启动全部服务

在项目根目录打开 PowerShell 执行：

```powershell
docker compose up -d --build
```

检查容器运行状态与健康接口：

```powershell
docker compose ps
Invoke-RestMethod -Uri "http://localhost:8088/api/v1/health" -Headers @{ Authorization = "Bearer <你的API_AUTH_TOKEN>" }
```

> 注意：`mytesla-api` 启动后会自动等待 TeslaMate 创建 `drives` 表，再幂等创建 7 张 `app_*` 扩展表，无需手动执行 SQL 脚本。

---

## 第三步：接入中国区特斯拉 Token

1. 浏览器访问 `http://localhost:4000`。
2. 使用开源工具 **`tesla_auth`**（Windows 桌面版）或 iPhone App **`Auth for Tesla`** 本地登录你的中国区 `+86` 特斯拉账号，获取 `Access Token` 和 `Refresh Token`。
3. 粘贴进 TeslaMate 登录页提交，之后 Refresh Token 会在后台自动无感续期。

---

## 第四步：休眠防掉电必配参数（非常重要）

1. 在 `http://localhost:4000/settings` 检查以下设置：
   - `Time to Try Sleeping`：`12 ~ 15 min`
   - `Idle Time Before Trying to Sleep`：`10 ~ 15 min`
   - 如果你在自家车库**习惯停车不锁车**，务必勾选 `Allow sleeping when unlocked`。
2. **切勿多平台并行挂着**：确认本套 TeslaMate 正常记录 1~2 程后，务必解除 MyTess 云端或其他查车小程序的授权，避免交叉轮询阻止车辆休眠。

---

## 第五步：24h 防断档、自动备份与 Tailscale 组网

### 1. Windows 永不休眠
管理员 PowerShell 执行：

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
```

同时在 Windows 更新设置中关闭非工作时间自动重启策略。

### 2. 每周自动数据库备份
1. 打开 `windows\backup_db.ps1`，确认 `$BackupDir` 指向你的 OneDrive / 网盘同步目录。
2. 打开「任务计划程序」→ 创建基本任务：
   - 触发器：每周日 `03:00`
   - 操作：启动程序 `powershell.exe`
   - 参数：`-ExecutionPolicy Bypass -File "D:\MyTeslaServer\windows\backup_db.ps1"`

### 3. Tailscale 加密回连 & 防火墙限制
1. Windows 与 iPhone 分别安装 **Tailscale** 并登录同一账号，记录 Windows 的 Tailscale 内网 IP（如 `100.88.12.5`）。
2. 在 Windows 防火墙高级设置中，仅放行来自 `100.64.0.0/10` 网段访问 TCP `8088` 端口（不对公网暴露）。
3. iPhone App 首次打开时填写：
   - 服务地址：`http://100.88.12.5:8088`
   - Token：`.env` 中的 `API_AUTH_TOKEN`

---

## 第六步：全国地级市边界 GeoJSON（已内置）

仓库已内置 `backend/geo/china_cities.geojson`（370 个中国地级市行政边界，已转换为 WGS-84 坐标系）开箱即用，后端启动时会优先自动加载该文件；`china_cities_sample.geojson`（17 城）仅作为精简兜底。

如需核验加载状态，请求 `GET /api/v1/health`，确认返回 `city_index_source: "china_cities.geojson"` 与 `city_index_count: 370`。
