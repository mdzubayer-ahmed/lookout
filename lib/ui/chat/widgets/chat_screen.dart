import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/intent_parser.dart';
import '../../../domain/models/watch_card.dart';
import '../../../routing/routes.dart';
import '../../core/theme/tokens.dart';
import '../../new_watch/new_watch_copy.dart';
import '../chat_copy.dart';
import '../view_models/chat_view_model.dart';

/// Ask Lookout `/watches/ask`: a chat that drafts watch cards on this phone
/// and answers questions about the user's own watches.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  static const inputKey = Key('chat-input');
  static const sendKey = Key('chat-send');
  static const useFormKey = Key('chat-use-form');
  static Key nextKey(int i) => Key('chat-next-$i');

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    ref.read(chatViewModelProvider.notifier).send(text);
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatViewModelProvider);
    final vm = ref.read(chatViewModelProvider.notifier);
    ref.listen(chatViewModelProvider, (a, b) {
      if (a?.messages.length != b.messages.length || a?.working != b.working) {
        _toBottom();
      }
    });
    final messages = state.messages;

    return Scaffold(
      appBar: AppBar(
        title: const Text(ChatCopy.title),
        actions: [
          TextButton(
            key: ChatScreen.useFormKey,
            onPressed: () => context.push(Routes.newWatch),
            child: const Text(ChatCopy.useForm),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(LookoutSpacing.lg),
                    itemCount: messages.length + (state.working ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == messages.length) {
                        return const _Bubble(
                          mine: false,
                          child: Text(ChatCopy.working),
                        );
                      }
                      return switch (messages[i]) {
                        UserMessage(:final text) => _Bubble(
                          mine: true,
                          child: Text(text),
                        ),
                        LookoutMessage(:final text) => _Bubble(
                          mine: false,
                          child: Text(text),
                        ),
                        final CardMessage m => _CardBubble(
                          message: m,
                          nextKey: ChatScreen.nextKey(i),
                          onNext: () {
                            if (vm.next(m) != null) {
                              context.push(Routes.confirmValue);
                            }
                          },
                        ),
                      };
                    },
                  ),
                ),
                _InputBar(
                  controller: _input,
                  enabled: !state.working,
                  onSend: _send,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.child});

  final bool mine;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: Container(
          margin: const EdgeInsets.only(bottom: LookoutSpacing.sm),
          padding: const EdgeInsets.symmetric(
            horizontal: LookoutSpacing.md,
            vertical: LookoutSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: mine
                ? scheme.primaryContainer
                : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: mine ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _CardBubble extends StatelessWidget {
  const _CardBubble({
    required this.message,
    required this.nextKey,
    required this.onNext,
  });

  final CardMessage message;
  final Key nextKey;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = message.card;
    final e = message.errors;
    String? err(CardField f) {
      final x = e[f];
      return x == null ? null : NewWatchCopy.errorText(x, f);
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.85,
        ),
        child: Card(
          margin: const EdgeInsets.only(bottom: LookoutSpacing.sm),
          child: Padding(
            padding: const EdgeInsets.all(LookoutSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ChatCopy.cardTitle, style: theme.textTheme.labelLarge),
                const SizedBox(height: LookoutSpacing.xs),
                Text(
                  card.isBlank(CardField.title)
                      ? NewWatchCopy.fillThisIn
                      : card.title!.trim(),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: LookoutSpacing.sm),
                _Row(
                  NewWatchCopy.rowType,
                  card.type == null ? null : NewWatchCopy.typeName(card.type!),
                  err(CardField.type),
                ),
                _Row(
                  NewWatchCopy.rowSource,
                  NewWatchCopy.sourceText(card),
                  err(CardField.link),
                ),
                _Row(
                  NewWatchCopy.rowAlert,
                  NewWatchCopy.alertText(card),
                  err(CardField.conditionKind) ?? err(CardField.threshold),
                ),
                const _Row(
                  NewWatchCopy.rowChecks,
                  NewWatchCopy.checksValue,
                  null,
                ),
                const SizedBox(height: LookoutSpacing.sm),
                FilledButton(
                  key: nextKey,
                  onPressed: message.valid ? onNext : null,
                  child: const Text(ChatCopy.next),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, this.error);

  final String label;
  final String? value;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: LookoutSpacing.xs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            TextSpan(text: value ?? NewWatchCopy.fillThisIn),
            if (error != null && error != NewWatchCopy.fillThisIn)
              TextSpan(
                text: '\n$error',
                style: TextStyle(color: scheme.error),
              ),
          ],
        ),
        style: theme.textTheme.bodyMedium,
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.enabled,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        LookoutSpacing.md,
        LookoutSpacing.xs,
        LookoutSpacing.xs,
        LookoutSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: ChatScreen.inputKey,
              controller: controller,
              minLines: 1,
              maxLines: 4,
              maxLength: IntentParser.maxLength,
              textInputAction: TextInputAction.send,
              onSubmitted: enabled ? (_) => onSend() : null,
              decoration: const InputDecoration(
                hintText: ChatCopy.hint,
                counterText: '',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          IconButton(
            key: ChatScreen.sendKey,
            tooltip: ChatCopy.send,
            onPressed: enabled ? onSend : null,
            icon: const Icon(Icons.send),
          ),
        ],
      ),
    );
  }
}
