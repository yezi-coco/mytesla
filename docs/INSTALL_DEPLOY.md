# MyTesla 安装、部署与使用指南（v1.0.1）

本指南面向所有希望自托管 **MyTesla** 的特斯拉车主，完整覆盖 **后端部署（Windows / Linux / NAS）**、**TeslaMate 防掉电配置**、**安全远程连接**、**iOS 编译与 SideStore 自签**、**核心功能使用说明** 与 **日常升级排查**。

---

## 一、环境准备

| 组件 | 推荐环境 | 说明 |
| --- | --- | --- |
| 服务端主机 | 24h 开机的 Windows 10/11、Linux 服务器、群晖/飞牛 NAS 或树莓派 | 内存 ≥ 2GB 即可流畅运行 |
| 容器环境 | Docker & Docker Compose v2 | Windows 使用 Docker Desktop (WSL2) |
| 编译机（iOS） | macOS + Xcode 16+（推荐 Xcode 26+ 体验原生 Liquid Glass） | 仅首次打包/升级 iOS App 需要 |
| 手机 | iPhone（iOS 17.0+） | 安装 MyTesla 客户端 |
| 远程组网 | Tailscale（推荐）/ ZeroTier / 自建 HTTPS 反代 | 外出 5G 加密访问家庭后端 |

---

## 二、后端一键部署（Docker Compose）

### 1. 拉取仓库并创建 `.env`
```bash
git clone <仓库地址> MyTesla
cd MyTesla
cp .env.example .env
```

> **Windows 内存优化（可选）**：将 `windows\.wslconfig.example` 复制到 `C:\Users\<用户名>\.wslconfig` 限制 WSL2 内存上限为 `2GB`，并在 Docker Desktop 设置中开启开机自启。

编辑 `.env`，务必修改以下 3 项：
- `TM_DB_PASS`：强数据库密码（字母 + 数字，避免特殊 URL 符号如 `@ / : #`）
- `TM_ENCRYPTION_KEY`：32 位随机字符（用于加密存储特斯拉 Token）
- `API_AUTH_TOKEN`：自定义 API 访问密钥（稍后填入 iPhone App「连接服务」）
- `AMAP_API_KEY`（可选）：留空即可正常运行；未配置时 iPhone 端会自动调用苹果 `CLGeocoder` 解析中文地址并回传后端缓存。

### 2. 启动全部容器
```bash
docker compose up -d --build
docker compose ps
```

检查服务健康状态：
```bash
curl -H "Authorization: Bearer <你的API_AUTH_TOKEN>" http://localhost:8088/api/v1/health
```
Windows PowerShell：
```powershell
Invoke-RestMethod -Uri "http://localhost:8088/api/v1/health" -Headers @{ Authorization = "Bearer <你的API_AUTH_TOKEN>" }
```

确认返回：
- `database_connected: true`
- `teslamate_tables_ready: true`
- `city_index_source: "china_cities.geojson"`
- `city_index_count: 370`

> `mytesla-api` 启动时会自动等待 PostgreSQL / TeslaMate 就绪，幂等创建 9 张 `app_*` 扩展表并完成必要迁移（含自动清理中国境内不含汉字的历史英文地址缓存），**无需手动执行任何 SQL**。

### 3. 登录特斯拉账号（中国区 / 全球）
1. 浏览器访问 `http://<主机IP或localhost>:4000`。
   - 注：出于安全，`docker-compose.yml` 默认将 TeslaMate 绑定在 `127.0.0.1:4000`，仅本机可访问；如在 NAS/Linux 无桌面环境首次配置，可通过 SSH 端口转发 `ssh -L 4000:127.0.0.1:4000 user@server` 打开。
2. 使用开源工具 **`tesla_auth`**（桌面版）或 iPhone App **`Auth for Tesla`** 本地登录获取 `Access Token` / `Refresh Token`，粘贴提交即可（后续自动续期）。

### 4. 防掉电休眠必配参数（关键）
在 TeslaMate `Settings` 页面（`http://localhost:4000/settings`）检查：
- `Time to Try Sleeping`：`12 ~ 15 min`
- `Idle Time Before Trying to Sleep`：`10 ~ 15 min`
- 若地库习惯停车不锁车，务必勾选 **`Allow sleeping when unlocked`**。
- **切勿同时挂着多个第三方轮询查车服务**，避免交叉唤醒阻止车辆进入深度休眠。

---

## 三、远程安全访问（Tailscale 推荐）

1. 在服务端主机和 iPhone 上安装 **Tailscale** 并登录同一账号，记下服务端 Tailscale 内网 IP（如 `100.x.y.z`）。
2. 在主机防火墙中，仅放行 `100.64.0.0/10` 网段访问 TCP `8088` 端口，**切勿直接暴露到公网**。
3. 备用方案：可使用 ZeroTier、WireGuard，或在自有域名后通过 Caddy / Nginx 配置 HTTPS 反向代理。

> Windows 24h 防休眠与每周自动备份详见 [windows/README_WINDOWS_DEPLOY.md](../windows/README_WINDOWS_DEPLOY.md)。

---

## 四、iOS 客户端配置与安装

### 1. 配置个人 Apple 签名（本地隔离，不上传 Git）
```bash
cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
```
编辑 `ios/Config/Local.xcconfig`：
```xcconfig
DEVELOPMENT_TEAM = 你的Apple开发者TeamID
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.mytesla.personal
```
> 若你通过 SideStore 使用未签名 `.ipa` 安装，可直接使用默认配置打包，签名时 SideStore 会自动替换。

### 2. 方式 A：Xcode 数据线直连安装（推荐调试/更新）
```bash
# 如新增或删除过 Swift 文件，先刷新工程
python3 ios/scripts/generate_xcodeproj.py
open ios/MyTesla.xcodeproj
```
连接 iPhone 后在顶部设备栏选中你的手机，点击 `Run`（`Cmd + R`）。

### 3. 方式 B：打包未签名 `.ipa` + SideStore 免费自签
```bash
chmod +x ios/scripts/build_unsigned_ipa.sh
./ios/scripts/build_unsigned_ipa.sh
```
产物位置：`ios/build/MyTesla-unsigned.ipa`。通过隔空投送导入 SideStore 安装，配合快捷指令实现 7 天无感自动续签，详细步骤见 [ios/README_IOS_SIDESTORE.md](../ios/README_IOS_SIDESTORE.md)。

### 4. App 首次连接
- **暂无后端先体验**：点击启动页底部 **「使用演示数据体验」**（100% 匿名化上海公共地标示例）。
- **连接真实后端**：填写服务地址（如 `http://100.x.y.z:8088`）和 `.env` 中的 `API_AUTH_TOKEN`，点击 **「测试连通性并保存」**。

---

## 五、功能使用说明

1. **常用地点（家 / 公司）与自动通勤归类**
   - 在 `设置 → 常用地点` 中直接点击 **「家」** 或 **「公司」**，通过 Apple 地图搜索联想或拖拽图钉设定位置与匹配半径。
   - 同时配置家和公司后，后端会自动将 **家 ↔ 公司** 的行程归类为 **「通勤」**；如果你手动清除某条行程的分类，系统会保留人工标记且不再自动覆盖。
   - 在「记录」时间轴中，**左滑任意行程卡片**即可快捷切换分类，也可点击右上角「分类」批量打标。
2. **停车围栏计费（包月 / 阶梯 / 封顶）**
   - 进入 `设置 → 围栏计费 → +`，在地图上搜索选点并调整半径。
   - 支持 **包月费**、**免费时长**、**按时段阶梯计费** 与 **单次封顶**；围栏仅用于停车费，不参与充电计费。
   - 在「记录」时间轴中，包月围栏自动显示 **`包月`**；无围栏且停车 `<15min` 自动标记 `¥ 免费`，`≥15min` 提示 **`待记录停车费`**。
3. **充电站 24h 分时电价**
   - **任意历史或正在充电中的记录**，进入充电详情页后均可直接点击费用卡右上角 **「设分时电价 / 编辑分时电价」** 配置规则（不再依赖次数提醒弹窗）。
   - 支持 **统一电价 / 峰谷两段 / 多时多段**（电费 + 服务费）；编辑页顶部电价概览与底部「回算 / 删除」保持固定，点击最后一个时段卡片下方的虚线 **「＋ 添加时段」** 即可快速追加。
   - 开启「回算该站历史充电费用」后仅补全未人工修改过的记录；配置完成后，记录页与三大详情页会优先显示你命名的充电站名称（优先级：`家/公司 > 停车围栏 > 已命名充电站 > 地图地址缓存`）。
   - `设置 → 充电站` 常驻展示 **24h 彩色柱状图**（绿便宜 / 橙适中 / 红贵），多时段自动支持 **水平滑动并定位「现在」** 指针；**长按卡片** 可在底部弹出「编辑 / 删除」（删除不影响历史已记录电费）。
4. **中文地址自动解析与防污染**
   - 未配置 `AMAP_API_KEY` 时，iOS 端在加载、下拉刷新及翻看历史时自动调用 Apple `CLGeocoder (zh-Hans-CN)` 解析中文地址并写回后端缓存。
   - 对中国大陆境内坐标，前后端均会拒收不含汉字的英文结果，防止手机开启代理/VPN 时误污染数据库；如需新坐标首帧直出更精准的中文 POI，可在 `.env` 中选配免费个人 `AMAP_API_KEY`。
5. **自定义字体**
   - 进入 `设置 → 自定义字体`，可同步或分别调整中英文字体与字号大小；支持读取设备已安装字体（含 Apple 系统设计字体）、调用原生系统字体选择器或导入本地 `.ttf / .otf` 字体文件，顶部预览卡片吸顶固定。
6. **隐私模式与分享海报**
   - 充电详情与停车详情页右上角提供 **隐私眼睛按钮**，一键模糊地图并隐藏具体地点名称。
   - 行程详情与统计日历页支持导出高清分享海报并保存至系统相册；统计日历当日弹窗支持直接修改停车费用。

---

## 六、日常升级与备份

### 拉取更新并无损重启 API（不中断 TeslaMate，不动数据库）
```bash
git pull origin main
docker compose up -d --build --no-deps mytesla-api
docker compose logs --tail 30 mytesla-api
```
> ⚠️ **切勿执行 `docker compose down -v`**，`-v` 会删除持久化数据卷。

### 手动备份与恢复 PostgreSQL
```bash
# 备份
docker compose exec -T database pg_dump -U teslamate teslamate | gzip > backup_$(date +%Y%m%d).sql.gz

# 恢复（请先停止 collector 和 api）
gunzip -c backup_YYYYMMDD.sql.gz | docker compose exec -T database psql -U teslamate teslamate
```

---

## 七、常见问题排查（FAQ）

1. **为什么 `mytesla-api` 启动时报连接数据库失败？**
   - 检查 `.env` 中 `TM_DB_PASS` 是否包含需要 URL 转义的特殊字符（建议仅用字母数字）；确认 `docker compose ps` 中 `mytesla-db` 状态为 `healthy`。
2. **地图位置有几百米偏移？**
   - 数据库与 API 统一存储 **WGS-84** 坐标，iOS 客户端展示时自动做 `WGS-84 → GCJ-02` 纠偏。如自行导入历史数据，请确保原始数据为 WGS-84。
3. **充电详情没有显示电池加热区间？**
   - MyTesla 后端会自动探测 TeslaMate `charges` 表中的 `battery_heater_on / battery_heater` 列；若当前气候温暖未触发加热，或 TeslaMate 版本未记录该字段，界面会优雅隐藏加热条，不影响其他曲线展示。
4. **为什么统计页里没有车辆电池内部温度？**
   - 标准 TeslaMate REST 接口不提供电芯模组内部温度（仅含车外温度 `outside_temp` 与加热开关状态），因此本项目坚持只展示 100% 真实可获取的数据。
5. **运行后端单元测试**：
   ```bash
   python3 -m compileall -q backend/app
   (cd backend && python3 -m unittest discover -s tests -v)
   ```
