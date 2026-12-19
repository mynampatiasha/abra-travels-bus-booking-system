import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';

import '../../app/providers.dart';

/// The integrations whose settings are managed here.
enum SettingsChannel {
  whatsapp('whatsapp'),
  email('email'),
  sms('sms'),
  razorpay('razorpay'),
  maps('maps'),
  push('push');

  const SettingsChannel(this.path);

  /// Path below `/settings/integrations`.
  final String path;
}

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(appDependenciesProvider).apiClient),
);

/// The settings of one integration, as the backend returns them. Secrets
/// (access token, password) are never in it, only whether they are set.
final settingsProvider = FutureProvider.autoDispose
    .family<JsonMap, SettingsChannel>(
      (ref, channel) => ref.watch(settingsRepositoryProvider).load(channel),
    );

/// The settings API (`/settings/integrations/...`). The backend decides by
/// permission who may read, change and test; only a Super Admin changes.
class SettingsRepository {
  SettingsRepository(this._client);

  final ApiClient _client;

  String _path(SettingsChannel channel, [String suffix = '']) =>
      'settings/integrations/${channel.path}$suffix';

  Future<JsonMap> load(SettingsChannel channel) async =>
      (await _client.get(_path(channel))).decodeObject((json) => json);

  /// Saves the fields in [body] and returns the settings after the change.
  Future<JsonMap> save(SettingsChannel channel, JsonMap body) async =>
      (await _client.put(
        _path(channel),
        body: _requestBody(channel, body),
      )).decodeObject((json) => json);

  /// The fields the server never returns.
  static const _secretFields = <String>{
    'keySecret',
    'webhookSecret',
    'apiKey',
    'serviceAccountJson',
  };

  /// WhatsApp and email have their own endpoints, which take the fields as
  /// they are. The others take `{enabled, values, secrets, reason}`.
  JsonMap _requestBody(SettingsChannel channel, JsonMap body) {
    if (channel == SettingsChannel.whatsapp ||
        channel == SettingsChannel.email) {
      return body;
    }
    final fields = body.entries.where(
      (entry) => entry.key != 'enabled' && entry.key != 'reason',
    );
    final values = <String, Object?>{
      for (final entry in fields)
        if (!_secretFields.contains(entry.key)) entry.key: entry.value,
    };
    final secrets = <String, Object?>{
      for (final entry in fields)
        if (_secretFields.contains(entry.key)) entry.key: entry.value,
    };
    return <String, Object?>{
      'enabled': body['enabled'],
      if (values.isNotEmpty) 'values': values,
      if (secrets.isNotEmpty) 'secrets': secrets,
      'reason': body['reason'],
    };
  }

  /// Tries the saved settings. A failed test is a normal answer
  /// (`ok: false`) with the reason in `message`.
  Future<JsonMap> test(
    SettingsChannel channel, {
    String action = '/test-connection',
    JsonMap body = const <String, Object?>{},
  }) async => (await _client.post(
    _path(channel, action),
    body: body,
  )).decodeObject((json) => json);
}
