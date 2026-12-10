import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/services/customer_support_chat.dart';

class _Transport implements SupportTransport {
  final events = StreamController<dynamic>.broadcast();
  final sent = <Map<String, dynamic>>[];
  bool closedSession = false;
  @override
  Stream<dynamic> get stream => events.stream;
  @override
  Future<void> get ready async {}
  @override
  Future<void> close() async {}
  @override
  void send(String raw) {
    final message = Map<String, dynamic>.from(jsonDecode(raw));
    sent.add(message);
    if (message['action'] == 'chat_customer_connect') {
      events.add(
        jsonEncode(
          closedSession
              ? {'type': 'error', 'code': 'SESSION_CLOSED'}
              : {'type': 'chat_session_created', 'sessionId': message['sessionId']},
        ),
      );
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Transport socket;
  late Map<String, String> store;
  CustomerSupportChat create() => CustomerSupportChat(
    orderId: '',
    identity: () async =>
        const SupportIdentity('customer-sub', 'token', 'غيث', ''),
    transport: (_, __) => socket,
    readSession: (key) async => store[key],
    saveSession: (key, value) async => store[key] = value,
    timeout: const Duration(milliseconds: 100),
  );

  setUp(() {
    socket = _Transport();
    store = {};
  });

  test('account support sends customer name and resumes the same session',
      () async {
    final first = create();
    await first.connect();
    final sessionId = first.sessionId!;
    expect(sessionId, startsWith('customer_'));
    final connect = socket.sent.first;
    expect(connect['customerName'], 'غيث');
    expect(connect.containsKey('orderId'), false);
    first.dispose();

    socket = _Transport();
    final second = create();
    await second.connect();
    expect(second.sessionId, sessionId);
    second.dispose();
  });

  test('new conversation replaces a closed general session', () async {
    final chat = create();
    await chat.connect();
    final old = chat.sessionId;
    socket.closedSession = true;
    await chat.connect();
    expect(chat.status, 'closed');
    socket.closedSession = false;
    await chat.connect(newConversation: true);
    expect(chat.connected, true);
    expect(chat.sessionId, isNot(old));
    chat.dispose();
  });
}
