# Alger Music for iOS

[AlgerMusicPlayer](https://github.com/algerkong/AlgerMusicPlayer) 的 iOS 原生移植版，使用 **SwiftUI + AVFoundation + JavaScriptCore** 实现，并完整支持 [lx-music](https://github.com/lyswhut/lx-music-desktop) 风格的自定义 **JS 音源**导入。

> 桌面版是 Electron 应用，无法直接运行在 iOS 上，因此本仓库用原生方式重写了界面与播放内核，并把「JS 音源」这一核心能力完整复刻到了移动端。

## 功能

- **发现**：推荐歌单、排行榜、新歌速递、热门搜索
- **搜索**：歌曲搜索（支持网易云官方接口 / 自建 NeteaseCloudMusicApi 服务器）
- **播放**：后台播放、锁屏控制、播放队列、列表循环 / 单曲循环 / 随机、倍速播放
- **歌词**：LRC 解析、逐行高亮、自动滚动、点击跳转、翻译歌词
- **音乐库**：我喜欢、自建歌单、播放历史
- **JS 音源**：粘贴代码 / 在线链接 / 本地 .js 文件三种导入方式，多音源优先级解析；在线导入的音源支持一键更新（单个 / 批量）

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

**在线更新**：通过「从链接导入」的音源会记住来源地址，卡片上显示「在线」标记与更新时间，点「更新」即重新拉取并热替换脚本（新脚本会先在沙箱里跑通才替换，失败则保留旧脚本）。右上角菜单里还有「更新全部在线音源」。

## 播放地址解析链

1. 已启用且声明支持对应平台（`wy` / `kw` / `kg` / `tx` / `mg`）的 JS 音源
2. 自建 NeteaseCloudMusicApi 服务器（如已配置）
3. 内置网易云 `weapi` 加密接口（AES-128-CBC + RSA，纯 Swift 实现）
4. 官方外链兜底 `music.163.com/song/media/outer/url`：免费曲目可直接播放，付费曲目仅有试听片段

任一环节拿到有效地址即开始播放；地址会先做一次 `Range` 探测，确认返回 `audio/*` 且不是占位文件才交给播放器，避免「点了没反应」。全部失败会提示到「设置 → JS 音源」导入音源。

> 音质会按音源脚本 `inited` 里声明的 `qualitys` 自动降级匹配（例如你选无损、音源只支持 320k 时自动用 320k），不会因为音质不匹配直接失败。

## 第一次使用

1. 打开 App 直接可用：发现页 / 搜索页的数据走网易云公开接口，免费曲目可直接播放。
2. 想播放付费曲目：**设置 → JS 音源 → 右上角 +**，任选一种方式导入：
   - **粘贴脚本代码**：从任何地方复制 lx-music 音源 JS，粘进编辑框（或点「从剪贴板填充」）
   - **从链接导入**：填脚本直链（如 `https://raw.githubusercontent.com/.../xxx.js`）
   - **从文件导入**：在「文件」App 里选择 `.js` 文件
3. 导入时会真正在沙箱里跑一遍脚本校验；卡片上会显示它支持哪些音源（`wy` 网易云 / `kw` 酷我 / `kg` 酷狗 / `tx` QQ / `mg` 咪咕），只有支持 `wy` 的脚本能解析本 App 搜索到的歌曲。
4. 点「测试」可以确认脚本能否正常加载并列出可用音源。

## 常见问题

| 现象 | 原因与处理 |
| --- | --- |
| 导入提示「不是有效的 lx 音源脚本」 | 脚本不是 lx 协议（缺少 `lx.EVENT_NAMES` / `lx.on`），或下错了文件 |
| 导入提示「脚本未注册 request 处理器」 | 脚本是本 App 不支持的类型（如纯歌词源），或脚本自身执行报错 |
| 播放提示「未能获取播放地址」 | 没有可用的 JS 音源；导入一个支持 `wy` 的音源即可 |
| 播放提示「播放失败」 | 音源返回的地址已失效 / 需要特定请求头，换一个音源或在音源里重新获取 |
| 部分歌曲只有 30 秒 | 该曲目为付费曲，外链只提供试听片段，需靠 JS 音源解析 |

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
