# 用户同步核心接入约定

同步模块位于 `lib/features/user_sync/`。生产订阅入口通过 `UserSyncService` 调用核心；`SyncManager` 继续只负责协议循环。

## 会话与首次选择

- 为当前登录账号获取 `SyncScope`，将已绑定该账号鉴权的 `SyncRemoteDataSource` 注入 `SyncManager`。身份变化时立即停止旧管理器，等待旧操作退出后再启用新同步会话；生产 API 在 Token Gate 之后、实际发送之前校验绑定账号，不依赖 SDK 事件投递时序。
- 首次选择前调用 `start(scope, synchronizeLocal: false)`：完整读取 Bootstrap 和增量，仅提交账号隔离的权威基线，不写业务投影、不 Push、不标记首次同步完成。
- 由 `UserSyncService` 在同一事务中持久化首次选择及初始化差量后，才以 `synchronizeLocal: true` 启动。这个参数是接入层的授权边界，核心不能自行决定上传旧订阅。
- 每个 Handler 与一个本机规划器一起注册，首次同步和升级补录共用注册。旧计划缺少实体清单时按仅支持社区订阅读取。新增实体等待完整 Pull 或 Bootstrap，再在最后一页的事务内写入队列、更新清单并执行投影。播客补录只追加云端缺少的有效本机订阅。
- `requestSync()` 合并并发触发；`stop()` 取消请求与重试定时器，并使在途响应失效。事务在提交前检查会话代次，过期业务投影也会回滚。
- `dispose()` 等待循环退出并关闭状态流。管理器不持有 API 客户端的所有权，API 客户端由创建方释放。

## Handler 与业务事务

- `SyncEntityHandler` 解释实体协议、重放乐观操作、补齐具体 Push 结果中的权威版本，并提交业务投影。核心不访问社区合集表。
- 本机操作确定未生效（conflict、rejected，或响应丢失后 `intentNotPresent`）时，核心在保存该结果的同一事务中、业务投影之前调用 `onLocalIntentFailed`，由 Handler 决定本机资料如何保留。
- `CollectionSubscriptionSyncHandler` 校验 `collectionId` 与 Natural Key 为同一个小写 UUID，并将最终活跃订阅 UUID 集合传给 `writeSubscriptions`；订阅未生效时调用 `detachSubscription` 解除账号归属，保留为仅本机合集（被拒绝为已下架/不存在时同时标记下架）。删除本机资料只能由云端真实取消触发。
- `PodcastSubscriptionSyncHandler` 使用 `podcast_subscription` 与 `podcastKey`。新订阅的自然键为完整 HTTP(S) 来源链接，最多 2048 UTF-8 字节。Apple 链接用于查找 Feed，其它链接直接用作 Feed 地址。本机操作与待传记录同事务，远端投影只写占位记录，资料在事务外补全。失败时解除账号归属并保留本机资料。
- `CloudDriveSubscriptionSyncHandler` 使用 `cloud_drive_subscription` 与 `folderKey`。自然键为 `服务商:账号:目录路径`，路径原样保留，最多 2048 UTF-8 字节；字段不合法或超长的目录只保存在本机。只同步订阅关系：其它设备投影为以目录名命名的合集，由网盘刷新补全文件列表（需在该设备连接同一网盘账号）；合集名称和封面只保存在本机。播客与网盘订阅共用 `KeyedSubscriptionRepository` 的本机读写、首次规划和订阅入口，取消订阅统一走 `unsubscribeFeedCollection`。
- 收藏与学习进度的音频身份为 `FavoriteAudioIdentity`：社区文件、播客单集和网盘文件三种，规则一致。网盘文件以 `cloudFolderKey`（与网盘订阅的 `folderKey` 相同）加 `cloudFileId`（`<文件 ID>.<扩展名>`）定位，`cloudFileName` 只供其它设备显示，不参与身份、自然键和快照比较。收藏句与来源句文字对三种来源都随收藏上传，云端缺少文字时由有文字的设备补传；App 1.1.6 及以前的版本收到播客或网盘文字会中止同步，需升级。
- 网盘文件不要求先列出目录：合集已在本机而文件不存在时，`CloudDriveItemResolver` 写入占位条目，未授权的设备也能看到收藏和进度；目录刷新按同一地址沿用占位条目并补全名称、日期和字幕。占位条目只在会话对账之后由 `reprojectPending` 与 `projectNewMaterials` 写入，并先补投影收藏：对账以「材料可用而本机没有收藏」判断本机删除，提前写入会误删云端收藏。
- 每次 Pull 与 Bootstrap 以 `audioSources` 声明可解码的音频来源，服务端不向未声明的旧版本下发新来源。计划中的 `InitialSyncPlan.audioSources` 记录建立基线时声明的来源；升级后来源变多时，共享 Cursor 已越过旧版本拿不到的记录，会话启动时置回 `bootstrapCompleted` 重建一次基线。重建前先入队本机存量收藏，避免被云端旧的删除记录清除。新增来源时，扩展 `FavoriteAudioIdentity` 并加入 `syncedAudioSources` 即可触发。
- `writeSubscriptions` 必须使用创建 `SyncRepository` 的同一 `AppDatabase` 连接，只完成当前账号的业务表写入。网络、目录创建、文件删除和元数据补全必须在事务外执行。
- 生产回调接入 `CommunityCollectionRepository.projectSubscriptions`，只修改当前账号订阅并按差异写入，返回是否变化；旧记录在首次选择事务中认领。关系取消、学习资料清理与 Mutation 入队同事务，磁盘清理在事务后复查引用再执行。`sync_owner_user_id` 为空的社区合集是仅本机合集（首次同步前的旧订阅或未能同步的订阅），投影不处理，用户移除时不生成云端取消。
- v73 的 `communityContentPending` 显式记录资料待补全状态，跨重启保留并绕过常规内容刷新节流；成功补全后清除。订阅关系即刻写入本机，资源库卡片等待首次资料补全。同步播客在单集和 Feed 信息写好后展示，失败时继续走后台节流重试。失败记录只保存在内存中：由同步服务在每次尝试后写入 `CommunityContentFailureStore`（成功或下架移出，失败加入，全量同步时修剪已取消订阅的合集）；资源库与详情页通过 `communityContentFailuresProvider` 只读订阅，二者都不依赖同步服务本身。重启后由下一次同步重新判定。仅「从未补全且已下架」的订阅隐藏（`getAllVisible`）；这类行的标记保持不变，并按常规基线重试，重新上架后补全并展示，不在每轮同步中请求已下架的合集。占位名称在生产组装层按 App 语言提供，创建时间保持真实加入时间。
- 内容刷新及下载绑定原本地订阅 ID，网络返回后及最终写入前复查原记录/账号归属或关联，不能因相同远端 UUID 被重新订阅而复用旧任务。

## 水位与失败

- 正常执行 Pull → 批量 Push → Pull；只有安全确认水位以内的操作退出乐观重放。每次 Push 从队首取连续的待传操作，最多 100 条；同键后继操作的前驱若在同一批且尚未发送过，后继留到下一批，等前驱结果返回后再继承其成功版本。每轮只推送推送阶段开始前已入队的操作，之后入队的留给下一次触发。
- 触发与延后上传：订阅、收藏等用户操作入队后立即请求同步。学习时长、学习进度与收藏复习属于延后上传的实体：定时轮询与网络恢复触发的同步若待传只有这些实体，本轮只 Pull 不 Push；学习任务结束（本次会话记录过时长）、回到前台、启动、手动同步、退出登录与会话对账都会把它们与其它操作一起批量上传。学习期间其它设备看不到本机的增量，学习结束后可见。conflict/rejected 不自动换版本重提。服务端订阅不比较基础版本，只有取消订阅可能 conflict。
- 首发前保存信封，重试保持原内容。后继操作仅继承已保存的前驱成功版本。Pull 变更的 `originMutationId` 证明本机操作已被应用，原响应丢失时在 Pull 事务中恢复准确结果；仍无法恢复时保留原版本约束，允许冲突，避免把跨设备版本当成本机成功版本。
- Bootstrap 收齐全部分页并重放增量后整体提交，只替换本次声明实体的基线，未声明（关闭类别）实体的基线保留。普通 Pull 每页原子提交基线、水位、业务投影及 Cursor。Cursor 过期重新 Bootstrap，保留本机已知的删除记录及待传意图。计划缺少的新实体（升级新增或重新开启）只为这些实体单独 Bootstrap，不移动共享 Cursor。
- 已处理日志只保留未发送后继依赖的成功前驱；已安全确认的失败处理结果已在保存时写入业务表，随日志修剪删除，不再保留在队列中。失败不向用户展示，只记入诊断日志 `mutation_failed`。`pendingMutations` 始终只返回尚未安全确认的操作。
- 原 Push 响应丢失或仅收到 duplicate 时，在安全确认事务内保存本地 `SyncReconciliation`。`outcomeUnavailable` 表示当前状态与意图一致但原处理结果未知；`intentNotPresent` 表示当前权威状态未保留该意图。两者都不冒充原服务端成功或错误码。
- 服务端水位超前、倒退、确认未发送操作、日志缺失或编号缺口（含服务端 `MUTATION_GAP`）以 `SyncIdentityException` 停止循环，核心不会自行重置编号。接入层收到后只暂停该账号的同步，保留本机资料与待上传修改，不自动清空同步状态。恢复只能由用户或开发者手动重置：清空同步状态、释放合集归属、重新 Bootstrap 并重新首次选择，确认前需提示将丢弃的待上传修改数量。

## 调度与状态

- 核心暴露状态快照及状态流：停止、同步中、空闲、离线、认证失效、错误。
- 可重试网络错误及 429/5xx 使用 1、2、4、8、16、30 秒退避，附加最多 20% 抖动；协议提供的 Retry-After 是硬冷却边界，轮询、网络信号、手动请求和同账号恢复前台均不能提前绕过。成功后重置退避，停止时取消定时器但保留冷却截止时间。
- 401 暂停，包括手动请求；鉴权恢复后重新启动会话。未知实体或协议不兼容停止并暴露原异常。
- `UserSyncService` 在前台每 5 分钟兜底同步；启动、恢复、本地操作和 connectivity 辅助信号立即请求同步，桌面端窗口重新获得焦点（失焦只是 inactive，仍算前台）且距上次同步循环开始已满 1 分钟时补同步一次，实际请求结果决定网络状态。后台 `pause` 管理器和定时器但不取消在途请求，恢复前台 `resume`。
- 远程配置 `userSync` 客户端默认关闭，由提供同步接口的后端（`user-sync` 开关）下发开启；关闭时不请求同步、不提示首次选择，本地操作仍入队。
- 同一同步循环只整理一次；本地业务数据变化时才清理磁盘、刷新列表和触发内容补全，仍有待补全资料时继续重试补全。内容刷新未请求远端时不重新加载列表。
- `userSyncStateProvider` 暴露初始化、核心阶段、待传数量和最近成功时间。同步设置页与资源库标题双击（`UserSyncShortcutTitle`）共用 `triggerUserSyncEntry`：首次选择未完成时打开选择弹窗，登录失效时引导重新登录，其它状态手动同步；同步进行中行与标题旁的同步图标持续旋转（`UserSyncSpinningIcon`），并禁止再次触发。首次选择等待主导航壳可见后自动提示（`UserSyncPromptListener`），避免覆盖登录路由。选择“稍后”后，推迟状态按账号保存在本机，不再自动弹窗；设置页「数据」分组显示「启动同步」入口，首次选择方案保存后自动隐藏。重置本机同步状态会清除此推迟状态。

## 首次选择与退出

- 首次检查云端有历史（包含仅剩删除记录）时显示现有三种策略。云端和本机从未同步时自动执行合并。检查失败时等待重试。
- 首次选择按实体类型比较本机与云端订阅，界面显示社区合集与播客的合计数量。
- `InitialSyncPlan` 持久化策略和已纳入的实体，存在即表示已选择；与初始化操作同一事务保存。选择事务采集最新本地快照；需要废弃选择前的未发送队列时生成新 Client ID，选择后的操作不重建。
- 本机已知下架且云端没有的旧订阅不上传，保留为仅本机。所有待传操作安全确认后即标记首次完成，未生效的操作作为失败提示，不阻塞完成。
- 主动退出只清除登录凭证：同步运行中且有未同步修改时可选择同步并退出、直接退出、取消；无未同步修改时直接退出，不依赖网络；同步失败或确认后的身份变化不会执行认证退出。本机数据、同步身份、待传队列与权威基线全部保留，同一账号再次登录后继续同步；登录其它账号前需清空本机数据（见实施计划 §7）。
- 非主动失效只暂停并保留业务投影和待传操作；进入另一个账号前清理其它账号的业务投影，再启动新账号同步。
- 清空本机数据前 `suspendForDatabaseReplacement` 停止同步并等待在途事务，新数据库打开后由 Provider 重建同步服务。首次同步时云端无历史自动合并，云端已有历史则提示用户选择。播客键与客户端测试矩阵见 [播客订阅多端同步计划](./user-sync-podcast-plan.md)。

## 诊断日志

同步日志统一带 `event=<名称>`，字段为 `key=value`，只记录编号、版本、数量、状态和固定说明，不记录合集 UUID、JWT 或请求正文。集成测试按这些事件核对行为及顺序（`test/features/user_sync/support/sync_log_recorder.dart`）。

| 标签 | 事件 | 用途 |
|---|---|---|
| `UserSync` | `manager_start` / `cycle_start reasons=` / `cycle_done cycle= durationMs=` / `cycle_failed phase= errorType= code= status= retryMs= detail=` | 循环起止、触发原因（start、poll、focus、local_change、favorite_change、study_session_end、reconcile、network、resume、retry、retry_after、manual、sign_out）与失败分类 |
| `UserSync` | `push_batch first= count= resend=` / `push_sent mutationId= action= baseVersion= resend=` / `push_result status= code= currentState=` / `push_deferred reason=after_limit next= limit=` / `push_deferred reason=deferred_entities count=` | 批次、发送内容、服务端结果与本轮不推送的操作 |
| `UserSync` | `mutation_failed mutationId= entityType= cause=` | 本机操作确定未生效（`cause=rejected code=` / `conflict` / `intentNotPresent`）；失败的唯一留痕位置，不含 Natural Key |
| `UserSync` | `pull_page from= cursor= count= own= serverLast= acknowledged= hasMore=` / `bootstrap_done records= own=` / `cursor_expired` | 拉取进度、本机来源变更数和水位 |
| `UserSync` | `paused inFlight=` / `resumed` / `sync_deferred reason= remainingMs=` | 前后台与 Retry-After 冷却 |
| `UserSyncStore` | `mutation_enqueued` / `push_saved` / `result_recovered` / `reconciled outcome=` / `journal_pruned` / `client_renewed` / `sync_state_deleted` / `bootstrap_required` | 队列、结果恢复、对账与手动重置 |
| `UserSyncSession` | `session_start` / `initial_choice_saved strategy= uploads= cancels= localOnly= claimed=` / `entity_backfill_planned count=` / `first_sync_completed` / `local_refresh cycle= sources=` / `content_refresh reason= targets=` / `subscribe_content_requested` / `subscribe_content_deferred` / `identity_halted` / `foreground_changed` / `sync_enabled_changed` / `sign_out` / `local_only_removed` / `feed_subscribed entityType= synced= syncable=` / `feed_unsubscribed entityType= synced=` / `suspended_for_database_replacement` / `baseline_outdated from= to=` / `favorites_reprojected count= changed=` / `service_error` | 会话、首次选择、实体升级补录、界面刷新与异常处理 |
| `UserSyncProgress` | `progress_projected entityType= action= count=` / `progress_pending reason=` / `progress_conflict currentState=` / `progress_rejected code=` / `progress_local_only reason=` / `progress_backfill_planned` / `progress_reconciled` / `progress_cleared` | 学习进度实体（当前为收藏复习）的投影、待挂载、冲突与补录，规则见[学习进度多端同步计划](./user-sync-progress-plan.md) |
| `UserSyncFavorites` / `UserSyncCloudDrive` | `favorite_reconciled uploads= deletes= uploadsOnly=` / `cloud_item_placeholder_created collection= item= named=` | 收藏会话对账；为未列出的网盘文件写入占位条目 |
| `CloudAccess` | `access_checked item= provider= result= durationMs=` / `reconnect_requested reason=` / `reconnect_finished connected=` | 打开网盘素材前的授权门禁与连接引导，见下 |
| `CommunityCollectionRepo` | `subscriptions_projected added= removed=` / `subscription_detached unavailable= audioCount=` / `ownership_released count=` / `owned_subscriptions_cleared count=` | 本机资料的增删与归属变化 |
| `CommunitySync` | `sync_requested scope= merged=` / `sync_started scope= waitedMs=` / `sync_snapshot snapshot= pending=` / `sync_skipped target= reason=` / `collection_unchanged target= fetchMs=` / `collection_synced target= files= added= removed= fetchMs= applyMs=` / `full_fetch_cleared target= failedFiles=` / `sync_summary scanned= unchanged= added= removed= failed=` / `sync_done scope= outcome= durationMs=` | 社区合集同步请求是否被在途任务合并、排队等待、快照内待补全数量、未变化跳过与完整拉取、单合集拉取与入库耗时；合集标识只含本地 ID 前 8 位 |

网盘授权门禁：打开未下载的网盘素材一律经过 `lib/widgets/cloud_access_gate.dart` 的 `ensureCloudAccess`，判断逻辑在 `CloudAccess`，各服务商实现 `CloudSource.authorize`。未授权或账号不符时引导连接，连接成功才继续；网络失败不拦截，由目标页面展示下载失败；已下载的素材不检查，可离线使用。合集刷新等已经得到失败结果的场景用同一文件的 `reconnectCloudAccount` 与 `showCloudFailure`，页面不自行判断授权或弹窗。

排查示例：资料被删除时，先找 `subscriptions_projected removed=`，再看紧随其后的 `pull_page`（投影在 Pull 事务内执行，事务提交后才输出 `pull_page`，所以投影日志在前）以及更早的 `push_result`；若前面是 `push_result status=rejected`，应出现 `subscription_detached` 而不是删除。日志在事务内输出，事务回滚时后面会跟随 `cycle_failed`。

### 真实后端联调

`test/features/user_sync/user_sync_backend_e2e_test.dart` 连接真实后端运行同步场景：设备使用生产 `SyncApiClient.authenticated`（Token Gate、client-info 头、401 单次重试），离线、响应丢失和请求在途只在客户端一侧注入。服务端状态只经由公开同步接口（bootstrap、pull）核对，候选合集来自公开目录接口。

- 环境：`USER_SYNC_E2E_API`、`USER_SYNC_E2E_USER_ID`、`USER_SYNC_E2E_TOKEN`。测试账号与访问令牌由维护者提供，不在本仓库记录。未设置时整组跳过，不影响常规 `flutter test`。
- 写入范围：只通过同步接口写专用测试账号的数据。每个场景开始前和全部结束后取消该账号的全部订阅（清理用 `e2e-reset-` 前缀的 Client ID）；断言只针对场景开始后的新变更。
- 变更的来源客户端与操作编号属于服务端职责，不在客户端联调中核对。
