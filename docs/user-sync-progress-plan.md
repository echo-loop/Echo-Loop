# 学习进度多端同步计划（收藏复习、学习时长、音频学习进度）

> 状态：三个客户端阶段已接入，真实后端双设备验收待完成。
>
> **恢复指引**：上下文丢失后先读本文件，再读 [收藏同步计划](./user-sync-favorites-plan.md) 与 [用户同步接入约定](./user-sync-client-contract.md)。

## 1. 范围

| 能力 | 同步的内容 | 实体 |
|---|---|---|
| 收藏复习进度 | 每个可同步收藏的记忆调度快照，以及复习评分事件（用于复习统计） | `favorite_review`、`favorite_review_event` |
| 学习时长 | 按拥有设备、本地日期、学习阶段拆分的时长 | `study_time_day`、`study_time_stage_day` |
| 共享合集与播客音频的学习进度 | 学习进度快照、播放断点、阶段完成记录 | `audio_progress`、`audio_playback_position`、`audio_stage_completion` |

**不同步**：音频与视频文件本身；本地导入音频及其收藏；本地自建合集；视频字幕遮罩（设备偏好）；学习统计中的输入/输出词数与打卡状态（本批不做，记为后续项）。

**同步前提**：与收藏同步一致，只同步来源可同步的内容。音频身份见 §3；本地导入音频的进度、断点与完成记录只留本机。

## 2. 通用规则（服务端与客户端共同遵守）

### 2.1 操作与结果

- 操作只有 `upsert` 与 `delete`。
- 每个实体声明一种类别：
  - **快照（LWW）**：`upsert` 携带完整快照；服务端比较**排序键**决定去留。`delete` 需要 `baseVersion` 与服务端版本一致。
  - **追加（append-only）**：记录一经写入不可修改。`upsert` 只新增；同一键的同内容重复提交为 `noop`，内容不同为 `conflict`。不接受 `delete`。
  - **拥有者行（owner row）**：每个设备只写自己的行，`upsert` 整行替换，无排序键，不产生冲突。
- 快照 `upsert` 的结果：
  - 无行 → `applied`，分配新版本并写变更日志。
  - 存储的快照与提交内容规范化后相同 → `noop`。
  - 提交的排序键更大，或排序键相同但次序键更大 → `applied`（替换）。
  - 否则 → `conflict`，`currentState = 'present'`。客户端按 §4.4 以云端基线为准恢复本机。
- 排序键比较：先比实体定义的**主排序键**（数值，越大越新）；相同时比较实体定义的**次排序键**（字符串字典序，缺失视为最小，没有定义则跳过）；仍相同时比较**次序键**：规范化 JSON 字符串的字典序（确定性，所有端结果一致）。
- 规范化 JSON：只含业务载荷（不含 `serverVersion` 等信封字段），键按 UTF-16 码元升序排列，无空白，标量按标准 JSON 编码（等价于对排好序的对象执行 `JSON.stringify` / `jsonEncode`）。两份内容不同的快照总能分出先后。
- 快照 `delete`：无行 → `noop`；`baseVersion` 与服务端版本相同 → `applied`；不同 → `conflict`，`currentState = 'present'`。
- 只有真正写入时才产生变更日志（`applied`）。`noop`、`conflict`、`rejected` 不产生变更。

### 2.2 数据格式

- `data` 是扁平标量对象：字符串、整数、布尔、null。不允许嵌套对象或数组。
- 时间点统一为 ISO-8601 UTC 字符串，精确到毫秒，形如 `2026-12-03T01:02:03.456Z`。
- 时长与位置为整数毫秒。
- 本机 `revision`、`scheduleRevisionAfter`、拥有设备内部的自增序号等**仅本机有意义的字段不上传**。
- 未知字段拒绝（严格校验）。

### 2.3 键与长度

- `naturalKey` 由客户端确定性生成，服务端从 `data` 推导键并要求二者相等（不等 → `NATURAL_KEY_MISMATCH`）。
- 键上限 2048 个 UTF-8 字节（服务端）。客户端生成的键不得超过该上限。客户端对早期实体（社区订阅、收藏句、收藏词、收藏意群）仍按 256 字符校验；播客订阅与本文件的新实体按 2048 UTF-8 字节校验。
- 播客音频的键使用 SHA-256 摘要，避免完整链接进入键（见 §3）。

### 2.4 协议兼容

- 新实体只在客户端声明支持后下发。pull 与 bootstrap 的 GET 请求增加查询参数 `entityTypes`（逗号分隔的实体类型列表）；服务端只返回列表中的实体。未携带该参数时，服务端按旧客户端处理，只返回本次改动之前已存在的实体类型（社区订阅、播客订阅、收藏句、收藏词、收藏意群），与今天完全一致。
- 客户端声明的列表由已注册的实体 Handler 派生（只声明能解析的类型）。
- 升级后新增的实体从未随旧 Cursor 下发，增量 Pull 拿不到其它设备的存量。客户端发现首次计划尚未纳入某些已注册实体时，本次同步改为携带完整列表的 **Bootstrap**，在最后一页事务内完成补录（§5.5）并更新计划；之后的 Pull 携带完整列表。这与「补录完成后才按新类型增量拉取」等价，不会漏掉存量数据。
- 旧客户端不认识的实体类型会按协议停止同步，因此实体类型必须经过声明过滤，不能直接下发。

### 2.5 实现细化（服务端已按此实现，两端必须一致）

- **规范化 JSON**：`data` 的全部字段（不含 `serverVersion`）按键名升序（UTF-16 码元序）排列，无空白，值按标准 JSON 编码，形如 `{"a":1,"b":"x"}`。字典序比较同样按 UTF-16 码元。只用于判断内容相同与快照排序键相同时的决胜。
- **时间比较**：排序键中的时间按毫秒数值比较（服务端解析后比较），不按字符串比较。
- **键长**：新实体的 `naturalKey` 按 UTF-8 字节限制为 2048；收藏、社区订阅沿用原 256 字符上限。
- **`entityTypes` 参数**：逗号分隔、无空格，每项形如 `[a-z][a-z0-9_]{0,63}`。格式错误或包含服务端未注册的实体类型 → 400 `INVALID_REQUEST`。重复项忽略。Bootstrap 分页期间必须保持同一组声明，否则 pageToken 指向的实体不在声明内 → 400 `INVALID_PAGE_TOKEN`。Pull 被过滤的变更视为已越过，`nextCursor` 与确认水位规则不变。
- **快照 `delete` 的数据**：只含推导键所需的字段。`favorite_review` 为 `favoriteKind`、`favoriteKey`；`audio_progress`、`audio_playback_position` 为四个音频身份字段。服务端下发的 `delete` 变更 `data` 为同样字段加 `serverVersion`。
- **不支持的操作**：追加实体与拥有者行的 `delete`、任何实体的其它 action → `rejected`，代码 `UNSUPPORTED_ACTION`。
- **冲突**：快照与追加实体的 `conflict` 都返回 `currentState = 'present'` 与 `currentServerVersion`。追加实体同内容重复提交返回 `noop`，`serverVersion` 为已存在记录的版本。
- **拥有者校验**：学习时长 `data.clientId` 必须等于本次 push 的 `clientId`，否则 `rejected`，代码 `INVALID_MUTATION_DATA`。
- **级联删除的来源**：收藏删除引起的 `favorite_review` `delete` 变更与收藏的 `delete` 变更属于同一条 Mutation，二者 `originMutationId` 相同，复习的 seq 紧随收藏之后。
- **字段取值**（未列出的按 §4 的说明）：
  - 收藏键：`sentence` 的 `favoriteKey` 为 UUID（服务端存为小写）；`word`、`sense_group` 为 1–256 字符，原样比较。
  - `profileId`、`modelId`：1–128 字符。`operationId`：`[A-Za-z0-9._:-]{1,128}`（不含 `/`）。
  - `localDate`：真实存在的日历日；`clientId` 与同步协议的客户端标识格式相同。
  - `stage`、`subStage`、`currentStage`、`currentSubStage`：客户端枚举键，`[A-Za-z][A-Za-z0-9_]{0,63}`。
  - `audio_progress`：`difficulty` 为 0–4；`totalStudyDurationMs`、`blindListenPassCount` 为非空整数 ≥ 0；其余句子索引与遍数为可空整数 ≥ 0；`firstLearnCompletedAt`、`lastStageCompletedAt`、`currentStageStartedAt`、两个断点保存时间与 `manualUnlockAt` 为可空时间；`skippedSubStages`、`planVersionsJson` 为字符串（≤ 4096 字符，可为空串）；`isPaused` 为布尔；`updatedAt` 必填。
  - 所有字段都必须出现（可空字段传 `null`），缺字段视为无效数据。

## 3. 音频身份

| 来源 | 身份字段 | 自然键 |
|---|---|---|
| 社区合集音频 | `audioSource = 'community'`，`remoteAudioId`（小写 UUID） | `community/<remoteAudioId>` |
| 播客单集 | `audioSource = 'podcast'`，`podcastKey`（同步键，HTTP(S) 链接），`episodeGuid` | `podcast/<sha256hex(podcastKey + "\n" + episodeGuid)>` |

身份字段在数据里全部带上（另一来源的字段为 null），键由身份字段派生，服务端校验派生键与 `naturalKey` 相同。判定函数在出站与投影两侧共用，不另写一套。

## 4. 实体定义

### 4.1 favorite_review（快照）

- 键：`<favoriteKind>/<favoriteKey>`，`favoriteKind` 取 `sentence`、`word`、`sense_group`，`favoriteKey` 分别为 `memorySubjectId`、`word`、`phraseText`。
- 前提：对应收藏在服务端存在。不存在 → `rejected`，代码 `FAVORITE_NOT_FOUND`。
- 数据：`favoriteKind`、`favoriteKey`、`phase`（`newItem`、`learning`、`review`、`relearning`）、`dueAt`、`lastReviewedAt`（可空）、`reviewCount`（整数 ≥ 0）、`lapseCount`（整数 ≥ 0）、`profileId`、`profileVersion`（≥ 1）、`modelId`、`modelStateVersion`（≥ 1）、`modelStateJson`（字符串，≤ 16 KiB）、`createdAt`、`updatedAt`。
- 主排序键：`reviewCount`。次排序键：`lastReviewedAt`（缺失视为最小）。
- 只有 `reviewCount > 0` 的调度才上传。从未复习的收藏保持本机初始调度，不产生云端状态。
- 删除：收藏被删除时，服务端在同一事务中删除该快照并写入 `delete` 变更，`data` 只含 `favoriteKind`、`favoriteKey`。客户端收到后，若本机收藏也已删除（或在回收站），归档本机调度；本机收藏仍有效（例如已重新收藏）时不处理。客户端不主动发起该实体的 `delete`。
- 时间精度：客户端本机调度时间按秒存储，上传的时间毫秒部分为 `.000`；比较远端快照时按本机精度截断，避免亚秒差异导致每轮重复投影。

### 4.2 favorite_review_event（追加）

- 键：`<favoriteKind>/<favoriteKey>/<operationId>`。
- 数据：`favoriteKind`、`favoriteKey`、`operationId`、`sequence`（整数 ≥ 1，仅表示设备内顺序）、`rating`（`again`、`hard`、`good`、`easy`）、`isLapse`（布尔）、`reviewedAt`、`responseTimeMs`（可空，0 到 86400000）、`profileId`、`profileVersion`、`modelId`、`modelStateVersion`、`dueBefore`、`dueAfter`、`createdAt`。
- 不要求收藏仍然存在：收藏删除后，历史评分仍保留，统计不受影响。
- 同一评分可能因离线重试而重复提交，追加语义保证幂等。
- 客户端投影：按 `operationId` 去重插入本机事件表，内容不改写。本机事件表要求 (调度, 序号) 唯一，插入远端事件后按 `reviewedAt`、再按 `operationId` 重排该调度的设备内序号（1..n）；`sequence` 字段本身不参与跨端比较。
- 事件需要本机已有对应调度：收藏句按 `favoriteKey`（即记忆主体）直接定位，收藏已删除时仍可挂到归档调度；词与意群的记忆主体由各设备生成，需要本机收藏行。找不到时待挂载，之后每轮投影重试。

### 4.3 study_time_day（拥有者行）

- 键：`<clientId>/<localDate>`，`localDate` 为设备本地日历日（`YYYY-MM-DD`）。
- 数据：`clientId`、`localDate`、`studyTimeMs`、`inputTimeMs`、`outputTimeMs`（整数 0 到 172800000，即 48 小时）。
- 只有 `clientId` 对应的设备写入该行；服务端应校验 `clientId` 与提交设备一致（需要时在服务端计划中补充上下文字段）。

### 4.4 study_time_stage_day（拥有者行）

- 键：`<clientId>/<localDate>/<stage>`，`stage` 取 `blindListen`、`intensiveListen`、`listenAndRepeat`、`retell`、`reviewDifficultPractice`、`savedSentencesReview`、`savedVocabularyReview`、`freePlayer`（与客户端 `StudyStage` 枚举名一致；新增阶段须同时更新两端白名单）。
- 数据：`clientId`、`localDate`、`stage`、`studyTimeMs`、`inputTimeMs`、`outputTimeMs`。

### 4.5 audio_progress（快照）

- 键：§3 的音频自然键。
- 数据：§3 的身份字段，加上学习进度字段：`currentStage`、`currentSubStage`、`difficulty`、`firstLearnCompletedAt`、`lastStageCompletedAt`、`currentStageStartedAt`、`totalStudyDurationMs`、`blindListenPassCount`、`blindListenSentenceIndex`、`intensiveListenSentenceIndex`、`intensiveListenDifficultCount`、`intensiveListenPassCount`、`shadowingPassCount`、`shadowingSentenceIndex`、`difficultPracticeSentenceIndex`、`retellSentenceIndex`、`retellPassCount`、`freePlayBlindListenSentenceIndex`、`freePlayIntensiveListenSentenceIndex`、`freePlayShadowingSentenceIndex`、`freePlayDifficultPracticeSentenceIndex`、`freePlayRetellSentenceIndex`、`newLearningBreakpointSavedAt`、`freePlayBreakpointSavedAt`、`skippedSubStages`、`isPaused`、`manualUnlockAt`、`planVersionsJson`、`updatedAt`。
- 主排序键：`updatedAt`。次排序键：规范化 JSON。
- 删除：本机清空进度时发送 `delete`，`baseVersion` 为本机基线版本；云端版本不同则冲突，本机以云端为准。

### 4.6 audio_playback_position（快照）

- 键：§3 的音频自然键。
- 数据：§3 的身份字段，加 `positionMs`（整数 ≥ 0）、`playlistMode`（0 或 1）、`savedAt`。
- 主排序键：`savedAt`。删除语义同 §4.5。

### 4.7 audio_stage_completion（追加）

- 键：`<音频自然键>/<stage>/<subStage>/<completedAtMs>`，`completedAtMs` 为毫秒整数。
- 数据：§3 的身份字段，加 `stage`、`subStage`、`completedAt`、`durationMs`（整数 ≥ 0）。
- 音频进度被删除（清空进度）时，完成记录不删除云端历史；本机同样保留可见历史的规则由客户端计划决定。

## 5. 客户端规则

### 5.1 出站

- 所有写入都在同一本地事务中记录待传操作。入口放在数据访问层（DAO 或 repository），不依赖调用方记得调用。
- 学习统计与学习进度的写入入口很多，禁止逐个调用点补入队；必须在统一写入方法中完成。
- 同一键在待传队列中只保留最新快照，避免学习时长每次写入都产生一条操作。客户端实现：入队时若同键最新一条操作尚未发送（且动作与基础版本相同），直接改写它的数据，不分配新编号；已发送的操作不可改写（重试必须使用原信封），此时追加新操作。日志 `mutation_coalesced`。
- 入队前检查：同步会话活跃、开关开启、对象可同步。否则只写本机。

### 5.2 投影

- 投影在远端变更所在事务内完成，并与基线、水位一起提交。
- 快照投影：找不到对应本机音频时只保留权威记录（待挂载）；音频出现后补投影，与收藏的待挂载机制一致。
- 收藏复习：本机收藏存在时才投影调度（收藏在回收站时投影为归档调度）；收藏不存在则保留待挂载，日志 `progress_pending reason=favorite-unavailable`。收藏补投影（音频晚到）后立即补投影其复习快照与事件。
- 本机仍有未确认的同键操作时不接收该键的远端投影；已确定失败的操作不再阻挡。
- 学习时长：拥有者行写入本机表，并重算该日合计（见 §5.4）。

### 5.3 冲突

- 快照 `upsert` 返回 `conflict`（或响应丢失后意图未保留）：`onLocalIntentFailed` 以权威基线恢复本机，不自动换版本重提；随后 Pull 到的云端快照按排序键继续覆盖本机。
- 快照 `upsert` 返回 `rejected`（如 `FAVORITE_NOT_FOUND`）：不重试，保留本机调度，记录 `progress_rejected`。
- 快照 `delete` 冲突：以云端为准恢复本机。
- 追加实体冲突：保留本机事件，并记录诊断日志；通常不会发生，因为事件内容由设备唯一生成。

### 5.4 学习时长的本机模型

- 本机保存**拥有者行**（拥有者 = 设备同步身份，或未同步时的占位拥有者 `local`）：按拥有者、日期、阶段记录时长。
- `daily_study_records` 与 `daily_stage_study_records` 的时长列是**派生合计**：每次写入或投影后，对受影响日期重算为各拥有者之和。现有读取方不需要改动。
- 写入只更新本机拥有者行，合计由同一事务重算。
- 同步身份创建时，把 `local` 拥有者行改名为新设备标识，并入队上传。
- 身份重置（设备标识更换）后，旧拥有者行保留在本机，不再上传新增；新增写入记入新拥有者。
- 退出登录清空学习统计时，清空全部拥有者行；重新登录后由云端重新下发。
- 视频/音频的输入、输出词数与打卡字段不参与合计，保持现有行为。
- 客户端实现细化（阶段 2）：
  - 本机拥有者行的总量行阶段为空串，阶段行取 `StudyStage` 枚举名；日期与每日表的日期编码一致。只有带时长的写入才创建拥有者行（只有词数的写入不产生行，也不上传）。
  - 重算：每日行时长 = 该日总量行之和（没有拥有者行时为 0，词数与打卡保留）；阶段行只在有拥有者行时创建，已有但不再有拥有者行的阶段归零。
  - 升级迁移把现有每日与分阶段时长一次性记为 `local` 的行（只复制有时长的行，拥有者表非空时不复制），升级后合计与原值一致。
  - 当前拥有者 = 当前登录账号在本机的同步客户端标识（不受同步开关影响）；未登录或尚无同步身份时为 `local`。会话建立时与每次写入时，若当前拥有者不是 `local`，先把 `local` 的行并入（同日同阶段相加）。
  - 首次选择前因已有待传操作而更换身份时，旧身份尚未保存计划、从未上传学习时长，其行整体改名为新身份。
  - 投影跳过 `clientId` 等于本设备当前身份或 `local` 的远端行；远端行内容与本机相同则不写入，因此重复与乱序投递（旧版本由权威基线的版本守卫丢弃）都不改变合计。服务端不删除拥有者行，投影也不删除本机行。
  - 补录与会话对账：上传本设备当前身份的行中与「云端基线或未失败的同键待传操作」不一致的行；与选择策略无关。
  - 已知限制：账号切换（未主动退出就登录另一账号）时，旧账号身份下的行留在本机合计中，不上传到新账号；身份重置时旧身份尚未上传的增量只留本机，之后若云端有该行则以云端为准。

### 5.5 首次同步与升级补录

- 新实体随客户端升级进入补录流程：完整拉取后，把本机已有的可同步数据入队上传（与收藏补录相同的机制）。收藏复习：上传云端缺少或本机排序键更大的快照，以及云端缺少的评分事件；首次选择「以云端为准」时只上传云端仍存在的收藏的复习数据（其余收藏会被删除，上传必然被拒绝）。
- 会话对账：首次同步完成后每个会话执行一次，补传同步未生效期间（开关关闭、计划未纳入）产生的复习。
- 首次选择对话框不新增选项：学习进度与复习状态按 LWW 或加法合并，不需要用户选择合并策略。提示文案需更新为包含这些内容。

### 5.6 退出登录与账号切换

- 明确退出：清空本机学习统计（含拥有者行）、音频进度、断点、阶段完成记录、收藏复习状态。与收藏一致，不生成云端删除。
- 非主动失效：保留本机数据与待传队列，与现有规则一致。
- 切换账号：清理其它账号的投影，与现有规则一致。

## 6. 已知限制（有意接受）

1. **LWW 依赖设备时钟。** 快照的次序依赖各设备的时间戳。手机通常与网络时间同步，偏差可接受；复习次数优先于时间，减少对时钟的依赖。
2. **离线并发复习时，快照只保留排序键更大的一方。** 另一台设备的复习评分仍保留在 `favorite_review_event` 中，统计不丢失，但下次调度以胜出方为准。
3. **学习进度按整行 LWW。** 两台设备同时修改不同字段时，较新的一行整体生效。播放断点单独同步，减少相互覆盖。
4. **阶段完成记录与进度可能短暂不一致。** 两者分别同步，最终收敛到相同状态。

## 7. 日志

沿用 `event=` 格式，只记录类型、数量与固定说明，不记录键内容与正文。新增事件：
- `progress_projected entityType= action= count=`
- `progress_conflict entityType= currentState=`
- `progress_rejected entityType= code=`
- `progress_pending entityType= reason=audio-unavailable|favorite-unavailable count=`
- `progress_local_only entityType= reason=unsyncable|invalid`
- `progress_backfill_planned entityType= upgrade= snapshots= events=` / `progress_reconciled` / `progress_cleared`
- `entity_bootstrap count=`（计划缺少新实体，本次同步改为完整 Bootstrap）
- `study_time_recomputed entityType= days=`
- `study_time_owner_renamed from=local|renewed rows=`
- 学习时长的补录与对账使用 `progress_backfill_planned entityType= upgrade= rows=`、`progress_reconciled entityType= rows=`；退出登录清空记录 `progress_cleared entityType=study_time_day`
- `mutation_coalesced mutationId= action=`（同键未发送操作被改写）

## 8. 测试要求

- 服务端：各实体的校验、键推导、排序键与冲突规则、变更日志写入条件；纯函数单元测试覆盖全部分支。数据库层与真实后端联调需在有测试库时执行，未执行时在验收记录中注明。
- 客户端：
  - 单元测试：排序键、身份键、载荷规范化、学习时长合计。
  - 集成测试（多设备场景，沿用 `test/features/user_sync/support` 的内存服务端）：两台设备复习同一收藏并互相同步；离线冲突后恢复；学习时长跨设备合计；音频晚到时的待挂载与补投影；清空进度的删除冲突；身份重置后的时长不重复计算；退出登录后清空。
  - 特征测试：`userSync` 关闭时，学习统计与进度的本机行为与改动前一致。

## 9. 待确认（已按此默认实现）

1. 复习事件是否同步：**同步**（统计需要）。
2. 学习时长是否按阶段同步：**同步**（阶段图表需要）。
3. 清空进度是否删除云端进度：**删除**（与本机操作一致；阶段完成历史保留）。
4. 本机导入音频的进度：**不同步**。

## 10. 实现记录（客户端）

### 阶段 1：共享基础设施与收藏复习进度（2026-12-03）

- 协议：`SyncRemoteDataSource.bootstrap/pull` 新增 `entityTypes`，`SyncManager` 以已注册 Handler 声明；计划缺少实体时改为完整 Bootstrap（§2.4）。
- 共享：`domain/sync_snapshot_order.dart`（排序键、规范化 JSON、毫秒时间格式）；`domain/payload_sync_handlers.dart`（快照与追加实体的通用 Handler，后续阶段复用）。
- 收藏复习：`domain/favorite_review_sync_model.dart`（载荷、键、校验）、`data/favorite_review_sync_repository.dart`（本机映射、投影、序号重排、退出清理）、`application/favorite_review_sync.dart`（评分出站、补录与对账、Handler 接入）。出站入口是记忆调度评分事务内的 `MemoryReviewCommitListener`，不依赖调用方。
- 测试：单元（排序键、模型、本机投影、评分事务观察者、请求参数）与 11 个多设备场景（场景结束时要求没有任何同步循环失败）（`test/features/user_sync/support/favorite_review_sync_scenarios.dart`，同时接入 `integration_test/user_sync_test.dart`）。

### 阶段 2：学习时长（2026-12-03）

- 本机模型：新增拥有者行表（拥有者 × 本地日期 × 阶段，学习 / 输入 / 输出毫秒），`StudyStatisticsDao.applyDelta` 只累加当前拥有者的行，并在同一事务中重算每日与分阶段表的时长列；读取方不变。schema v74 迁移把现有时长记为 `local` 行。
- 拥有者端口：`database/daos/study_time_owner_rows.dart` 的 `StudyTimeOwnership`（写入事务内取当前拥有者、通知拥有者行变化），由 `application/study_time_sync.dart` 的 `StudyTimeSyncOutbox` 实现，经 `StudyTimeService` 传入，数据库层不依赖账号与同步状态。
- 协议：`domain/study_time_sync_model.dart`（载荷、键、严格校验、阶段白名单）；两个实体用 `PayloadSyncHandler.ownerRow` 注册，`entityTypes` 声明随之加入。
- 出站去重：`SyncRepository.enqueue(replaceUnsent: true)` 改写同键未发送的操作（§5.1）。
- 测试：DAO（特征：随机写入序列与改动前语义逐行一致、多拥有者求和、改名、幂等替换）、v73→v74 迁移、模型校验、待传改写、8 个多设备场景（`test/features/user_sync/support/study_time_sync_scenarios.dart`，同时接入 `integration_test/user_sync_test.dart`）。


### 阶段 3：共享合集与播客媒体（2026-12-03）

- 每次同步前从本机持久化进度对账，首次选择和升级时补录。显式重置把删除与本机清理放入同一事务。播放断点和学习阶段分别比较更新时间，阶段完成事件按稳定来源身份、阶段和完成时间去重。
- 音视频共用来源身份。先收到进度、后获得材料时，从同步基线恢复。退出前检查待传修改时也会对账。
