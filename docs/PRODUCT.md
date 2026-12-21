# MyTesla 产品说明页（v1.0.0）

**MyTesla** 是一款面向特斯拉车主的个人自托管行程、充电与停车记录统计应用，基于 **TeslaMate + PostgreSQL 16 + FastAPI + 原生 SwiftUI** 构建，致力于以 **¥0 订阅费、零额外车辆唤醒、100% 本地数据主权** 提供精致、克制、高频实用的用车复盘体验。

> 以下展示图均采用 **100% 匿名化上海公共地标演示数据** 渲染，不含任何个人位置或账户隐私。

---

## 系统架构总览

![MyTesla 系统架构图](assets/architecture.png)

> 打开 [architecture.html](architecture.html) 可交互体验完整 **Archify 风格架构图**（支持深浅切换、关键词检索模块与点击查看 `SRC` 源码路径）。

---

## 核心界面与功能预览

| 记录首页 | 行程详情 | 充电详情 |
| :---: | :---: | :---: |
| <img src="assets/screen_records.png" width="240" alt="记录首页" /> | <img src="assets/screen_drive_detail.png" width="240" alt="行程详情" /> | <img src="assets/screen_charge_detail.png" width="240" alt="充电详情" /> |
| **最近行程 + 最近充电** 本地缓存首帧直出；按天分组混合时间轴，统一 `20×20` 图标与清晰计费胶囊。 | 顶部 GCJ-02 速度轨迹地图；**等高对齐** 能耗/速度 Bento 卡；速度 / 功率 / 海拔 3 图联动拖拽。 | 顶部站点地图（支持隐私模糊）；**32 段功率深浅着色电量条**；极简双栏费用卡 + 加热区间分析图。 |

| 停车详情 | 统计概览 | 充电站（24h 分段价图） |
| :---: | :---: | :---: |
| <img src="assets/screen_parking_detail.png" width="240" alt="停车详情" /> | <img src="assets/screen_stats.png" width="240" alt="统计概览" /> | <img src="assets/screen_stations.png" width="240" alt="充电站列表" /> |
| 顶部蓝色 `P` 定位地图（支持隐私模糊）；**3 泳道休眠甘特图**（唤醒 / 休眠 / 离线）与静止损耗分析。 | 概览内置 **行程分类里程占比条**；能耗 6 格 + 充电与 **单公里成本 (`¥/km`)** 6 格对称展示。 | 极简常驻展开 **24h 彩色柱状图**（绿便宜 / 橙适中 / 红贵），柱底直标整点/半点区间 +「现在」指针 + 左滑编辑/删除。 |

---

## 设计原则

1. **零额外车辆唤醒**：只有 TeslaMate 按低掉电策略与特斯拉通信；MyTesla BFF 与 iOS App 永远只读写本地 PostgreSQL，不调用任何唤醒车辆的 API。
2. **极简与高频聚焦**：砍掉小组件、灵动岛、推送通知、冗余状态页与复杂排行，仅保留 **记录 / 统计 / 设置** 三个高频核心 Tab。
3. **浅色通透原生体验**：全面适配 SwiftUI 原生 **iOS 26+ Liquid Glass** 液态玻璃导航（iOS 17–25 自动回退至材质胶囊），支持右滑返回、非主线程网络解码与 `LocalDiskCache` actor 异步缓存。
4. **隐私与数据主权**：
   - 所有行程、围栏、电价规则仅保存在你自己的 PostgreSQL 数据库中。
   - 详情页地图内置 **隐私模式开关**，一键模糊地图并隐藏具体地点。
   - 个人 Apple 签名通过本地 `Local.xcconfig` 隔离，公开仓库零隐私硬编码。

---

## 核心业务引擎

- **24 小时分时充电计费引擎**（`backend/app/services/pricing.py`）：支持统一电价、峰谷两段与多时多段（电费 + 服务费），支持跨时段精确拆分及历史充电费用回算。
- **停车围栏与四态胶囊**（`backend/app/services/scheduler.py`）：支持多围栏（家 / 公司等）包月、免费时长、阶梯计费与封顶规则；无围栏且 `<15min` 自动标为免费，`≥15min` 提示待记录停车费。
- **370 城足迹行政边界**（`backend/geo/china_cities.geojson`）：预置 GCJ-02 → WGS-84 纠偏后的中国地级市边界，精准点亮已到访城市。
- **高性能统计查询**（`backend/app/routers/stats.py`）：采用 PostgreSQL `LEAD()` 窗口函数单条 SQL 聚合同期动能回收，消除 N+1 明细扫描。

---

## 下一步

- 安装部署与分享使用：[INSTALL_DEPLOY.md](INSTALL_DEPLOY.md)
- 返回仓库首页：[README.md](../README.md)
- 版本更新记录：[CHANGELOG.md](../CHANGELOG.md)
