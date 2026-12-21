# MyTesla iOS 客户端使用与 SideStore 安装指南

本工程为 **100% 原生 SwiftUI** 客户端（iOS 17+，锁定浅色模式），已严格按终版 PRD v1.1 与 TDD v1.1 完成全部 3 个 Tab、详情页、分享海报与演示数据模式。

## 1. 在 Xcode 中配置签名并打开预览
```bash
# 首次拉取后复制个人签名配置（Local.xcconfig 已被 .gitignore 忽略，不会上传仓库）
cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
# 编辑 ios/Config/Local.xcconfig，填入你的 DEVELOPMENT_TEAM 和 PRODUCT_BUNDLE_IDENTIFIER

# 如新增或删除了 Swift 文件，重新运行生成脚本即可同步工程
python3 ios/scripts/generate_xcodeproj.py
open ios/MyTesla.xcodeproj
```
1. 首次启动会进入 **「连接服务」引导页**。
2. 如果后端还没部署，直接点击底部 **「使用演示数据体验」**，即可完整预览匿名化的上海示例（`陆家嘴金融城 ↔ 世纪公园`）、行程详情 3 曲线、休眠甘特图、统计/日历海报、足迹点亮地图、充电站 24h 分段价图与多围栏编辑。
3. 后端部署好后，在 `设置 → 连接服务` 填入 Tailscale 地址（例如 `http://100.x.y.z:8088`）和 `.env` 中的 `API_TOKEN`，点击 **「测试连通性并保存」**。

## 2. 可选：替换为你的实车 Model Y 透明底 PNG
将透明底 PNG 图片拖入 `ios/MyTesla/Assets.xcassets`，命名为 **`ModelYRender`**，行程分享海报会自动使用实车图片替代内置矢量侧影。

## 3. 打包未签名 `.ipa`（供 SideStore 免费自签）
```bash
chmod +x ios/scripts/build_unsigned_ipa.sh
./ios/scripts/build_unsigned_ipa.sh
```
生成位置：`ios/build/MyTesla-unsigned.ipa`。

> 本工程为单 Target，不包含 Widget / Live Activity / 推送扩展，因此免费个人 Apple ID 通过 SideStore 签名时仅占用 **1 个 App ID**。

## 4. SideStore 安装与 7 天无感自动续签
1. 将 `MyTesla-unsigned.ipa` 通过隔空投送（AirDrop）或文件 App 传到 iPhone。
2. 打开 **SideStore → My Apps → `+`** 选择 `MyTesla-unsigned.ipa` 完成安装。
3. 在 iPhone「快捷指令 → 自动化」中创建每周一与周四凌晨的自动化：
   - 条件：连入家里 Wi-Fi
   - 动作 1：开启 `StosVPN`
   - 动作 2：执行 SideStore 的 `Refresh All Apps`
4. 外出纯 5G 流量环境下，保持 iPhone 上 Tailscale 开启即可安全直连家里 Windows 后端。
