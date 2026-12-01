import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/session_service.dart';
import '../services/wallet_transfer_service.dart';
import '../widgets/wallet_transfer_gate.dart';
import 'wallet_transfer_screen.dart';

class CustomerWalletScreen extends StatefulWidget {
  const CustomerWalletScreen({super.key});

  static const endpoint = String.fromEnvironment(
    'CUSTOMER_WALLET_READ_API_URL',
  );

  @override
  State<CustomerWalletScreen> createState() => _CustomerWalletScreenState();
}

class _CustomerWalletScreenState extends State<CustomerWalletScreen> {
  late Future<void> _initial;
  late final String? _owner;
  Map<String, dynamic>? _wallet;
  final _transactions = <Map<String, dynamic>>[];
  String? _cursor;
  bool _paging = false;

  @override
  void initState() {
    super.initState();
    _owner = SessionService.instance.currentUserId;
    _initial = _load();
  }

  Future<Map<String, dynamic>> _read(String suffix, {String? cursor}) async {
    final session = SessionService.instance;
    final owner = _owner;
    final token = await session.getToken();
    if (owner == null || token == null || session.currentUserId != owner) {
      throw StateError('Wallet session unavailable');
    }
    final uri = Uri.parse(
      '${CustomerWalletScreen.endpoint}/wallet/customer/me$suffix',
    ).replace(queryParameters: cursor == null ? null : {'nextToken': cursor});
    final response = await http
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 || session.currentUserId != owner) {
      throw StateError('Wallet read unavailable');
    }
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<void> _load() async {
    final results = await Future.wait([_read(''), _read('/transactions')]);
    _wallet = results.first;
    _transactions.clear();
    _append(results.last);
  }

  void _append(Map<String, dynamic> page) {
    _transactions.addAll(
      List<Map<String, dynamic>>.from(page['transactions'] as List),
    );
    _cursor = page['nextToken'] as String?;
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (_paging || cursor == null) return;
    setState(() => _paging = true);
    try {
      final page = await _read('/transactions', cursor: cursor);
      if (mounted) setState(() => _append(page));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر تحميل بقية الحركات. أعد المحاولة.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _paging = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المحفظة')),
    body: FutureBuilder<void>(
      future: _initial,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError ||
            SessionService.instance.currentUserId != _owner) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => _initial = _load()),
              child: const Text('تعذر تحميل المحفظة. إعادة المحاولة'),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              title: const Text('الرصيد المتاح'),
              trailing: Text('${_wallet!['availableBalance']} د.ع'),
            ),
            ListTile(
              title: const Text('الرصيد المحجوز'),
              trailing: Text('${_wallet!['lockedBalance']} د.ع'),
            ),
            if (WalletTransferService.available)
              WalletTransferGate(
                scope: _owner,
                check: () async {
                  if (_owner != SessionService.instance.currentUserId)
                    return false;
                  final context = await WalletTransferService().call('context');
                  return _owner == SessionService.instance.currentUserId &&
                      context['canTransfer'] == true;
                },
                builder:
                    (enabled) =>
                        enabled
                            ? ListTile(
                              leading: const Icon(Icons.swap_horiz),
                              title: const Text('إرسال تحويل'),
                              onTap: () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder:
                                        (_) => const WalletTransferScreen(),
                                  ),
                                );
                                if (mounted) setState(() => _initial = _load());
                              },
                            )
                            : const SizedBox.shrink(),
              ),
            const Divider(),
            const ListTile(title: Text('حركات المحفظة')),
            if (_transactions.isEmpty)
              const ListTile(title: Text('لا توجد حركات بعد.')),
            for (final entry in _transactions)
              ListTile(
                title: Text(
                  entry['type'] == 'DEBIT'
                      ? 'خصم'
                      : entry['type'] == 'CREDIT'
                      ? 'إضافة'
                      : 'حركة مالية',
                ),
                subtitle: Text(entry['createdAt']?.toString() ?? ''),
                trailing: Text('${entry['amount']} د.ع'),
              ),
            if (_cursor != null)
              TextButton(
                onPressed: _paging ? null : _loadMore,
                child: const Text('عرض المزيد'),
              ),
          ],
        );
      },
    ),
  );
}
