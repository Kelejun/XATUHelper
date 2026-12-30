# Apple Watch 支持

## 页面与交互

- 横向分页（随账号模式自动精简）：
  - 本科 / 研究生（已绑统一认证）：今日 → 待办 → 考试 → 电费 → 假期
  - 研究生（未绑统一认证）：今日 → 待办 → 考试 → 假期
  - 独立模式：今日 → 待办 → 考试
- 各页面使用独立 `NavigationStack`、原生内联导航标题和语义色氛围背景渐变，消除跨页标题跳动。
- **今日页**：
  - 展示问候语、日期与教学周胶囊。
  - 近期考试按距今 0–3 天置顶于焦点卡上方、4–7 天置于焦点卡下方；存在已逾期或 7 天内临近待办时显示可点击提醒条直达待办页。
  - 焦点卡展示正在上的课或今明两天内的下一节课（不含重复的进度条或课间换教室路线，由手机灵动岛 Watch 视图负责）；今明无课时回退展示当日非全天日程事件。
  - 下方聚合「今日日程」时间线（置顶全天/无时段日程 + 课程 + 日程事件 + 官方考试 + 今日截止待办），以及下一个有安排日期和「未来日程」（14 天内最多 10 个有安排日）入口。
  - 日程与课程均支持点入详情页；待办类条目可在时间线和详情页直接勾选完成。
- **待办页**：
  - 按紧迫度分组：已逾期 → 今天截止 → 3 天内 → 7 天内 → 更晚 → 未设截止时间。
  - 支持直接勾选完成或恢复未完成（触觉反馈 + 离线排队同步回 iPhone），底部提供可折叠的「已完成」区块。
- **考试页**：展示日期、时间、考场、座位号、备注及线上/自定义标签。
- **电费页**：展示手机最近查询的余额/金额、宿舍和查询时间；低于 10 度/元时显示偏低提醒。
- **假期页**：依据手机校历展示最近放假/开学倒计时及后续节点。
- **表盘复杂功能**：
  - 当前／下一节课（矩形、行内）
  - 近期待办（圆形、矩形、行内、角标）
  - 考试倒计时（圆形、矩形、行内、角标）
  - 宿舍电费（圆形、矩形、行内，按模式自动提示不可用）
  - 假期倒计时（圆形、矩形、行内，独立模式自动提示不可用）

## 数据与同步

`Shared/WatchSnapshot.swift` 为有版本号的跨端模型和离线聚合引擎，`Shared/WatchStore.swift` 是 Watch App／Watch Widget 的本地共享存储。

- **iPhone → Watch**：手机同步所选学期展开课程、考试（含自定义与可选开启的线上考试）、日程与待办（全部未完成 + 近 14 天已完成 + 近 30 天及未来日程）、电费（仅非独立模式且 `canUseCAS`）、校历节点以及账号模式标记（`isStandaloneMode`、`isGraduateMode`、`canUseCAS`）。
- **Watch → iPhone**：手表勾选/取消勾选待办会立即做乐观本地更新并写入 `WatchCache.pendingTodoActions`；可达时通过 `sendMessage` 实时发送，不可达时通过 `transferUserInfo` 离线排队。手机侧 `AppState.setScheduleItemCompleted` 按时间戳幂等写入并重新触发快照发布、通知与日历/提醒事项同步；手表收到新快照后自动收敛清理已完成指令，乱序旧快照不会覆盖本地较新的勾选状态。
- 小数据通过 `updateApplicationContext` 发送最新状态；较大快照通过文件发送，并用轻量描述同步账号状态。退出登录或切换账号后立即清理旧账号与待同步操作。手机演示账号不参与同步。
- Watch 收到数据后更新本地缓存并请求重载复杂功能时间线，提前生成未来 48 小时的上下课、考试、待办截止及午夜节点。

## 构建与运行

targets：

- `XatuHelperWatch`：`com.cell.xatuapp.watchkitapp`
- `XatuHelperWatchWidget`：`com.cell.xatuapp.watchkitapp.widget`

最低 watchOS 10。`XatuHelper` 自动嵌入 Watch App，`XatuHelperWatch` 自动嵌入其 Widget 扩展。

```sh
xcodebuild -project XatuHelper.xcodeproj -scheme XatuHelperWatch \
  -configuration Debug -destination 'generic/platform=watchOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build

xcodebuild -project XatuHelper.xcodeproj -scheme XatuHelper \
  -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

Debug 模拟器启动参数：`--watch-preview` 启用内存示例数据；可叠加：

- 页面直达：`--watch-preview-todos-page`、`--watch-preview-exams-page`、`--watch-preview-electricity-page`、`--watch-preview-holiday-page`
- 场景切换：`--watch-preview-exam`、`--watch-preview-long`、`--watch-preview-after-class`、`--watch-preview-empty-exams`、`--watch-preview-low-balance`
- 模式切换：`--watch-preview-standalone`、`--watch-preview-graduate`

这些参数不写入缓存、不连接手机，Release 构建不包含示例入口。

## 真机验收建议

在配对真机上建议重点确认：
- 首次同步及大课表文件传输
- 待办在手机在线/离线两种状态下的双向勾选同步
- 本科、研究生（绑/未绑统一认证）、独立模式下的分页与表盘复杂功能显示
- 切换账号、退出登录后的缓存与待同步指令清理
- 各表盘槽位实际排版与数码表冠滚动手感
