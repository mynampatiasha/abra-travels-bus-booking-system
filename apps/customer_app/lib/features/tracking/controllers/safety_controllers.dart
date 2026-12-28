import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tracking_models.dart';
import '../repositories/tracking_repositories.dart';

/// The emergency contacts of the customer.
final emergencyContactsProvider =
    AsyncNotifierProvider.autoDispose<
      EmergencyContactsController,
      List<EmergencyContact>
    >(EmergencyContactsController.new);

class EmergencyContactsController
    extends AsyncNotifier<List<EmergencyContact>> {
  @override
  Future<List<EmergencyContact>> build() =>
      ref.read(safetyRepositoryProvider).contacts();

  Future<void> add({
    required String name,
    required String phone,
    required String relation,
  }) async {
    final created = await ref
        .read(safetyRepositoryProvider)
        .addContact(name: name, phone: phone, relation: relation);
    state = AsyncData<List<EmergencyContact>>(<EmergencyContact>[
      ...?state.value,
      created,
    ]);
  }

  Future<void> remove(String id) async {
    await ref.read(safetyRepositoryProvider).deleteContact(id);
    state = AsyncData<List<EmergencyContact>>(
      state.value?.where((c) => c.id != id).toList() ?? [],
    );
  }
}

/// How often an open sharing screen checks whether family opened the link.
const sharePollEvery = Duration(seconds: 15);

/// The sharing of a trip: the link, who has it, and starting and stopping.
final shareStateProvider = AsyncNotifierProvider.autoDispose
    .family<ShareController, ShareState, String>(ShareController.new);

class ShareController extends AsyncNotifier<ShareState> {
  ShareController(this.bookingId);

  final String bookingId;

  @override
  Future<ShareState> build() {
    final timer = Timer.periodic(sharePollEvery, (_) => _check());
    ref.onDispose(timer.cancel);
    return ref.read(sharingRepositoryProvider).state(bookingId);
  }

  /// Quietly reads the share again. A failed check keeps what is shown, and an
  /// answer that arrives after a start or stop is dropped.
  Future<void> _check() async {
    final before = state;
    if (before.isLoading || !(before.value?.isActive ?? false)) return;
    try {
      final next = await ref.read(sharingRepositoryProvider).state(bookingId);
      if (ref.mounted && identical(state, before)) {
        state = AsyncData<ShareState>(next);
      }
    } on Object {
      // The next check tries again
    }
  }

  Future<void> start({String? recipientName, String? recipientPhone}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(sharingRepositoryProvider).start(
        bookingId,
        recipientName: recipientName,
        recipientPhone: recipientPhone,
      ),
    );
  }

  Future<void> stop() async {
    state = AsyncData<ShareState>(
      await ref.read(sharingRepositoryProvider).stop(bookingId),
    );
  }
}
