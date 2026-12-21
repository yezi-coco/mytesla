# Changelog

All notable changes to **MyTesla** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/lang/zh-CN/).

---

## [1.0.0] - 2026-12-21

首个正式对外版本，覆盖完整个人特斯拉行程、充电、停车记录与统计闭环，采用自托管 `TeslaMate + PostgreSQL 16 + FastAPI` 与原生 `SwiftUI` iOS 客户端方案（零订阅费、零额外车辆唤醒、零隐私硬编码）。

### Added
- **iOS 客户端（SwiftUI, iOS 17+）**
  - 锁定浅色模式，适配 **iOS 26+ 原生 Liquid Glass** 液态玻璃 TabBar 与浮动导航栏（iOS 17–25 自动回退材质胶囊）。
  - **记录 Tab**：最近行程与最近充电卡片（`LocalDiskCache` 联合缓存 `recent_summary` 实现首帧同步直出，消除插入跳动）、常去充电站（`≥ 2` 次）分时电价提醒、按天分组懒加载混合时间轴、统一 `20×20` 图标、筛选抽屉与多选批量分类。
  - **费率与胶囊**：停车四态胶囊（`包月` / `围栏计费中` / `¥ 免费` / `待记录停车费`）与充电双胶囊（充电费 + 额外停车费）；已有明确计费结果的胶囊隐藏编辑铅笔图标但仍支持点击修改。
  - **三大详情页风格统一**：均配备顶部全出血 GCJ-02 地图 + 上拉圆角卡片（停车与充电均支持一键隐私模糊）。
    - **行程详情**：速度轨迹地图、**等高对齐** 能耗/速度 Bento 卡、速度 / 功率 / 海拔 3 图联动拖拽（已移除冗余电量与温度曲线）、分享海报保存相册。
    - **停车复盘**：顶部蓝色 `P` 定位地图、3 泳道休眠甘特图（唤醒 / 休眠 / 离线）、静止掉电与手动改费。
    - **充电详情（方案 A）**：站点地图、**32 段按充电功率深浅着色的电量横条**、简化双栏费用卡（含分时计价规则入口）、功率 / 电量双图（叠加电池加热区间条与时长）。
  - **统计 Tab**：概览（含 `通勤 / 个人 / 旅游` 里程分类占比条）、用车与能耗 6 格（`总行车耗电`、`最高车速`、`单次平均里程`、`动能回收`、`停车续航损失`、`日均停车损失`）、成本与充电 6 格（`充电次数`、`充电电量`、`累计充电时长`、`快充 / 慢充`、`停车费`、`单公里成本 ¥/km`）；支持周一为首日的底部锚定日历视图与分享海报。
  - **设置 Tab**：连接服务（演示模式）、多车切换、我的足迹、围栏计费（支持多围栏与包月规则）、**充电站**（极简常驻展开 24h 彩色柱状图 + 样式 A 区间坐标 + 「现在」指针 + 原生左滑编辑/删除且不影响历史记录）、行程分类计数展示。
  - **配置与隐私隔离**：个人 Apple 签名迁移至本地 `ios/Config/Local.xcconfig`（`.gitignore` 忽略），仓库仅保留 `Base.xcconfig` 与 `Local.xcconfig.example`；Demo 模式与默认坐标全量采用匿名化上海公共地标。
- **FastAPI 后端（Python 3 + asyncpg）**
  - 只读读取 TeslaMate 原生表，启动时自动幂等维护 7 张 `app_*` 扩展表（无硬外键，不影响 TeslaMate 后续升级）。
  - 内置 24 小时分时充电计费引擎（支持跨时段拆分与历史回算）和停车围栏自动结算调度器。
  - 内置 **370 个中国地级市**高精度行政边界 `backend/geo/china_cities.geojson`（GCJ-02 → WGS-84 预处理）。
  - 行程分类默认 `通勤 (commute) / 个人 (personal) / 旅游 (travel)`，启动时自动无损迁移旧 `business` 记录。
  - 统计接口采用 PostgreSQL `LEAD()` 窗口函数单条 SQL 聚合同期动能回收，消除 N+1 扫描。
  - 21 项后端 `unittest` 单元测试全部通过。
- **架构图、产品页与部署文档**
  - **Archify 风格交互式架构图** [docs/architecture.html](docs/architecture.html) 与高清静态图 `docs/assets/architecture.png`。
  - **产品说明页** [docs/PRODUCT.md](docs/PRODUCT.md)（含 6 张匿名化高清界面展示图）。
  - 面向分享的完整文档：[README.md](README.md)、[docs/INSTALL_DEPLOY.md](docs/INSTALL_DEPLOY.md)（覆盖 Windows / Linux / NAS / Tailscale / Xcode / SideStore）、[windows/README_WINDOWS_DEPLOY.md](windows/README_WINDOWS_DEPLOY.md) 和 [ios/README_IOS_SIDESTORE.md](ios/README_IOS_SIDESTORE.md)。

---

## 版本号更新约定

后续迭代发版时，按语义化版本号同步更新以下位置并打 Git Tag：
- `ios/MyTesla/Info.plist`：`CFBundleShortVersionString` / `CFBundleVersion`
- `ios/scripts/generate_xcodeproj.py` & `ios/MyTesla.xcodeproj/project.pbxproj`：`MARKETING_VERSION`
- `backend/app/main.py`：`FastAPI(version=...)`
- `CHANGELOG.md`：在顶部新增版本段落与变更日期
- Git Tag：`git tag -a vX.Y.Z -m "Release vX.Y.Z" && git push origin --tags`
