import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_responses.dart';
import 'consumption_only.dart';

class LocalEntitlementPanel extends StatefulWidget {
  const LocalEntitlementPanel({
    super.key,
    required this.session,
    required this.read,
    this.paid = false,
  });

  final FixtureSessionController session;
  final Future<AccountsResult<EntitlementResponse>> Function(String) read;
  final bool paid;

  @override
  State<LocalEntitlementPanel> createState() => _LocalEntitlementPanelState();
}

class _LocalEntitlementPanelState extends State<LocalEntitlementPanel> {
  int? _scope;
  bool _loading = false;
  AccountsResult<EntitlementResponse>? _result;
  Timer? _expiry;

  @override
  void initState() {
    super.initState();
    _scope = widget.session.accountScope;
    widget.session.addListener(_sessionChanged);
  }

  @override
  void dispose() {
    _expiry?.cancel();
    widget.session.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    final scope = widget.session.accountScope;
    setState(() {
      if (scope != _scope) {
        _expiry?.cancel();
        _scope = scope;
        _result = null;
        _loading = false;
      } else if (widget.session.accessTokenExpired) {
        _result = null;
      }
    });
  }

  Future<void> _check() async {
    final scope = _scope;
    if (_loading || scope == null) return;
    _expiry?.cancel();
    setState(() {
      _loading = true;
      _result = null;
    });
    final result = await widget.session.readWithSession(widget.read);
    if (!mounted || scope != _scope || scope != widget.session.accountScope) {
      return;
    }
    setState(() {
      _loading = false;
      _result =
          result ??
          const InvalidAccountsResponse(
            0,
            null,
            InvalidAccountsResponseKind.malformed,
          );
    });
    final remaining = widget.session.remainingAccessTime;
    if (remaining != null && remaining > Duration.zero) {
      _expiry = Timer(remaining, () => setState(() => _result = null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session.presentation;
    final canCheck = widget.session.accountScope != null;
    final result = widget.session.accessTokenExpired ? null : _result;
    final message = !canCheck
        ? switch (session.status) {
            FixtureSessionStatus.revoked ||
            FixtureSessionStatus.reauthenticationRequired ||
            FixtureSessionStatus.expired =>
              'Authentication rejected or session ended. Sign in to check access.',
            _ => 'Sign in with an approved synthetic account to check access.',
          }
        : _loading
        ? 'Checking course entitlement.'
        : switch (result) {
            AccountsSuccess<EntitlementResponse>(data: final data)
                when data.entitled =>
              'Course access confirmed.',
            AccountsSuccess<EntitlementResponse>(data: final data)
                when data.reason == 'ENROLLMENT_REQUIRED' =>
              'Enrolment required (ENROLLMENT_REQUIRED).',
            AccountsSuccess<EntitlementResponse>() =>
              'Course access was not confirmed.',
            AccountsResult(status: HttpStatus.unauthorized) =>
              'Authentication was rejected. Sign in again to check access.',
            AccountsResult(status: HttpStatus.notFound) =>
              'Course entitlement resource is unavailable (HTTP 404).',
            AccountsResult(status: HttpStatus.serviceUnavailable) =>
              'Entitlement service is unavailable (HTTP 503).',
            null => 'Course entitlement has not been checked for this session.',
            _ => 'Course entitlement could not be verified.',
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Course entitlement',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Semantics(liveRegion: true, child: Text(message)),
        if (widget.paid &&
            result is AccountsSuccess<EntitlementResponse> &&
            result.data.reason == 'ENROLLMENT_REQUIRED')
          const Text(websitePurchaseInformation),
        if (canCheck)
          OutlinedButton(
            onPressed: _loading ? null : _check,
            child: const Text('Check course entitlement'),
          ),
        const Text('Protected learning is unavailable in this mode.'),
      ],
    );
  }
}
