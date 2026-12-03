# Alger Music for iOS

[AlgerMusicPlayer](https://github.com/algerkong/AlgerMusicPlayer) 的 iOS 原生移植版，使用 **SwiftUI + AVFoundation + JavaScriptCore** 实现，并完整支持 [lx-music](https://github.com/lyswhut/lx-music-desktop) 风格的自定义 **JS 音源**导入。

> 桌面版是 Electron 应用，无法直接运行在 iOS 上，因此本仓库用原生方式重写了界面与播放内核，并把「JS 音源」这一核心能力完整复刻到了移动端。

## 功能

- **发现**：推荐歌单、排行榜、新歌速递、热门搜索
- **搜索**：歌曲搜索（支持网易云官方接口 / 自建 NeteaseCloudMusicApi 服务器）
- **播放**：后台播放、锁屏控制、播放队列、列表循环 / 单曲循环 / 随机、倍速播放
- **歌词**：LRC 解析、逐行高亮、自动滚动、点击跳转、翻译歌词
- **音乐库**：我喜欢、自建歌单、播放历史
- **JS 音源**：粘贴代码 / 在线链接 / 本地 .js 文件三种导入方式，多音源优先级解析

## JS 音源支持

每个音源脚本运行在独立的 `JavaScriptCore` 沙箱中，已实现 lx-music 音源协议的全部能力：

| 能力 | 说明 |
| --- | --- |
| `lx.on('request', handler)` | 注册 musicUrl / lyric / pic 请求处理器 |
| `lx.send('inited', { sources })` | 上报支持的音源列表 |
| `lx.request(url, options, cb)` | 原生 URLSession 代理（GET/POST/form/headers/binary/timeout） |
| `lx.utils.crypto` | md5 / randomBytes / aesEncrypt / aesDecrypt / rsaEncrypt（CommonCrypto + Security 实现） |
| `lx.utils.buffer` | from / bufToString，并注入全局 `Buffer` |
| `lx.utils.zlib` | inflate（兼容 zlib / gzip / raw deflate 三种封装） |
| `setTimeout` / `clearTimeout` | 原生调度桥接 |

导入后可在「设置 → JS 音源管理」中启用、测试、复制或删除，并可选择是否「优先使用 JS 音源解析」。

## 播放地址解析链

1. 已启用且声明支持对应平台（`wy` / `kw` / `kg` / `tx` / `mg`）的 JS 音源
2. 自建 NeteaseCloudMusicApi 服务器（如已配置）
3. 内置网易云 `weapi` 加密接口（AES-128-CBC + RSA，纯 Swift 实现）

任一环节拿到有效地址即开始播放，失败会给出明确提示。

## 构建

仓库自带 GitHub Actions 工作流（`.github/workflows/build-ipa.yml`），推送到 `main` 或手动触发即可：

- 运行环境：`macos-15` + Xcode 16
- 产物：`AlgerMusic-unsigned.ipa`（未签名），在 Actions 的 Artifacts 中下载
- 打 tag（如 `v1.0.0`）会自动创建 Release 并附带 IPA

本地构建：

```bash
xcodebuild -project AlgerMusic.xcodeproj -scheme AlgerMusic \
  -configuration Release -sdk iphoneos \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

## 安装

未签名 IPA 需要自签后安装：

- **Sideloadly / AltStore / TrollStore**（Windows / macOS 均可）
- 有自己的开发者证书时，直接改 `PRODUCT_BUNDLE_IDENTIFIER` 并用 Xcode 真机运行即可

要求 iOS 16.0 及以上。

## 目录结构

```
AlgerMusic/
├── App/            应用入口与根导航
├── Core/           数据模型、存储、播放器、歌词解析
├── Net/            HTTP、网易云接口、weapi 加密
├── Sources/        JS 音源引擎、解压、音源管理
├── UI/             全部页面
└── Resources/      Assets
Config/Info.plist   权限与后台播放配置
```

## 免责声明

本项目仅供学习与技术交流，音乐版权归各平台与版权方所有，请支持正版。请勿用于任何商业用途。
