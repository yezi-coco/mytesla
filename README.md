# MyTesla

个人自托管、**零订阅费、零额外车辆唤醒**的特斯拉行程 / 充电 / 停车记录与统计工具（面向中国区与全球车主）。

- **客户端**：原生 SwiftUI iOS App（iOS 17+，适配 **iOS 26+ Liquid Glass** 液态玻璃设计，锁定浅色模式，内置 **演示模式** 开箱即体验）。
- **服务端**：Docker Compose 一键部署（支持 **Windows / Linux / 群晖 & 飞牛 NAS**，内置 `PostgreSQL 16` + `TeslaMate` + `FastAPI`）。
- **隐私与数据主权**：所有行驶、常用地点、围栏、电价数据仅保存在你自己的数据库；仓库零个人隐私硬编码，Apple 签名通过本地 `Local.xcconfig` 隔离。

> 当前版本：**`v1.0.1`** · 更新日志见 [CHANGELOG.md](CHANGELOG.md) · 详细产品说明见 [docs/PRODUCT.md](docs/PRODUCT.md)

---

## 系统架构

![MyTesla 系统架构图](docs/assets/architecture.png)

> 打开 [docs/architecture.html](docs/architecture.html) 可交互浏览 **Archify 风格架构图**（支持深浅切换、搜索过滤与点击节点查看 `SRC` 源码路径）。

---

## 界面预览（100% 匿名化演示数据）

| 记录首页 | 充电详情 | 统计概览 |
| :---: | :---: | :---: |
| <img src="docs/assets/screen_records.png" width="230" alt="记录首页" /> | <img src="docs/assets/screen_charge_detail.png" width="230" alt="充电详情" /> | <img src="docs/assets/screen_stats.png" width="230" alt="统计概览" /> |

> 查看行程详情（通栏进度条 + 速度渐变轨迹）、停车详情（含地图与极简休眠甘特图）及充电站 24h 可滑动分段价图，请前往 **[产品说明页 docs/PRODUCT.md](docs/PRODUCT.md)**。

---

## 核心特性

- **记录**：单槽可切换 / 左右滑动 **「最近行程｜最近充电」Hero 卡片**（本地缓存首帧同步直出 + 速度渐变路线预览 + 平滑分段胶囊动画）、防中断下拉刷新加载胶囊、按天分组懒加载时间轴、统一 `20×20` 图标与 **`kWh/100km`** 能耗单位（标签「百公里能耗」）、**行程卡片左滑快捷分类**与批量分类（`通勤 / 个人 / 旅游`）、停车四态胶囊（`包月 / 围栏计费中 / ¥ 免费 / 待记录停车费`）与充电双胶囊（电费 + 额外停车费，支持充电中呼吸徽章）、优先显示 **家/公司、停车围栏与自定义充电站名称**。
- **三大详情页风格统一**：顶部全出血 GCJ-02 地图（停车与充电均支持一键隐私模糊）+ 上拉圆角卡片。
  - **行程详情**：速度渐变轨迹地图 + **通栏 SoC/续航概览卡**（`32pt` 里程锚点 + 顶部交互分类胶囊）+ 等高 Bento 卡（`kWh/100km`）+ 速度 / 功率 / 海拔 3 图联动拖拽 + 分享海报。
  - **充电详情**：统一风格 **连续功率深浅绿色渐变 SoC/续航进度条** + 极简双栏费用卡（**任意历史或充电中记录**均可直达配置分时电价）+ **功率曲线融合电池加热区间**分析图。
  - **停车详情**：极简 3 泳道休眠甘特图（唤醒 / 休眠 / 离线）+ 静止掉电与手动改费。
- **统计**：概览内置 **行程分类里程占比条**、能耗 6 格（统一 `kWh/100km` 与 1 位小数遥测精度）、充电与成本 6 格（含累计充电时长 / 快慢充占比 / `¥/km` 单公里成本）、周一首日底部锚定日历（支持当日弹窗改费与海报分享）。
- **设置**：连接服务（演示模式）、多车切换、**常用地点（家 / 公司）** 直出配置（自动归类家↔公司通勤）、**我的足迹**（内置 370 个中国地级市高精度 WGS-84 行政边界）、多停车围栏计费、**水平可滑动 24h 彩色柱状图充电站**（自动定位「现在」、长按编辑/删除且不影响历史记录，编辑页首尾固定并支持末尾虚线「＋ 添加时段」与边缘动态模糊渐隐）、**自定义字体**（支持设备已安装字体、系统字体选择器与 `.ttf/.otf` 导入）。

---

## 快速开始

完整面向分享的部署与使用手册请阅读 **[docs/INSTALL_DEPLOY.md](docs/INSTALL_DEPLOY.md)**。

### 1. 启动后端（Windows / Linux / NAS）
```bash
git clone <仓库地址> MyTesla
cd MyTesla
cp .env.example .env      # 修改 TM_DB_PASS / TM_ENCRYPTION_KEY / API_AUTH_TOKEN
docker compose up -d --build
```
打开 `http://localhost:4000` 登录 TeslaMate，然后验证 `http://localhost:8088/api/v1/health`（携带 `Bearer <API_AUTH_TOKEN>`）。

### 2. 配置并运行 iOS 客户端
```bash
cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
# 填入你的 DEVELOPMENT_TEAM 与 PRODUCT_BUNDLE_IDENTIFIER
open ios/MyTesla.xcodeproj
```
- 无后端时可点击 App 启动页 **「使用演示数据体验」** 完整浏览所有页面。
- 如需脱离 Mac 长期免费自签，请参考 [ios/README_IOS_SIDESTORE.md](ios/README_IOS_SIDESTORE.md)。

---

## 目录结构

```text
MyTesla/
├── backend/                 # FastAPI + asyncpg + PostgreSQL BFF 服务 (9 张扩展表, 26 unit tests)
│   ├── app/routers/         # system / records / drives / parkings / charges / stats / settings_data
│   ├── app/services/        # analytics / geo / geocoder / parking / pricing / repository / scheduler
│   ├── geo/                 # china_cities.geojson (370 地级市, WGS-84) + sample 兜底
│   └── tests/               # 单元测试
├── ios/                     # 原生 SwiftUI 客户端 (iOS 17+, iOS 26+ Liquid Glass)
│   ├── Config/              # Base.xcconfig + Local.xcconfig.example（个人签名本地隔离）
│   ├── MyTesla/             # App / Core / Components / Features / Models / Assets
│   └── scripts/             # generate_xcodeproj.py / build_unsigned_ipa.sh
├── docs/
│   ├── architecture.html    # Archify 风格交互式系统架构图
│   ├── PRODUCT.md           # 产品说明页（含全套匿名化高清图）
│   ├── INSTALL_DEPLOY.md    # 完整安装部署与使用指南（Windows / Linux / NAS / iOS）
│   └── assets/              # 高清架构图与界面展示图
├── windows/                 # Windows 24h 部署辅助脚本与手册
├── docker-compose.yml       # database / teslamate / mytesla-api 三容器编排
├── .env.example             # 环境变量模板（真实 .env 不入库）
└── CHANGELOG.md             # 版本更新日志
```

---

## 隐私与安全约定

- `.env`、`pgdata/`、`ios/Config/Local.xcconfig`、数据库备份与打包文件均已通过 `.gitignore` 忽略，**切勿提交真实密钥、签名或住址坐标**。
- 推荐通过 **Tailscale / ZeroTier / 内网 HTTPS 反代** 访问 `8088` 端口，不要将 API 裸暴露到公网。
