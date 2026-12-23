# SwiftBar 个人 Fork

- `origin` 为 `niufenjava/SwiftBar`，`upstream` 为 `swiftbar/SwiftBar`。为方便同步上游，沿用现有结构和风格，只做满足需求的最小改动。避免无关重构、全仓格式化、依赖升级和发布流程改造。
- 扩展能力默认关闭，保持已有插件兼容。开发约定见 `CLAUDE.md`，构建参数以根目录的 `SwiftBar.xcodeproj` 和 `Justfile` 为准。
- 按改动范围验证，在任务记录中写明可复现的本地构建和回滚方法。构建产物、个人凭据和本机配置放在仓库外或已忽略目录。
- 开工前检查工作区，保护已有改动。未经另行授权，不提交、推送、发 PR、打标签或发布。
