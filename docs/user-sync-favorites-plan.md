# 收藏内容多端同步计划

> 状态：A1–A4 的客户端代码已实现并通过单元与 Drift 内存库测试；多设备集成场景、真实后端联调、出站单元测试仍待补。本文件只写客户端与协议层内容。服务端表结构、迁移与部署细节见服务端仓库 `docs/user-sync-favorites-server-plan.md`。
>
> **恢复指引**：上下文丢失后先读本文件，再读 [用户同步接入约定](./user-sync-client-contract.md) 和 [社区订阅实施计划](./user-sync-client-implementation-plan.md)，最后看 [TASKS.md](../TASKS.md) 中本计划对应的任务。

## 1. 范围

**同步**：来源可同步（社区合集的音频、带 guid 的播客单集）的收藏句子、收藏词、收藏意群，以及它们的删除状态。回收箱状态不同步。

**不同步（本批）**

- 学习进度与断点（批次 B）。
- 复习调度与练习统计（`memory_schedules` 快照、`practiceCount`、`lastPracticedAt` 等）。
- 音频文件本身，以及本地导入音频的收藏。
- 本地自建合集。

**仅本机的收藏**：来源音频没有稳定远端身份的收藏（见 §3.2），以及超出键长限制的收藏。它们保持原有行为，不入队。

## 2. 现状（已核对代码）

| 项 | 现状 |
|---|---|
| 收藏句 | `bookmarks` 表。每条有 `memorySubjectId`（UUID v4，创建时生成，恢复与字幕换算不变）、`audioItemId`、`startTime`/`endTime`、`sentenceText`、`deletedAt`（回收站）。同一句重新收藏时复用回收站里的原行。 |
| 收藏词 | `saved_words` 表。`word` 唯一。来源音频与句子为可空字段。 |
| 收藏意群 | `saved_sense_groups` 表。`phraseText` 唯一。来源与区间字段可空。 |
| 写入入口 | 生命周期入口 `FavoriteSentenceLifecycle`（`lib/providers/favorite_sentence_lifecycle_provider.dart`）与 `FavoriteVocabularyLifecycle`（`lib/providers/favorite_vocabulary_lifecycle_provider.dart`）。另有若干直接调用 DAO 的调用点，见 §6。 |
| 字幕换算 | `TranscriptChangeSync` 通过 `relinkToSentences` 等方法改写收藏的来源文字与区间。这是本机派生的展示数据，不产生同步变更。 |
| 音频身份 | 社区音频：`audio_items.remoteAudioId`。播客单集：`podcastEpisodeGuid`，加上所在播客合集的同步键（`podcastInputUrl`）。 |
| 同步核心 | `SyncEntityHandler`、`SyncRepository.enqueue`、权威记录表、首次选择与新实体补录机制均已存在（见接入约定）。 |

## 3. 设计决策

### 3.1 自然键

| 实体类型 | 自然键 | 理由 |
|---|---|---|
| `favorite_sentence` | `memorySubjectId` | 本机已有的稳定身份。不用时间区间：字幕换算会改变区间，键会漂移。 |
| `favorite_word` | `word` | 与本机唯一键一致，服务端不需要解析文本。 |
| `favorite_sense_group` | `phraseText` | 同上。 |

词和意群的 `memorySubjectId` 不上云。复习身份由每台设备在投影时各自生成，因为复习状态本批不同步。

### 3.2 音频身份与可同步判定

- 社区：`audioSource = community`，`remoteAudioId = remoteAudioId`。
- 播客：`audioSource = podcast`，`podcastKey` = 所在播客合集的同步键，`episodeGuid = podcastEpisodeGuid`。guid 缺失则仅本机。
- 网盘：`audioSource = cloud_drive`，另带 `cloudFolderKey`、`cloudFileId`、`cloudFileName?`，规则见[客户端契约](./user-sync-client-contract.md)。
- 其它音频：仅本机。

判定在出站与投影两侧使用同一个函数，不得各写一套。

### 3.3 来源上下文的隐私规则

收藏只有在来源可同步时才上传，句子、词和意群都一样。本地导入材料和无来源的收藏只留本机，词和意群也不例外。

### 3.4 音频不可用时的待挂载

云端收藏可能先于其音频到达本机（例如社区合集还未补全，或播客单集还未拉取）。处理方式：

1. 投影时若找不到对应的本机音频，只保留权威记录，不写本机收藏行。
2. 每次同步循环结束，以及合集、播客或网盘的内容补全完成后，对待挂载的权威收藏重新投影一遍，不等下一轮同步。
3. 找到音频后写入本机行。之后的修改与删除按正常路径处理。

素材条目（标题、所属合集）到达之前收藏不显示；条目到达后立即显示，不要求音频或视频文件已下载，文件在用户打开收藏时由下载门禁按需获取。

对账不推断删除：云端有效而本机没有的收藏视为尚未投影，由投影补上。云端删除只来自用户取消收藏时记录的操作（§3.5）。

### 3.5 删除语义

- 本机软删除（进入回收站）→ 入队 `delete`，`baseVersion` 为权威记录的版本。若没有权威记录（从未上传），不入队。
- 收藏的新增、编辑、取消与恢复在发生时即入队，记在本机数据的归属账号名下；同步暂停（总开关关闭或会员到期）或退出登录期间同样如此，恢复后按顺序上传。收藏不在同步计划内时不入队。
- 旧版本不记录暂停或退出登录期间的取消收藏：升级后首次建立会话时据回收站补记一次，并在首次同步计划中标记，之后不再推断。
- 回收站恢复 → 入队 `upsert`。
- 回收站永久删除 → 只清理本机，不入队。
- 云端删除 → 本机仍有效的收藏硬删除并归档调度，不进入回收箱；已在回收箱的收藏保留（本机取消收藏上传后，同一删除会随基线投影回来），直到用户清空。仅本机的有效收藏（来源音频没有同步身份，或单词从词典页收藏、没有来源）也保留：它不上传，基线里的删除属于之前的收藏。来源音频已删除的词汇仍跟随云端删除。回收箱只是本机的交互状态，不同步。服务端物理删除，不保留墓碑；本机基线保留删除记录，用于拒绝旧版本复活。

### 3.6 冲突规则

- `favorite_sentence`：`upsert` 为最后写入者胜（LWW）。键由客户端 UUID 生成，正常情况下不会冲突。
- `favorite_word` / `favorite_sense_group`：云端已存在有效记录时，`upsert` 返回 `noop`（先到先得）。与本机 `saveWord` 的「先到先得，不覆盖来源」一致。
- `delete`：`baseVersion` 与云端不一致时返回 `conflict`。本机不做额外处理，靠之后的 Pull 收敛到云端状态。

### 3.7 取消订阅与删除素材

产品决定：素材或合集被删除时，其上的收藏句、收藏词和意群随之彻底删除（不进回收站），并同步到其它设备。

- 本机发起的取消订阅（社区合集、播客）或删除素材，会删除只属于该合集的音频，来源为这些音频的收藏一起删除。删除前在同一事务内调用 `FavoriteSyncOutbox.favoritesRemovedWithAudios`，为云端已有（或有待传操作）的收藏入队 `delete`，含回收站中的收藏。日志：`favorite_audio_removal_enqueued audios= sentences= words= senseGroups= deletes=`。
- 必须在删除时入队：音频删除后，对账无法区分「本机删除了音频」和「音频尚未到达」（§3.4），只会把云端记录当作待挂载保留，重新订阅后还会复活。
- 同步暂停（总开关关闭或会员到期）时同样入队，恢复后上传；收藏不在同步计划内（收藏同步关闭）时不入队，云端收藏不变。
- 订阅的入队要排在收藏删除之后：订阅入队的本地写入回调内不能再入队，否则两者会分到同一个操作编号。
- 云端发起的取消订阅（其它设备取消后拉取到本机）只删除本机素材及其收藏，不入队；收藏的删除由发起设备上传。
- 素材仍属于其它合集、只清理下载文件或素材下架时，收藏不变。从词典页收藏、没有来源的单词不受影响。
- 旧版本删除素材后留下的收藏词和意群不追溯清理。

### 3.8 首次选择、补录与退出

- 首次选择：收藏与订阅使用同一个策略。
  - 合并：上传本机中云端没有的可同步收藏，云端的投影到本机。
  - 以云端为准：本机可同步且云端没有的收藏，软删除。仅本机的收藏不受影响。
  - 以本机为准：上传本机收藏，并删除云端有而本机没有的收藏。
- 升级补录（旧计划没有收藏实体）：只上传，不删除。
- 明确退出登录：只清除凭证，收藏与记忆调度保留在本机；同一账号再次登录后继续同步，登录其它账号前清空本机数据（见实施计划 §7）。
- 未登录时新增收藏（句子、单词、意群，含回收站恢复）先弹出登录引导，不写入本机；取消收藏不受限。
- 身份重置：释放归属（清空权威记录），保留本机收藏行，之后按首次选择重新同步。

### 3.9 字幕编辑

字幕编辑是低频操作，采用简单处理：
- 字幕替换引起的收藏重新定位（relink）只改本机，不产生同步变更。
- 服务端保留收藏创建时的区间与文字，不随字幕编辑改写。
- 句子文字随社区音频上传，播客文字暂不上传（字幕需要用户转录）。收到的收藏立即显示文字；文字为空（旧数据或播客）时，音频可用后由同步循环从本地字幕补全（`backfillTexts`），社区素材下载完成时也立即补全。本机词汇缺少文字而云端有时，投影会补上；已有文字不因两端不同而改写。音频晚到的收藏在同步循环中补投影（`reprojectPending`）。
- 音频按需补全：进入讲解页时，音频未下载则由统一入口 `MediaEnsurer.ensureOnEntry` 自动下载。社区合集下载音频/视频与字幕；播客只下载音频，字幕待后端字幕基础设施就绪后再自动获取。失败不自动重试，由占位页的重试按钮触发。
- 已知限制：在编辑过字幕的设备上新建的收藏，到其他设备上可能显示错位的句子。编辑后重新上传（恢复已删除的收藏、重新收藏）时，上传的是当前本机的区间。两种情况都接受，不增加字段或规则。

## 4. 实体协议

所有字段都是标量（字符串、数字、布尔、空值）。

**favorite_sentence**：

```
naturalKey: memorySubjectId
data: {
  memorySubjectId, audioSource, remoteAudioId?, podcastKey?, episodeGuid?,
  startMs, endMs
}
```

**favorite_word**：`naturalKey = word`，`data = { word, displayText?, audioSource, remoteAudioId?, podcastKey?, episodeGuid?, startMs?, endMs? }`。`displayText` 为用户编辑后的显示文本，从未编辑过时不带；不带时云端保留已有的编辑。

**favorite_sense_group**：`naturalKey = phraseText`，`data = { phraseText, displayText, audioSource, remoteAudioId?, podcastKey?, episodeGuid?, startMs?, endMs?, groupStartMs?, groupEndMs? }`

动作：`upsert`、`delete`。

长度限制：`naturalKey` 不超过 256 字符。超出即仅本机。

## 5. 客户端实现结构

```
lib/features/user_sync/
  domain/favorite_sync_model.dart        # 自然键、数据模型、编解码、可同步判定（纯 Dart）
  data/favorite_sync_repository.dart     # 本机查询与投影写入（同一 AppDatabase 连接，无网络）
  domain/favorite_sync_handler.dart      # 三个 SyncEntityHandler 实现
  application/user_sync_service.dart     # 注册 Handler、规划补录、待挂载重投影、退出与重置清理
lib/providers/favorite_*_lifecycle_provider.dart   # 出站入队的唯一入口
```

依赖方向与社区订阅一致：domain 不依赖 Flutter 或 Drift；Handler 只写当前事务内的业务表；网络和文件操作放在事务外。

## 6. 出站入口（必须统一）

所有会产生收藏变更的入口都要经过生命周期 provider：

- 收藏句：`save`、`remove`、`removeBookmark`、`removeBySubjectId`、`restore`、`removeAllForAudio`。
- 收藏词与意群：`saveWord`、`saveSenseGroup`、`removeWord`、`removeSenseGroup`、`restoreWord`、`restoreSenseGroup`。

实现前需要把直接调用 DAO 的调用点改为经由生命周期 provider（已知调用点：`saved_word_provider.dart`、`saved_sense_group_provider.dart`、`dictionary_panel.dart`、`selectable_sentence_text.dart`、`sentence_explanation_view.dart`、`favorites_screen.dart`、`favorite_vocabulary_review_provider.dart`、回收站弹窗）。字幕换算、批量清理等本机派生操作不入队。

入队前检查：同步会话活跃（登录、开关开启）、收藏可同步、有权威记录时才能取得 `baseVersion`。会话不活跃时，收藏照常写入本机，等首次选择或补录时再上传。

## 7. 日志

沿用 `event=` 格式，只记录类型、数量、版本和固定说明，不记录正文。事件名：

- `favorite_enqueued entityType= action=`
- `favorite_projected entityType= action=`
- `favorite_pending entityType= reason=audio-unavailable`
- `favorite_reprojected count=`
- `favorite_local_only reason=audio-source|key-length`

## 8. 开关与兼容

- 沿用远程开关 `userSync`（默认关闭）。关闭时收藏行为必须与现在完全一致，需要特征测试覆盖。
- 收藏同步会改变首次选择的提示文案。当前提示写的是「学习进度、收藏和音频文件暂不上云」，需要同步更新中英文文案。

## 9. 实现批次

| 批次 | 内容 | 验收 |
|---|---|---|
| A1 | 领域模型、自然键、编解码、可同步判定 | 单元测试覆盖键长、音频来源、上下文规则 |
| A2 | 三个 Handler、投影、待挂载与重投影 | 真实 Drift 内存库测试：投影、远端删除、待挂载、回收站恢复 |
| A3 | 生命周期出站入队，直接 DAO 调用点统一 | 每个入口的入队与不入队断言 |
| A4 | 首次选择、补录、退出、身份重置 | 多设备集成场景（沿用现有 harness） |
| A5 | 文案、日志、接入约定更新 | `flutter analyze`、相关测试通过 |

服务端的 A0（表、接口、迁移）需先于 A2 的真实联调完成。

## 10. 待确认

1. **§3.7 取消订阅是否要删除云端收藏。** 计划为否。
2. **同一句在两台设备上独立收藏。** 会产生两条不同键的记录，本批允许重复。后续需要去重规则。
3. **首次选择的提示。** 是否在对话框里说明收藏也会按所选方式合并或覆盖。计划为是。
4. **复习状态是否在下一批同步。** 不同步时，另一台设备上的收藏复习从新开始。
