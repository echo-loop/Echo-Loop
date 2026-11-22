# 用户同步核心接入约定

同步模块位于 `lib/features/user_sync/`。生产订阅入口通过 `UserSyncService` 调用核心；`SyncManager` 继续只负责协议循环。

## 会话与首次选择

- 为当前登录账号获取 `SyncScope`，将已绑定该账号鉴权的 `SyncRemoteDataSource` 注入 `SyncManager`。身份变化时立即停止旧管理器，等待旧操作退出后再启用新同步会话；生产 API 在 Token Gate 之后、实际发送之前校验绑定账号，不依赖 SDK 事件投递时序。
- 首次选择前调用 `start(scope, synchronizeLocal: false)`：完整读取 Bootstrap 和增量，仅提交账号隔离的权威基线，不写业务投影、不 Push、不标记首次同步完成。
- 由 `UserSyncService` 在同一事务中持久化首次选择及初始化差量后，才以 `synchronizeLocal: true` 启动。这个参数是接入层的授权边界，核心不能自行决定上传旧订阅。
- `requestSync()` 合并并发触发；`stop()` 取消请求与重试定时器，并使在途响应失效。事务在提交前检查会话代次，过期业务投影也会回滚。
- `dispose()` 等待循环退出并关闭状态流。管理器不持有 API 客户端的所有权，API 客户端由创建方释放。

## Handler 与业务事务

- `SyncEntityHandler` 解释实体协议、重放乐观操作、补齐具体 Push 结果中的权威版本，并提交业务投影。核心不访问社区合集表。
- 本机操作确定未生效（conflict、rejected，或响应丢失后 `intentNotPresent`）时，核心在保存该结果的同一事务中、业务投影之前调用 `onLocalIntentFailed`，由 Handler 决定本机资料如何保留。
- `CollectionSubscriptionSyncHandler` 校验 `collectionId` 与 Natural Key 为同一个小写 UUID，并将最终活跃订阅 UUID 集合传给 `writeSubscriptions`；订阅未生效时调用 `detachSubscription` 解除账号归属，保留为仅本机合集（被拒绝为已下架/不存在时同时标记下架）。删除本机资料只能由云端真实取消触发。
- `writeSubscriptions` 必须使用创建 `SyncRepository` 的同一 `AppDatabase` 连接，只完成当前账号的业务表写入。网络、目录创建、文件删除和元数据补全必须在事务外执行。
- 生产回调接入 `CommunityCollectionRepository.projectSubscriptions`，只修改当前账号订阅并按差异写入，返回是否变化；旧记录在首次选择事务中认领。关系取消、学习资料清理与 Mutation 入队同事务，磁盘清理在事务后复查引用再执行。`sync_owner_user_id` 为空的社区合集是仅本机合集（首次同步前的旧订阅或未能同步的订阅），投影不处理，用户移除时不生成云端取消。
- v73 的 `communityContentPending` 显式记录资料待补全状态，跨重启保留并绕过常规内容刷新节流；成功补全或确认下架后清除。占位名称在生产组装层按 App 语言提供，创建时间保持真实加入时间。
- 内容刷新及下载绑定原本地订阅 ID，网络返回后及最终写入前复查原记录/账号归属或关联，不能因相同远端 UUID 被重新订阅而复用旧任务。

## 水位与失败

- 正常执行 Pull → 单条 Push → Pull；只有安全确认水位以内的操作退出乐观重放。conflict/rejected 不自动换版本重提。服务端订阅不比较基础版本，只有取消订阅可能 conflict。
- 首发前保存信封，重试保持原内容。后继操作仅继承已保存的前驱成功版本。Pull 变更的 `originMutationId` 证明本机操作已被应用，原响应丢失时在 Pull 事务中恢复准确结果；仍无法恢复时保留原版本约束，允许冲突，避免把跨设备版本当成本机成功版本。
- Bootstrap 收齐全部分页并重放增量后整体提交。普通 Pull 每页原子提交基线、水位、业务投影及 Cursor。Cursor 过期重新 Bootstrap，保留已知墓碑版本及待传意图。
- 已处理日志只保留未发送后继依赖的成功前驱和每个实体最近一次失败；失败在用户确认知晓（`dismissFailures`）或被后续操作取代后清理。`pendingMutations` 始终只返回尚未安全确认的操作。
- 原 Push 响应丢失或仅收到 duplicate 时，在安全确认事务内保存本地 `SyncReconciliation`。`outcomeUnavailable` 表示当前状态与意图一致但原处理结果未知；`intentNotPresent` 表示当前权威状态未保留该意图。两者都不冒充原服务端成功或错误码。
- 服务端水位超前、倒退、确认未发送操作、日志缺失或编号缺口（含服务端 `MUTATION_GAP`）以 `SyncIdentityException` 停止循环，核心不会自行重置编号。接入层收到后按账号清空同步状态、释放合集归属并重新 Bootstrap 和首次选择；同一次运行只自动重置一次。

## 调度与状态

- 核心暴露状态快照及状态流：停止、同步中、空闲、离线、认证失效、错误。
- 可重试网络错误及 429/5xx 使用 1、2、4、8、16、30 秒退避，附加最多 20% 抖动；协议提供的 Retry-After 是硬冷却边界，轮询、网络信号、手动请求和同账号恢复前台均不能提前绕过。成功后重置退避，停止时取消定时器但保留冷却截止时间。
- 401 暂停，包括手动请求；鉴权恢复后重新启动会话。未知实体或协议不兼容停止并暴露原异常。
- `UserSyncService` 在前台每 30 秒同步；启动、恢复、本地操作和 connectivity 辅助信号立即请求同步，实际请求结果决定网络状态。后台 `pause` 管理器和定时器但不取消在途请求，恢复前台 `resume`。
- 远程配置 `userSync` 客户端默认关闭，由提供同步接口的后端（`user-sync` 开关）下发开启；关闭时不请求同步、不提示首次选择，本地操作仍入队。
- 同一同步循环只整理一次；本地业务数据变化时才清理磁盘、刷新列表和触发内容补全，仍有待补全资料时继续重试补全。内容刷新未请求远端时不重新加载列表。
- `userSyncStateProvider` 暴露初始化、核心阶段、待传数量、最近成功时间和失败列表（合集名称与原因）；合集页显示轻量状态，失败时提供「知道了」清除，其它错误提供重试。首次选择等待主导航壳可见后自动提示，避免覆盖登录路由。

## 首次选择与退出

- 云端有任何历史（包含仅剩墓碑）时显示以云端为准、合并两端、以本机为准；无历史时确认一次同步范围说明后按合并开始。检查失败时不认作空云端。
- `InitialSyncPlan` 只持久化策略，存在即表示已选择；与初始化操作同一事务保存。选择事务采集最新本地快照；需要废弃选择前的未发送队列时生成新 Client ID，选择后的操作不重建。
- 本机已知下架且云端没有的旧订阅不上传，保留为仅本机。所有待传操作安全确认后即标记首次完成，未生效的操作作为失败提示，不阻塞完成。
- 主动退出可选择同步后退出、放弃修改并退出、取消；无待传操作时直接退出，不依赖网络；有待传操作时，同步失败或确认后的身份变化不会执行认证退出。明确退出后清理该账号社区投影与未共享资料，不生成云端取消；普通本地合集、播客和其它账号队列保留。
- 非主动失效只暂停并保留业务投影和待传操作；进入另一个账号前清理其它账号的业务投影，再启动新账号同步。
- 恢复备份前 `suspendForDatabaseReplacement` 停止同步并等待在途事务；新数据库打开后、Provider 重建前执行 `resetUserSyncForRestoredDatabase`，清空全部账号同步状态并释放合集归属，之后重新首次选择。真实后端双客户端验收属于第四批剩余工作。

## 诊断日志

同步日志统一带 `event=<名称>`，字段为 `key=value`，只记录编号、版本、数量、状态和固定说明，不记录合集 UUID、JWT 或请求正文。集成测试按这些事件核对行为及顺序（`test/features/user_sync/support/sync_log_recorder.dart`）。

| 标签 | 事件 | 用途 |
|---|---|---|
| `UserSync` | `manager_start` / `cycle_start reasons=` / `cycle_done cycle= durationMs=` / `cycle_failed phase= errorType= code= status= retryMs= detail=` | 循环起止、触发原因（start、poll、local_change、network、resume、retry、retry_after、manual、sign_out、restore）与失败分类 |
| `UserSync` | `push_sent mutationId= action= baseVersion= resend=` / `push_result status= code= currentState=` | 发送内容与服务端结果 |
| `UserSync` | `pull_page from= cursor= count= own= serverLast= acknowledged= hasMore=` / `bootstrap_done records= own=` / `cursor_expired` | 拉取进度、本机来源变更数和水位 |
| `UserSync` | `paused inFlight=` / `resumed` / `sync_deferred reason= remainingMs=` | 前后台与 Retry-After 冷却 |
| `UserSyncStore` | `mutation_enqueued` / `push_saved` / `result_recovered` / `reconciled outcome=` / `journal_pruned` / `failures_dismissed` / `client_renewed` / `sync_state_deleted scope=` | 队列、结果恢复、对账与身份重置 |
| `UserSyncSession` | `session_start` / `initial_choice_saved strategy= uploads= cancels= localOnly= claimed=` / `first_sync_completed` / `local_refresh` / `content_refresh reason=` / `failures_changed count= reasons=` / `identity_reset` / `identity_reset_skipped` / `foreground_changed` / `sync_enabled_changed` / `sign_out` / `local_only_removed` / `suspended_for_restore` / `service_error` | 会话、首次选择、界面刷新与异常处理 |
| `CommunityCollectionRepo` | `subscriptions_projected added= removed=` / `subscription_detached unavailable= audioCount=` / `ownership_released scope= count=` / `owned_subscriptions_cleared count=` | 本机资料的增删与归属变化 |

排查示例：资料被删除时，先找 `subscriptions_projected removed=`，再看紧随其后的 `pull_page`（投影在 Pull 事务内执行，事务提交后才输出 `pull_page`，所以投影日志在前）以及更早的 `push_result`；若前面是 `push_result status=rejected`，应出现 `subscription_detached` 而不是删除。日志在事务内输出，事务回滚时后面会跟随 `cycle_failed`。

后端对应日志（`fluency-frontend` 本地运行时输出到 `dev.log`）按 `userId`、`clientId` 关联客户端：

| 后端日志 | 字段 | 对应客户端事件 |
|---|---|---|
| `user-sync: bootstrap page completed` | `baseCursor` `itemCount` `hasNextPage` `firstPage` | `bootstrap_done baseCursor= records=` |
| `user-sync: pull completed` | `cursor` `nextCursor` `changeCount` `hasMore` `serverLastMutationId` `acknowledgedMutationId` | `pull_page from= cursor= count= serverLast= acknowledged=` |
| `user-sync: push completed` | `firstMutationId` `mutationCount` `committedMutationId` `statuses`（`rejected:<code>`、`conflict:<当前版本>`） | `push_sent` / `push_result` |
| `user-sync: <接口>: protocol anomaly` | 错误码 | `cycle_failed code=` |

### 真实后端联调

`scripts/test_user_sync_backend.sh` 运行 `test/features/user_sync/user_sync_backend_e2e_test.dart`：设备使用生产 `SyncApiClient.authenticated`（Token Gate、client-info 头、401 单次重试）连接本地后端，服务端行为全部真实，离线、响应丢失和请求在途只在客户端一侧注入；每步再用只读连接核对 `user_sync_state`、`user_sync_clients`、`user_sync_changes`、`user_collection_subscriptions`（按测试账号过滤）及 `collections` 的 `id/status`。

- 前置：`(cd ../fluency-frontend && pnpm run dev --filter=app 2>&1 | tee dev.log)`；环境变量 `ECHO_LOOP_DB_READ_ONLY_URI`。
- 账号：脚本用后端 `.env.local` 的 service role 为专用账号 `user-sync-e2e@echo-loop.top` 签发一次性登录（不发邮件），令牌只经环境变量传给测试进程。
- 写入范围：只通过同步接口写该账号的同步数据。每个场景开始前和全部结束后通过接口取消该账号全部订阅（清理用 `e2e-reset-` 前缀的 Client ID）；变更日志按设计保留，断言只针对场景开始后的新变更。
- 未设置 `USER_SYNC_E2E_API`、`USER_SYNC_E2E_TOKEN`、`USER_SYNC_E2E_USER_ID`、`ECHO_LOOP_DB_READ_ONLY_URI` 时整组跳过，不影响常规 `flutter test`。
