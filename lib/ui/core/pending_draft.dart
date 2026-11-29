import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/watch_draft.dart';

/// The watch card waiting on Confirm value. New watch (screen 3) sets it
/// before opening `/watches/new/confirm`; Confirm value reads it.
class PendingDraft extends Notifier<WatchDraft?> {
  @override
  WatchDraft? build() => null;

  void set(WatchDraft? draft) => state = draft;
}

final pendingDraftProvider = NotifierProvider<PendingDraft, WatchDraft?>(
  PendingDraft.new,
);
