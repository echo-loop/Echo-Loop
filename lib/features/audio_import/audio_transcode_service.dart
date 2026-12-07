import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

import '../../services/app_logger.dart';

/// 用户音频统一转码服务。
///
/// 使用与 `~/bin/convert-to-m4a` 默认分支一致的参数：AAC 64k、单声道、
/// 44.1kHz，去掉 metadata 和 chapters。仅做「源 → 指定输出」的纯转码，不负责
/// 删除源文件或落盘命名（由上层 [AudioFinalizationService] 编排），转码失败时
/// 删除半成品输出、保持源文件不动。
class AudioTranscodeService {
  static const _logTag = 'AudioTranscode';

  /// 把 [source] 转码为 m4a 写入 [output]。
  ///
  /// 成功返回 `true`；失败（ffmpeg 非零返回、抛异常或输出缺失）删除半成品
  /// [output]、返回 `false`，**不删除/不改动 [source]**。
  Future<bool> transcodeToFile({
    required File source,
    required File output,
  }) async {
    if (!await source.exists()) {
      AppLogger.log(_logTag, 'skip: source missing path=${source.path}');
      return false;
    }
    await output.parent.create(recursive: true);

    try {
      // 全局选项（-nostdin/-y/-loglevel）必须在 -i 之前；放到 output 之后部分
      // ffmpeg 版本会解析不到或当成下一个 output 的选项，行为不可靠。
      final session = await FFmpegKit.executeWithArguments([
        '-nostdin',
        '-y',
        '-loglevel',
        'error',
        '-i',
        source.path,
        '-map',
        '0:a:0',
        '-map_metadata',
        '-1',
        '-map_chapters',
        '-1',
        '-c:a',
        'aac',
        '-b:a',
        '64k',
        '-ac',
        '1',
        '-ar',
        '44100',
        output.path,
      ]);
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode) || !await output.exists()) {
        final logs = await session.getOutput();
        AppLogger.log(
          _logTag,
          'failed: returnCode=$returnCode source=${p.basename(source.path)} output=${p.basename(output.path)} logs=${logs ?? ''}',
        );
        await _deleteIfExists(output);
        return false;
      }
      return true;
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'exception: source=${p.basename(source.path)} error=$error stack=$stackTrace',
      );
      await _deleteIfExists(output);
      return false;
    }
  }

  /// 把 [source] 压缩为云端转录上传用的低码率 m4a。
  ///
  /// 该临时产物只用于降低上传带宽和服务端存储，不替换用户的原始音频，也不复用
  /// 转录成功后的 44.1kHz 本地转码参数。输出为 16kHz、48kbps、单声道 AAC。
  Future<bool> transcodeForTranscriptionUpload({
    required File source,
    required File output,
  }) async {
    if (!await source.exists()) {
      AppLogger.log(_logTag, 'skip transcription upload: source missing');
      return false;
    }
    await output.parent.create(recursive: true);

    try {
      final session = await FFmpegKit.executeWithArguments([
        '-nostdin',
        '-y',
        '-loglevel',
        'error',
        '-i',
        source.path,
        '-map',
        '0:a:0',
        '-map_metadata',
        '-1',
        '-map_chapters',
        '-1',
        '-c:a',
        'aac',
        '-b:a',
        '48k',
        '-ac',
        '1',
        '-ar',
        '16000',
        output.path,
      ]);
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode) || !await output.exists()) {
        final logs = await session.getOutput();
        AppLogger.log(
          _logTag,
          'transcription upload compression failed: returnCode=$returnCode '
          'source=${p.basename(source.path)} logs=${logs ?? ''}',
        );
        await _deleteIfExists(output);
        return false;
      }
      return true;
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'transcription upload compression exception: '
        'source=${p.basename(source.path)} error=$error stack=$stackTrace',
      );
      await _deleteIfExists(output);
      return false;
    }
  }

  /// 把短时语音压缩为复述 AI 评估的临时上传文件。
  ///
  /// 评估端硬限制为 2 MiB。手动复述最长可达 5 分钟，故使用 16kHz、单声道、
  /// 24kbps AAC；该文件只供一次性云端转录，调用方负责在请求结束后删除。
  Future<bool> transcodeForReviewEvaluation({
    required File source,
    required File output,
  }) async {
    if (!await source.exists()) {
      AppLogger.log(_logTag, 'skip retell review: source missing');
      return false;
    }
    await output.parent.create(recursive: true);

    try {
      final session = await FFmpegKit.executeWithArguments([
        '-nostdin',
        '-y',
        '-loglevel',
        'error',
        '-i',
        source.path,
        '-map',
        '0:a:0',
        '-map_metadata',
        '-1',
        '-map_chapters',
        '-1',
        '-c:a',
        'aac',
        '-b:a',
        '24k',
        '-ac',
        '1',
        '-ar',
        '16000',
        output.path,
      ]);
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode) || !await output.exists()) {
        final logs = await session.getOutput();
        AppLogger.log(
          _logTag,
          'retell review compression failed: returnCode=$returnCode '
          'source=${p.basename(source.path)} logs=${logs ?? ''}',
        );
        await _deleteIfExists(output);
        return false;
      }
      return true;
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'retell review compression exception: '
        'source=${p.basename(source.path)} error=$error stack=$stackTrace',
      );
      await _deleteIfExists(output);
      return false;
    }
  }

  Future<void> _deleteIfExists(File file) async {
    if (!await file.exists()) return;
    try {
      await file.delete();
    } catch (_) {}
  }
}
