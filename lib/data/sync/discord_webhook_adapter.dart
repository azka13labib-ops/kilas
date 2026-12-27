import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../models/clip_item.dart';
import 'sync_repository.dart';

/// Uploads `.m4a` clips to a user-provided Discord Webhook URL as multipart/form-data.
/// The webhook URL is never printed to logs.
class DiscordWebhookSyncAdapter implements SyncRepository {
  final String webhookUrl;
  final http.Client? _client;

  DiscordWebhookSyncAdapter({
    required this.webhookUrl,
    http.Client? client,
  }) : _client = client;

  bool get _isValidUrl {
    final uri = Uri.tryParse(webhookUrl);
    if (uri == null) return false;
    return uri.isScheme('https') && uri.host.isNotEmpty;
  }

  @override
  Future<SyncResult> uploadClip(ClipItem clip, File audioFile) async {
    if (!_isValidUrl) {
      return const SyncResult.fail('URL webhook tidak valid.');
    }
    if (!await audioFile.exists()) {
      return const SyncResult.fail('File audio tidak ditemukan.');
    }

    final uri = Uri.parse(webhookUrl);
    final dt = clip.createdDateTime;
    final dateStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${clip.formattedTime}';
    final summary = '${clip.title} | $dateStr | ${clip.formattedDuration} | ${clip.formattedSize}';

    const maxAttempts = 2;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final request = http.MultipartRequest('POST', uri)
          ..fields['content'] = summary
          ..files.add(
            await http.MultipartFile.fromPath(
              'files[0]',
              audioFile.path,
              filename: '${clip.id}.m4a',
            ),
          );

        final streamed = _client != null
            ? await _client.send(request).timeout(const Duration(seconds: 45))
            : await request.send().timeout(const Duration(seconds: 45));
        final response = await http.Response.fromStream(streamed);

        if (response.statusCode == 200 || response.statusCode == 204) {
          String? remoteId;
          String? remoteUrl;
          if (response.body.isNotEmpty) {
            try {
              final body = jsonDecode(response.body) as Map<String, dynamic>;
              remoteId = body['id'] as String?;
              final attachments = body['attachments'];
              if (attachments is List && attachments.isNotEmpty) {
                final first = attachments.first;
                if (first is Map<String, dynamic>) {
                  remoteUrl = first['url'] as String?;
                }
              }
            } catch (_) {}
          }
          return SyncResult.ok(remoteId: remoteId, remoteUrl: remoteUrl);
        }

        if (response.statusCode == 429 && attempt + 1 < maxAttempts) {
          final retryAfter = _parseRetryAfterMs(response);
          await Future<void>.delayed(Duration(milliseconds: retryAfter));
          continue;
        }

        if (response.statusCode == 429) {
          return const SyncResult.fail('Batas kirim Discord (429). Coba lagi nanti.', shouldRetry: true);
        }

        return SyncResult.fail(
          'Gagal upload (HTTP ${response.statusCode}).',
          shouldRetry: response.statusCode >= 500,
        );
      } on SocketException {
        return const SyncResult.fail('Tidak ada koneksi internet.', shouldRetry: true);
      } on TimeoutException {
        return const SyncResult.fail('Koneksi ke Discord timeout.', shouldRetry: true);
      } catch (_) {
        return const SyncResult.fail('Gagal mengirim klip ke Discord.');
      }
    }

    return const SyncResult.fail('Gagal mengirim klip.');
  }

  @override
  Future<bool> testConnection() async {
    if (!_isValidUrl) return false;
    final uri = Uri.parse(webhookUrl);
    final payload = jsonEncode(<String, String>{
      'content': 'Kilas: tes koneksi webhook berhasil.',
    });
    try {
      final client = _client ?? http.Client();
      try {
        final res = await client
            .post(
              uri,
              headers: const <String, String>{'Content-Type': 'application/json'},
              body: payload,
            )
            .timeout(const Duration(seconds: 15));
        return res.statusCode == 200 || res.statusCode == 204;
      } finally {
        if (_client == null) client.close();
      }
    } catch (_) {
      return false;
    }
  }

  int _parseRetryAfterMs(http.Response response) {
    final header = response.headers['retry-after'];
    if (header != null) {
      final parsed = double.tryParse(header);
      if (parsed != null && parsed > 0) {
        return (parsed * 1000).clamp(500, 10000).toInt();
      }
    }
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final retry = body['retry_after'];
      if (retry is num && retry > 0) {
        return (retry * 1000).clamp(500, 10000).toInt();
      }
    } catch (_) {}
    return 1500;
  }
}
