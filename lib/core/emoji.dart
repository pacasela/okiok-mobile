import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Компактный эмодзи-пикер чата (`src/components/chat/ChatEmojiPicker.tsx`).
/// 4 группы: улыбки, жесты, сердца/символы, товары.
const List<(String, String, List<String>)> chatEmojiGroups = [
  (
    'smile',
    '😀',
    [
      '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '🙂', '🙃', '😉', '😊', '😇', '🥰', '😍', '🤩',
      '😘', '😋', '😜', '🤪', '🤗', '🤔', '😐', '😑', '😴', '😮', '😢', '😭', '😡', '🥳', '😎', '🤓',
      '🤖', '💩', '👻', '💀',
    ],
  ),
  (
    'gesture',
    '👍',
    ['👍', '👎', '👌', '✌️', '🤞', '🤙', '👋', '✋', '👏', '🙌', '🤝', '🙏', '💪', '👀', '🤳', '🫶'],
  ),
  (
    'heart',
    '❤️',
    [
      '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '💔', '💕', '💖', '💘', '💯', '🔥', '✨', '⭐',
      '🎉', '🎁', '🏆', '✅', '❌', '⚠️', '❓', '❗',
    ],
  ),
  (
    'things',
    '🛍️',
    [
      '🛍️', '🛒', '💳', '💵', '💰', '📦', '🚚', '🏪', '🏠', '🔑', '🔧', '💡', '📱', '💻', '🎧', '📷',
      '👕', '👟', '👜', '💄', '💍', '🧸', '🌸', '🌹', '☕', '🍕', '🎂', '🚗',
    ],
  ),
];

/// Вставка эмодзи в позицию курсора, не отправляя сообщение.
void insertEmojiAtCursor(TextEditingController ctrl, String emoji) {
  final selection = ctrl.selection;
  final base = selection.isValid ? selection : TextSelection.collapsed(offset: ctrl.text.length);
  final next = ctrl.text.replaceRange(base.start, base.end, emoji);
  ctrl.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: (base.start + emoji.length).clamp(0, next.length)),
  );
}

class ChatEmojiPicker extends StatefulWidget {
  const ChatEmojiPicker({super.key, required this.onPick, required this.onClose});

  final ValueChanged<String> onPick;
  final VoidCallback onClose;

  @override
  State<ChatEmojiPicker> createState() => _ChatEmojiPickerState();
}

class _ChatEmojiPickerState extends State<ChatEmojiPicker> {
  int _group = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final current = chatEmojiGroups[_group];
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (var i = 0; i < chatEmojiGroups.length; i++)
                InkWell(
                  onTap: () => setState(() => _group = i),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    margin: const EdgeInsets.all(3),
                    width: 34,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _group == i ? c.low : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(chatEmojiGroups[i].$2, style: const TextStyle(fontSize: 15)),
                  ),
                ),
              const Spacer(),
              IconButton(
                onPressed: widget.onClose,
                icon: Icon(Icons.close_rounded, size: 16, color: c.muted),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          SizedBox(
            height: 146,
            child: GridView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8, mainAxisExtent: 34),
              itemCount: current.$3.length,
              itemBuilder: (context, i) => InkWell(
                onTap: () => widget.onPick(current.$3[i]),
                borderRadius: BorderRadius.circular(8),
                child: Center(child: Text(current.$3[i], style: const TextStyle(fontSize: 20))),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
