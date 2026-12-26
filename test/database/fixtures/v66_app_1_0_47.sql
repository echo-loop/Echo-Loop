CREATE TABLE "audio_items" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "audio_path" TEXT NULL, "transcript_path" TEXT NULL, "added_date" INTEGER NOT NULL, "total_duration" INTEGER NOT NULL DEFAULT 0, "sentence_count" INTEGER NOT NULL DEFAULT 0, "word_count" INTEGER NOT NULL DEFAULT 0, "is_pinned" INTEGER NOT NULL DEFAULT 0 CHECK ("is_pinned" IN (0, 1)), "transcript_source" INTEGER NULL, "audio_sha256" TEXT NULL, "original_audio_sha256" TEXT NULL, "transcript_language" TEXT NULL, "audio_content_status" INTEGER NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "word_timestamps_json" TEXT NULL, "transcript_srt" TEXT NULL, "sync_status" INTEGER NOT NULL DEFAULT 0, "remote_audio_id" TEXT NULL, "original_date" INTEGER NULL, "community_unavailable_at" INTEGER NULL, "difficulty" TEXT NULL, "description" TEXT NULL, "import_source_type" TEXT NULL, "import_source_url" TEXT NULL, "podcast_episode_guid" TEXT NULL, "podcast_enclosure_url" TEXT NULL, "podcast_enclosure_type" TEXT NULL, "podcast_image_url" TEXT NULL, "podcast_link" TEXT NULL, "podcast_transcript_url" TEXT NULL, "podcast_transcript_format" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "collections" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "created_date" INTEGER NOT NULL, "is_pinned" INTEGER NOT NULL DEFAULT 0 CHECK ("is_pinned" IN (0, 1)), "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "sync_status" INTEGER NOT NULL DEFAULT 0, "source" TEXT NOT NULL DEFAULT 'local', "remote_id" TEXT NULL, "cover_url" TEXT NULL, "cover_url_china" TEXT NULL, "description" TEXT NULL, "author_nickname" TEXT NULL, "published_at" INTEGER NULL, "deprecated_at" INTEGER NULL, "podcast_input_url" TEXT NULL, "podcast_feed_url" TEXT NULL, "podcast_meta_json" TEXT NULL, "podcast_last_refreshed_at" INTEGER NULL, "podcast_last_refresh_error" TEXT NULL, PRIMARY KEY ("id"));
CREATE TABLE "collection_audio_items" ("collection_id" TEXT NOT NULL REFERENCES collections (id) ON DELETE CASCADE, "audio_item_id" TEXT NOT NULL REFERENCES audio_items (id) ON DELETE CASCADE, "sort_order" INTEGER NOT NULL DEFAULT 0, "added_at" INTEGER NOT NULL, PRIMARY KEY ("collection_id", "audio_item_id"));
CREATE TABLE "bookmarks" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "memory_subject_id" TEXT NULL, "audio_item_id" TEXT NOT NULL REFERENCES audio_items (id) ON DELETE CASCADE, "sentence_index" INTEGER NOT NULL, "sentence_text" TEXT NOT NULL, "start_time" REAL NOT NULL, "end_time" REAL NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "sync_status" INTEGER NOT NULL DEFAULT 0, UNIQUE ("audio_item_id", "sentence_index"));
CREATE TABLE "playback_states" ("audio_item_id" TEXT NOT NULL REFERENCES audio_items (id) ON DELETE CASCADE, "position_ms" INTEGER NOT NULL, "playlist_mode" INTEGER NOT NULL DEFAULT 0, "saved_at" INTEGER NOT NULL, PRIMARY KEY ("audio_item_id"));
CREATE TABLE "learning_progresses" ("audio_item_id" TEXT NOT NULL REFERENCES audio_items (id) ON DELETE CASCADE, "current_stage" TEXT NOT NULL DEFAULT 'firstLearn', "current_sub_stage" TEXT NOT NULL DEFAULT 'blindListen', "difficulty" INTEGER NOT NULL DEFAULT 1, "first_learn_completed_at" INTEGER NULL, "last_stage_completed_at" INTEGER NULL, "current_stage_started_at" INTEGER NULL, "total_study_duration_ms" INTEGER NOT NULL DEFAULT 0, "blind_listen_pass_count" INTEGER NOT NULL DEFAULT 0, "intensive_listen_sentence_index" INTEGER NULL, "intensive_listen_difficult_count" INTEGER NULL, "intensive_listen_pass_count" INTEGER NULL, "shadowing_pass_count" INTEGER NULL, "shadowing_sentence_index" INTEGER NULL, "difficult_practice_sentence_index" INTEGER NULL, "retell_sentence_index" INTEGER NULL, "retell_pass_count" INTEGER NULL, "blind_listen_sentence_index" INTEGER NULL, "free_play_blind_listen_sentence_index" INTEGER NULL, "free_play_intensive_listen_sentence_index" INTEGER NULL, "free_play_shadowing_sentence_index" INTEGER NULL, "free_play_difficult_practice_sentence_index" INTEGER NULL, "free_play_retell_sentence_index" INTEGER NULL, "new_learning_breakpoint_saved_at" INTEGER NULL, "free_play_breakpoint_saved_at" INTEGER NULL, "updated_at" INTEGER NOT NULL, "skipped_sub_stages" TEXT NOT NULL DEFAULT '', "is_paused" INTEGER NOT NULL DEFAULT 0 CHECK ("is_paused" IN (0, 1)), "manual_unlock_at" INTEGER NULL, "plan_versions_json" TEXT NOT NULL DEFAULT '{}', PRIMARY KEY ("audio_item_id"));
CREATE TABLE "stage_completions" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "audio_item_id" TEXT NOT NULL REFERENCES audio_items (id) ON DELETE CASCADE, "stage" TEXT NOT NULL, "sub_stage" TEXT NOT NULL, "completed_at" INTEGER NOT NULL, "duration_ms" INTEGER NOT NULL DEFAULT 0);
CREATE TABLE "tags" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "color" INTEGER NOT NULL, "created_date" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "sync_status" INTEGER NOT NULL DEFAULT 0, PRIMARY KEY ("id"));
CREATE TABLE "audio_item_tags" ("tag_id" TEXT NOT NULL REFERENCES tags (id) ON DELETE CASCADE, "audio_item_id" TEXT NOT NULL REFERENCES audio_items (id) ON DELETE CASCADE, "added_at" INTEGER NOT NULL, PRIMARY KEY ("tag_id", "audio_item_id"));
CREATE TABLE "sentence_ai_cache" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "text_hash" TEXT NOT NULL, "type" TEXT NOT NULL, "result" TEXT NOT NULL, "created_at" INTEGER NOT NULL, "last_accessed_at" INTEGER NOT NULL, UNIQUE ("text_hash", "type"));
CREATE TABLE "saved_words" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "word" TEXT NOT NULL UNIQUE, "memory_subject_id" TEXT NULL, "audio_item_id" TEXT NULL REFERENCES audio_items (id) ON DELETE SET NULL, "sentence_index" INTEGER NULL, "sentence_text" TEXT NULL, "sentence_start_ms" INTEGER NULL, "sentence_end_ms" INTEGER NULL, "practice_count" INTEGER NOT NULL DEFAULT 0, "total_study_ms" INTEGER NOT NULL DEFAULT 0, "viewed_back" INTEGER NOT NULL DEFAULT 0 CHECK ("viewed_back" IN (0, 1)), "last_practiced_at" INTEGER NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "sync_status" INTEGER NOT NULL DEFAULT 0);
CREATE TABLE "saved_sense_groups" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "phrase_text" TEXT NOT NULL UNIQUE, "memory_subject_id" TEXT NULL, "display_text" TEXT NOT NULL, "audio_item_id" TEXT NULL REFERENCES audio_items (id) ON DELETE SET NULL, "sentence_index" INTEGER NULL, "sentence_text" TEXT NULL, "sentence_start_ms" INTEGER NULL, "sentence_end_ms" INTEGER NULL, "group_start_ms" INTEGER NULL, "group_end_ms" INTEGER NULL, "practice_count" INTEGER NOT NULL DEFAULT 0, "total_study_ms" INTEGER NOT NULL DEFAULT 0, "viewed_back" INTEGER NOT NULL DEFAULT 0 CHECK ("viewed_back" IN (0, 1)), "last_practiced_at" INTEGER NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "deleted_at" INTEGER NULL, "sync_status" INTEGER NOT NULL DEFAULT 0);
CREATE TABLE "learned_word_forms" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "word_form" TEXT NOT NULL UNIQUE, "first_learned_at" INTEGER NOT NULL);
CREATE TABLE "daily_study_records" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "date" INTEGER NOT NULL UNIQUE, "study_time_seconds" INTEGER NOT NULL DEFAULT 0, "study_time_milliseconds" INTEGER NOT NULL DEFAULT 0, "input_words" INTEGER NOT NULL DEFAULT 0, "output_words" INTEGER NOT NULL DEFAULT 0, "input_time_seconds" INTEGER NOT NULL DEFAULT 0, "input_time_milliseconds" INTEGER NOT NULL DEFAULT 0, "output_time_seconds" INTEGER NOT NULL DEFAULT 0, "output_time_milliseconds" INTEGER NOT NULL DEFAULT 0, "checked_in_goal_minutes" INTEGER NULL);
CREATE TABLE "daily_stage_study_records" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "date" INTEGER NOT NULL, "stage" INTEGER NOT NULL, "study_time_seconds" INTEGER NOT NULL DEFAULT 0, "study_time_milliseconds" INTEGER NOT NULL DEFAULT 0, "input_time_seconds" INTEGER NOT NULL DEFAULT 0, "input_time_milliseconds" INTEGER NOT NULL DEFAULT 0, "output_time_seconds" INTEGER NOT NULL DEFAULT 0, "output_time_milliseconds" INTEGER NOT NULL DEFAULT 0, UNIQUE ("date", "stage"));
CREATE TABLE "tts_cache" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "cache_key" TEXT NOT NULL, "text_hash" TEXT NOT NULL, "source_text" TEXT NOT NULL, "engine" TEXT NOT NULL, "voice" TEXT NOT NULL, "language_code" TEXT NOT NULL, "speed" REAL NOT NULL, "format" TEXT NOT NULL, "file_path" TEXT NOT NULL, "file_size" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "last_accessed_at" INTEGER NOT NULL, "expires_at" INTEGER NULL, "is_pinned" INTEGER NOT NULL DEFAULT 0 CHECK ("is_pinned" IN (0, 1)), UNIQUE ("cache_key"));
CREATE TABLE "dictionary_cache" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "dict" TEXT NOT NULL, "word" TEXT NOT NULL, "data" TEXT NOT NULL, "created_at" INTEGER NOT NULL, UNIQUE ("dict", "word"));
CREATE TABLE "memory_schedules" ("id" TEXT NOT NULL, "namespace" TEXT NOT NULL, "subject_id" TEXT NOT NULL, "profile_id" TEXT NOT NULL, "profile_version" INTEGER NOT NULL, "model_id" TEXT NOT NULL, "model_state_version" INTEGER NOT NULL, "model_state_json" TEXT NOT NULL DEFAULT '{}', "phase" TEXT NOT NULL, "status" TEXT NOT NULL, "due_at" INTEGER NOT NULL, "last_reviewed_at" INTEGER NULL, "review_count" INTEGER NOT NULL DEFAULT 0, "lapse_count" INTEGER NOT NULL DEFAULT 0, "revision" INTEGER NOT NULL DEFAULT 0, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "archived_at" INTEGER NULL, PRIMARY KEY ("id"), UNIQUE ("namespace", "subject_id"), CHECK (length(trim(id)) > 0), CHECK (length(trim(namespace)) > 0), CHECK (length(trim(subject_id)) > 0), CHECK (length(trim(profile_id)) > 0), CHECK (length(trim(model_id)) > 0), CHECK (profile_version > 0), CHECK (model_state_version > 0), CHECK (phase IN ('newItem', 'learning', 'review', 'relearning')), CHECK (status IN ('active', 'archived')), CHECK ((status = 'active' AND archived_at IS NULL) OR (status = 'archived' AND archived_at IS NOT NULL)), CHECK (review_count >= 0), CHECK (lapse_count >= 0), CHECK (revision >= 0));
CREATE TABLE "memory_review_events" ("id" TEXT NOT NULL, "schedule_id" TEXT NOT NULL REFERENCES memory_schedules (id) ON DELETE CASCADE, "sequence" INTEGER NOT NULL, "operation_id" TEXT NOT NULL, "rating" TEXT NOT NULL, "is_lapse" INTEGER NOT NULL CHECK ("is_lapse" IN (0, 1)), "reviewed_at" INTEGER NOT NULL, "response_time_ms" INTEGER NULL, "profile_id" TEXT NOT NULL, "profile_version" INTEGER NOT NULL, "model_id" TEXT NOT NULL, "model_state_version" INTEGER NOT NULL, "due_before" INTEGER NOT NULL, "due_after" INTEGER NOT NULL, "schedule_revision_after" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"), UNIQUE ("schedule_id", "sequence"), UNIQUE ("schedule_id", "operation_id"), CHECK (length(trim(id)) > 0), CHECK (sequence > 0), CHECK (rating IN ('again', 'hard', 'good', 'easy')), CHECK (is_lapse IN (0, 1)), CHECK (profile_version > 0), CHECK (model_state_version > 0), CHECK (schedule_revision_after > 0), CHECK (response_time_ms IS NULL OR response_time_ms BETWEEN 0 AND 86400000));
CREATE TABLE "memory_review_queue_entries" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, "namespace" TEXT NOT NULL, "subject_id" TEXT NOT NULL, "local_date" TEXT NOT NULL, "enqueued_at" INTEGER NOT NULL, UNIQUE ("namespace", "subject_id", "local_date"));
CREATE INDEX idx_bookmarks_audio
      ON bookmarks(audio_item_id)
      WHERE deleted_at IS NULL
    ;
CREATE INDEX idx_collection_audio_reverse
      ON collection_audio_items(audio_item_id)
    ;
CREATE INDEX idx_audio_active
      ON audio_items(added_date DESC)
      WHERE deleted_at IS NULL
    ;
CREATE INDEX idx_collections_created
      ON collections(created_date DESC)
      WHERE deleted_at IS NULL
    ;
CREATE INDEX idx_audio_sync
      ON audio_items(sync_status)
      WHERE sync_status != 0
    ;
CREATE INDEX idx_audio_item_tags_reverse
      ON audio_item_tags(audio_item_id)
    ;
CREATE INDEX idx_saved_words_active
      ON saved_words(created_at DESC)
      WHERE deleted_at IS NULL
    ;
CREATE INDEX idx_learned_word_forms_first_learned_at
      ON learned_word_forms(first_learned_at DESC)
    ;
CREATE UNIQUE INDEX idx_tts_cache_key
      ON tts_cache(cache_key)
    ;
CREATE INDEX idx_tts_cache_lru
      ON tts_cache(last_accessed_at)
      WHERE is_pinned = 0
    ;
CREATE UNIQUE INDEX idx_collections_remote_id_community
      ON collections(remote_id)
      WHERE source = 'community'
        AND remote_id IS NOT NULL
        AND deleted_at IS NULL
    ;
CREATE UNIQUE INDEX idx_audio_items_remote_audio_id
      ON audio_items(remote_audio_id)
      WHERE remote_audio_id IS NOT NULL
        AND deleted_at IS NULL
    ;
CREATE INDEX idx_memory_schedules_active_namespace_due
      ON memory_schedules(namespace, due_at, id)
      WHERE status = 'active'
    ;
CREATE INDEX idx_memory_schedules_active_due
      ON memory_schedules(due_at, id)
      WHERE status = 'active'
    ;
CREATE INDEX idx_memory_schedules_active_phase_due
      ON memory_schedules(phase, due_at, id)
      WHERE status = 'active'
    ;
CREATE INDEX idx_memory_schedules_profile
      ON memory_schedules(profile_id, profile_version)
    ;
CREATE INDEX idx_memory_review_events_schedule_reviewed
      ON memory_review_events(schedule_id, reviewed_at, sequence)
    ;
CREATE INDEX idx_bookmarks_active_memory_subject
      ON bookmarks(memory_subject_id)
      WHERE deleted_at IS NULL AND memory_subject_id IS NOT NULL
    ;
CREATE INDEX idx_saved_words_active_memory_subject
      ON saved_words(memory_subject_id)
      WHERE deleted_at IS NULL AND memory_subject_id IS NOT NULL
    ;
CREATE INDEX idx_saved_sense_groups_active_memory_subject
      ON saved_sense_groups(memory_subject_id)
      WHERE deleted_at IS NULL AND memory_subject_id IS NOT NULL
    ;