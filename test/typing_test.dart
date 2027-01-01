import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:okiok_mobile/data/models.dart';
import 'package:okiok_mobile/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AppState: typing по WS — только чужой и активный диалог, гаснет через 4 с', () {
    fakeAsync((async) {
      final state = AppState();
      addTearDown(state.dispose);
      state.user = User.fromJson({'id': 'me', 'name': 'Я'});
      state.token = 't';
      state.setActiveConversation('conv-1');

      state.debugHandleWsMessage(jsonEncode({
        'type': 'typing',
        'conversationId': 'conv-1',
        'userId': 'other',
      }));
      expect(state.isTyping('conv-1'), isTrue);

      // Своё событие не должно ничего менять (индикатор уже горит).
      state.debugHandleWsMessage(jsonEncode({
        'type': 'typing',
        'conversationId': 'conv-1',
        'userId': 'me',
      }));
      expect(state.isTyping('conv-1'), isTrue);

      // Событие из неактивного диалога игнорируется.
      state.debugHandleWsMessage(jsonEncode({
        'type': 'typing',
        'conversationId': 'conv-2',
        'userId': 'other',
      }));
      expect(state.isTyping('conv-2'), isFalse);

      // Через 4 секунды без новых событий индикатор гаснет.
      async.elapse(const Duration(seconds: 4));
      expect(state.isTyping('conv-1'), isFalse);

      // Смена активного диалога сразу сбрасывает индикатор.
      state.debugHandleWsMessage(jsonEncode({
        'type': 'typing',
        'conversationId': 'conv-1',
        'userId': 'other',
      }));
      expect(state.isTyping('conv-1'), isTrue);
      state.setActiveConversation('conv-2');
      expect(state.isTyping('conv-1'), isFalse);

      // Новое событие продлевает индикатор.
      state.setActiveConversation('conv-1');
      state.debugHandleWsMessage(jsonEncode({
        'type': 'typing',
        'conversationId': 'conv-1',
        'userId': 'other',
      }));
      async.elapse(const Duration(seconds: 3));
      state.debugHandleWsMessage(jsonEncode({
        'type': 'typing',
        'conversationId': 'conv-1',
        'userId': 'other',
      }));
      async.elapse(const Duration(seconds: 3));
      expect(state.isTyping('conv-1'), isTrue);
      async.elapse(const Duration(seconds: 2));
      expect(state.isTyping('conv-1'), isFalse);
    });
  });

  test('AppState: событие своего userId не включает индикатор', () {
    final state = AppState();
    addTearDown(state.dispose);
    state.user = User.fromJson({'id': 'me', 'name': 'Я'});
    state.setActiveConversation('conv-1');
    state.debugHandleWsMessage(jsonEncode({
      'type': 'typing',
      'conversationId': 'conv-1',
      'userId': 'me',
    }));
    expect(state.isTyping('conv-1'), isFalse);
  });
}
