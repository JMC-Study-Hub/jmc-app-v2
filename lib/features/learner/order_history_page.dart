// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_session/fixture_session_controller.dart';
import '../student_resources/resource_page.dart';

enum OrderHistoryPresentation {
  populated,
  empty,
  unavailable;

  static OrderHistoryPresentation fromEnvironment() {
    const selection = String.fromEnvironment('ORDER_HISTORY_FIXTURE_SCENARIO');
    return values.where((fixture) => fixture.name == selection).firstOrNull ??
        populated;
  }
}

enum _OrderStatus {
  confirmed('Confirmed'),
  pending('Pending'),
  failed('Failed'),
  refunded('Refunded');

  const _OrderStatus(this.label);

  final String label;
}

typedef _OrderFixture = ({
  String reference,
  String course,
  String date,
  _OrderStatus status,
});

// The order samples belong to the demo account. No commerce data is loaded.
const _ordersByAccount = <int, List<_OrderFixture>>{
  101: [
    (
      reference: 'Sample order 104',
      course: 'Study Planning Fundamentals',
      date: '7 December 2026',
      status: _OrderStatus.confirmed,
    ),
    (
      reference: 'Sample order 103',
      course: 'Working with Number Patterns',
      date: '6 December 2026',
      status: _OrderStatus.pending,
    ),
    (
      reference: 'Sample order 102',
      course: 'Reading Charts and Tables',
      date: '5 December 2026',
      status: _OrderStatus.failed,
    ),
    (
      reference: 'Sample order 101',
      course: 'Introduction to Revision',
      date: '4 December 2026',
      status: _OrderStatus.refunded,
    ),
  ],
};

class OrderHistoryPage extends StatelessWidget {
  const OrderHistoryPage({
    super.key,
    required this.session,
    required this.accountScope,
    required this.presentation,
  });

  final FixtureSessionController session;
  final int accountScope;
  final OrderHistoryPresentation presentation;

  @override
  Widget build(BuildContext context) => _OrderSessionPage(
    title: 'Order History',
    session: session,
    accountScope: accountScope,
    buildContent: (context, accountId) {
      final orders = presentation == OrderHistoryPresentation.populated
          ? _ordersByAccount[accountId] ?? const <_OrderFixture>[]
          : const <_OrderFixture>[];
      return [
        const Text('Sample order history'),
        if (presentation == OrderHistoryPresentation.unavailable)
          const Text('Order history is unavailable in this fixture.')
        else if (orders.isEmpty)
          const Text('No orders in this fixture.')
        else
          for (final order in orders)
            Card(
              child: ListTile(
                title: Text(order.course),
                subtitle: Text(
                  '${order.reference}\n${order.date} · ${order.status.label}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => _OrderDetailsPage(
                      session: session,
                      accountScope: accountScope,
                      order: order,
                    ),
                  ),
                ),
              ),
            ),
      ];
    },
  );
}

class _OrderDetailsPage extends StatelessWidget {
  const _OrderDetailsPage({
    required this.session,
    required this.accountScope,
    required this.order,
  });

  final FixtureSessionController session;
  final int accountScope;
  final _OrderFixture order;

  @override
  Widget build(BuildContext context) => _OrderSessionPage(
    title: 'Order Details',
    session: session,
    accountScope: accountScope,
    buildContent: (context, accountId) => [
      Text(order.reference, style: Theme.of(context).textTheme.titleLarge),
      ListTile(title: const Text('Course'), subtitle: Text(order.course)),
      ListTile(title: const Text('Order date'), subtitle: Text(order.date)),
      ListTile(title: const Text('Status'), subtitle: Text(order.status.label)),
    ],
  );
}

class _OrderSessionPage extends StatelessWidget {
  const _OrderSessionPage({
    required this.title,
    required this.session,
    required this.accountScope,
    required this.buildContent,
  });

  final String title;
  final FixtureSessionController session;
  final int accountScope;
  final List<Widget> Function(BuildContext, int accountId) buildContent;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final state = session.presentation;
      final accountId = state.identity?.id;
      final canView =
          accountId != null &&
          session.accountScope == accountScope &&
          state.status == FixtureSessionStatus.authenticated;
      return ResourcePage(
        title: title,
        children: canView
            ? buildContent(context, accountId)
            : const [Text('Sign in again to view sample orders.')],
      );
    },
  );
}
