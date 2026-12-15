# Magpie · iOS

非官方 iPhone / iPad 本机版，iOS 27.0 起。原生 SwiftUI / Liquid Glass，静态链接 [yetone/magpie v0.1.6530](https://github.com/yetone/magpie/tree/42da1e1bf62bb2961d74c04d03065ba0e5f888f8) 的 `internal/gateway`、`provider` 和 `usage`。不用电脑提供网关，不用浏览器作控制面板。**在本机运行的是网关，模型仍由你配置的供应商提供。**

## 上手

1. 使用自己的签名工具重签 `Magpie_1.0.0_unsigned.ipa` 后安装。未签名 IPA 不能直接安装。默认打开后在 `127.0.0.1:3425` 启动，可在设置中换端口。
2. 在「服务商」按 +，填入自己有权使用的 HTTPS API 地址、API Key 和模型 ID。可选 OpenAI Chat、Responses、Anthropic Messages、Gemini 四种上游协议。获取模型列表是可选的，仅支持 OpenAI 风格的 `/models`。
3. 首页「试用模型」将通过内置网关发起单轮流式请求，可能消耗供应商额度。用量页显示本机统计，不代替供应商账单。
4. 也可在同设备的原生 OpenAI 兼容客户端中，使用首页提供的 Base URL、本机密钥、模型 ID。每次复制后须在两分钟内粘贴。密钥可以重置，旧密钥随后失效。

## 边界与隐私

- iOS 退后台后可以挂起应用；没有用静音音频等手段维持常驻。优先在应用内试用；其他 App 在前台时网关可能不可用。
- 仅开放回环 IPv4 地址，使用本机随机访问密钥。外部只允许 `GET /v1/models`，以及 `POST /v1/{chat/completions,responses,messages,messages/count_tokens,embeddings}`。不暴露配置或网页管理端点，不支持浏览器跨域调用。
- 上游密钥由 Magpie 以配置文件形式保存在应用私有目录，**不是 Keychain**；该目录排除系统备份。处理推理时，内容及必要的鉴权信息会发给所选上游。没有内置任何真实服务商账户和密钥。
- 这是移动端 API Key 版，不是完整桌面套件：不读取其他应用的账号，不导入桌面登录态，没有桌面代理接管、插件宿主或局域网共享。

## 构建

macOS Apple Silicon，Xcode 27、Go 1.26.8、XcodeGen。项目只存 iOS 移植层，首次构建自动拉取固定上游，校验压缩包 SHA-256，对仅 macOS 的 cgo 模块选用上游替代实现。上游及其第三方许可作为文本包含在 IPA 内。请在全新工作目录运行：

```sh
bash scripts/prepare.sh
bash scripts/core.sh iphoneos
bash scripts/app.sh iphoneos
```

GitHub Actions `Native iOS` 使用标准 `xcode-27` runner 并行构建真机包和模拟器。模拟器另在 CI 中装入隔离的测试桩，向本机虚拟供应商发起请求，不测试真实付费服务。真机产物不含测试桩。详见 `.github/workflows/ios.yml`。
