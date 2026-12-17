import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/wnt_colors.dart';
import '../../../shared/widgets/async_state_view.dart';
import '../../auth/application/auth_controller.dart';
import '../application/driver_providers.dart';
import '../domain/driver_product_classification.dart';
import 'driver_service_screen.dart';
import 'driver_navigation_screen.dart';
import 'driver_manual_wz_screen.dart';

class DriverRouteScreen extends ConsumerStatefulWidget {
  const DriverRouteScreen({super.key});

  @override
  ConsumerState<DriverRouteScreen> createState() => _DriverRouteScreenState();
}

class _DriverRouteScreenState extends ConsumerState<DriverRouteScreen>
    with WidgetsBindingObserver {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) ref.invalidate(driverRouteProvider);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(driverRouteProvider);
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider).session!;
    final route = ref.watch(driverRouteProvider);
    return route.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => AsyncErrorView(
        error: error,
        onRetry: () => ref.invalidate(driverRouteProvider),
      ),
      data: (data) {
        final offline = data['_offline'] == true;
        final pendingOperations = _int(data['_pending_operations']);
        final syncError = data['_sync_error']?.toString();
        final documents =
            [..._list(data['documents']), ..._list(data['client_visits'])]
              ..sort((left, right) {
                final leftSequence =
                    (left['route_sequence'] as num?)?.toInt() ?? 999999;
                final rightSequence =
                    (right['route_sequence'] as num?)?.toInt() ?? 999999;
                return leftSequence.compareTo(rightSequence);
              });
        final products = _list(data['products']);
        final routes = _list(data['routes']);
        final selected = _map(data['selected_route']);
        final statistics = _map(data['statistics']);
        final navigationStops = _routeDestinations(documents);
        return RefreshIndicator(
          onRefresh: () async => ref.refresh(driverRouteProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Trasa', style: Theme.of(context).textTheme.headlineSmall),
              if (offline || pendingOperations > 0) ...[
                const SizedBox(height: 10),
                Material(
                  color: offline
                      ? const Color(0xfffff3cd)
                      : WntColors.successSoft,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          offline ? Icons.cloud_off : Icons.cloud_upload,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            offline
                                ? 'Tryb offline. Operacje oczekujące: $pendingOperations'
                                : 'Operacje oczekujące na synchronizację: $pendingOperations',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Synchronizuj',
                          onPressed: () async {
                            await ref
                                .read(driverRepositoryProvider)
                                .retryBlocked(session.user.id);
                            ref.invalidate(driverRouteProvider);
                          },
                          icon: const Icon(Icons.sync),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (syncError != null && syncError.isNotEmpty) ...[
                const SizedBox(height: 8),
                Material(
                  color: const Color(0xffffe8e8),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Nie udało się zsynchronizować: $syncError',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
              if (routes.length > 1) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _int(selected?['id']),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Wybierz trasę'),
                  items: routes
                      .map(
                        (item) => DropdownMenuItem(
                          value: _int(item['id']),
                          child: Text(
                            '${item['scheduled_date']} — ${item['name']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    ref.read(selectedDriverRouteIdProvider.notifier).state =
                        value;
                  },
                ),
              ],
              const SizedBox(height: 4),
              Text(
                selected == null
                    ? 'Brak przypisanej trasy'
                    : '${selected['name']} · ${documents.length} punktów',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: WntColors.muted),
              ),
              if (selected != null) ...[
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outline),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Obsłużeni klienci: ${_int(statistics?['served_clients'])}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          '${_int(statistics?['route_points']) + _int(statistics?['client_visits'])} pkt',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: navigationStops.isEmpty
                          ? null
                          : () async {
                              final routeId = _int(selected?['id']);
                              if (routeId > 0) {
                                final session = ref
                                    .read(authControllerProvider)
                                    .session!;
                                await ref
                                    .read(driverRepositoryProvider)
                                    .startRoute(
                                      session.token,
                                      routeId,
                                      userId: session.user.id,
                                    );
                                if (!context.mounted) return;
                              }
                              final activeCount = documents
                                  .where((document) => !_isServed(document))
                                  .length;
                              final missing =
                                  activeCount - navigationStops.length;
                              if (missing > 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '$missing punkt(y) pominięto: brak poprawnych współrzędnych GPS.',
                                    ),
                                    backgroundColor: WntColors.error,
                                  ),
                                );
                              }
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => DriverNavigationScreen(
                                    destinations: navigationStops,
                                    title:
                                        selected?['name']?.toString() ??
                                        'Trasa',
                                  ),
                                ),
                              );
                            },
                      icon: const Icon(Icons.navigation_outlined),
                      label: const Text('Nawiguj trasę'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DriverManualWzScreen(),
                        ),
                      );
                      ref.invalidate(driverRouteProvider);
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Ręczne WZ'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (documents.isEmpty)
                const EmptyState(
                  icon: Icons.route_outlined,
                  title: 'Brak punktów na dzisiaj',
                  message:
                      'Po przypisaniu trasy przez administratora pojawi się ona tutaj.',
                )
              else
                for (var index = 0; index < documents.length; index++) ...[
                  if (documents[index]['is_client_visit'] == true)
                    _ClientVisitCard(
                      index: index + 1,
                      visit: documents[index],
                      isNext:
                          '${data['next_document_id']}' ==
                          '${documents[index]['id']}',
                      canConfirmToday: _isToday(documents[index]['planned_at']),
                      onRefresh: () => ref.invalidate(driverRouteProvider),
                    )
                  else
                    _StopCard(
                      index: index + 1,
                      document: documents[index],
                      products: products,
                      isNext:
                          '${data['next_document_id']}' ==
                          '${documents[index]['id']}',
                      isSkipped:
                          !_isServed(documents[index]) &&
                          documents
                              .skip(index + 1)
                              .any(
                                (document) => document['status'] == 'completed',
                              ),
                      canServeToday: _isToday(documents[index]['planned_at']),
                      onRefresh: () => ref.invalidate(driverRouteProvider),
                    ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        );
      },
    );
  }
}

class _ClientVisitCard extends ConsumerStatefulWidget {
  const _ClientVisitCard({
    required this.index,
    required this.visit,
    required this.isNext,
    required this.canConfirmToday,
    required this.onRefresh,
  });

  final int index;
  final Map<String, dynamic> visit;
  final bool isNext;
  final bool canConfirmToday;
  final VoidCallback onRefresh;

  @override
  ConsumerState<_ClientVisitCard> createState() => _ClientVisitCardState();
}

class _ClientVisitCardState extends ConsumerState<_ClientVisitCard> {
  bool _busy = false;

  Future<void> _confirmVisit() async {
    final notes = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Potwierdź wizytę'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Potwierdzenie zapisze dokładną datę, godzinę i kierowcę. Nie powstanie WZ ani PZ.',
            ),
            const SizedBox(height: 14),
            TextField(
              controller: notes,
              minLines: 2,
              maxLines: 4,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'Notatka po wizycie (opcjonalnie)',
                hintText: 'Np. oferta przekazana, klient przeszkolony',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Potwierdzam wizytę'),
          ),
        ],
      ),
    );
    final completionNotes = notes.text.trim();
    notes.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final session = ref.read(authControllerProvider).session!;
      final message = await ref
          .read(driverRepositoryProvider)
          .completeClientVisit(
            token: session.token,
            userId: session.user.id,
            visitId: _int(widget.visit['client_visit_id']),
            completionNotes: completionNotes,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      widget.onRefresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = _map(widget.visit['client']) ?? const {};
    final location = _map(widget.visit['location']);
    final completed = widget.visit['status'] == 'completed';
    final clientName = client['name']?.toString() ?? 'Klient';
    final locationName = location?['name']?.toString().trim() ?? '';
    final address = location?['address']?.toString().trim().isNotEmpty == true
        ? location!['address'].toString()
        : widget.visit['delivery_address']?.toString() ?? '';
    final phone = location?['phone']?.toString().trim().isNotEmpty == true
        ? location!['phone'].toString()
        : client['phone']?.toString() ?? '';
    final purpose =
        widget.visit['visit_type_label']?.toString() ?? 'Wizyta u klienta';
    final notes = widget.visit['notes']?.toString().trim() ?? '';
    final completionNotes =
        widget.visit['completion_notes']?.toString().trim() ?? '';
    final destination = _documentDestination(widget.visit);

    return Card(
      color: completed
          ? WntColors.successSoft
          : widget.isNext
          ? const Color(0xFFF3E8FF)
          : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: completed ? WntColors.success : const Color(0xFF9333EA),
          width: widget.isNext ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: const Color(0xFF7E22CE),
                  foregroundColor: Colors.white,
                  child: Text('${widget.index}'),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.handshake_outlined,
                            size: 19,
                            color: Color(0xFF7E22CE),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'WIZYTA U KLIENTA',
                            style: TextStyle(
                              color: Color(0xFF7E22CE),
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        locationName.isEmpty
                            ? clientName
                            : '$clientName - $locationName',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (address.isNotEmpty)
                        Text(
                          address,
                          style: const TextStyle(color: WntColors.muted),
                        ),
                    ],
                  ),
                ),
                if (completed)
                  const Icon(Icons.check_circle, color: WntColors.success),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF5FF),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    purpose,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(notes),
                  ],
                ],
              ),
            ),
            if (completed) ...[
              const SizedBox(height: 10),
              Text(
                'Potwierdzono: ${widget.visit['confirmed_at'] ?? ''}',
                style: const TextStyle(
                  color: WntColors.success,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (completionNotes.isNotEmpty) Text(completionNotes),
            ] else ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          _busy ||
                              !widget.canConfirmToday ||
                              _int(widget.visit['client_visit_id']) < 1
                          ? null
                          : _confirmVisit,
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Potwierdzam wizytę'),
                    ),
                  ),
                  if (phone.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Zadzwoń',
                      onPressed: () async {
                        final normalized = phone.replaceAll(
                          RegExp(r'[^0-9+]'),
                          '',
                        );
                        if (normalized.isNotEmpty) {
                          await launchUrl(Uri(scheme: 'tel', path: normalized));
                        }
                      },
                      icon: const Icon(Icons.phone_outlined),
                    ),
                  ],
                  if (destination != null) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Nawiguj',
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => DriverNavigationScreen(
                              destinations: [destination],
                              title: destination.title,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.navigation_outlined),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StopCard extends ConsumerStatefulWidget {
  const _StopCard({
    required this.index,
    required this.document,
    required this.products,
    required this.isNext,
    required this.isSkipped,
    required this.canServeToday,
    required this.onRefresh,
  });

  final int index;
  final Map<String, dynamic> document;
  final List<Map<String, dynamic>> products;
  final bool isNext;
  final bool isSkipped;
  final bool canServeToday;
  final VoidCallback onRefresh;

  @override
  ConsumerState<_StopCard> createState() => _StopCardState();
}

class _StopCardState extends ConsumerState<_StopCard> {
  bool _busy = false;

  Future<void> _completeFreeService(Map<String, dynamic> service) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Potwierdź wykonanie serwisu'),
        content: Text(service['description']?.toString() ?? 'Bezpłatny serwis'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Wykonano'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final session = ref.read(authControllerProvider).session!;
      final message = await ref
          .read(driverRepositoryProvider)
          .completeFreeService(
            token: session.token,
            serviceRequestId: _int(service['id']),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      widget.onRefresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _missed() async {
    setState(() => _busy = true);
    try {
      final session = ref.read(authControllerProvider).session!;
      final message = await ref
          .read(driverRepositoryProvider)
          .markMissed(
            session.token,
            _int(widget.document['id']),
            userId: session.user.id,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      widget.onRefresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = _map(widget.document['client']) ?? const {};
    final location = _map(widget.document['location']);
    final sanitization = _map(widget.document['sanitization']);
    final sanitizationOverdue =
        sanitization?['is_overdue'] == true ||
        sanitization?['status']?.toString() == 'overdue';
    final sanitizationOnRequest = sanitization?['is_on_request'] == true;
    final sanitizationCount = _int(sanitization?['dispenser_count']);
    final sanitizationDate = '${sanitization?['scheduled_date'] ?? ''}'.trim();
    final temporaryDispenserQuantity = _int(
      _map(
        widget.document['temporary_dispenser_return'],
      )?['outstanding_quantity'],
    );
    final freeServices = _list(widget.document['free_service_requests']);
    final freeServiceOnly = widget.document['free_service_only'] == true;
    final freeServiceOnlyCompleted =
        widget.document['free_service_only_completed'] == true;
    final hasPendingFreeService =
        widget.document['has_pending_free_service'] == true;
    final status = widget.document['status']?.toString() ?? 'planned';
    final completed =
        (status == 'completed' && !hasPendingFreeService) ||
        freeServiceOnlyCompleted;
    final missed =
        status == 'missed_closed' ||
        (widget.document['notes']?.toString().contains('Nie zastano') ?? false);
    final locationName = location?['name']?.toString();
    final address = location?['address']?.toString().trim().isNotEmpty == true
        ? location!['address'].toString()
        : widget.document['delivery_address']?.toString() ?? '';
    final phone = location?['phone']?.toString().trim().isNotEmpty == true
        ? location!['phone'].toString()
        : client['phone']?.toString() ?? '';
    final callAndAsk =
        widget.document['call_and_ask'] == true ||
        widget.document['call_and_ask'] == 1;
    final driverNote = widget.document['driver_note']?.toString().trim() ?? '';
    final name = client['name']?.toString() ?? 'Klient';
    final title = locationName?.isNotEmpty == true
        ? '$name - $locationName'
        : name;
    final navigationDestination = _documentDestination(widget.document);
    final itemsToIssue = _list(widget.document['items']).where((item) {
      final quantity = _int(item['quantity']);
      return quantity > 0 && !isDriverReturnItem(item);
    }).toList();
    final packagesToIssue = _list(
      widget.document['packages'],
    ).where((item) => _int(item['quantity']) > 0).toList();
    final background = completed
        ? WntColors.successSoft
        : missed || temporaryDispenserQuantity > 0
        ? WntColors.errorSoft
        : widget.isSkipped
        ? WntColors.errorSoft
        : widget.isNext
        ? WntColors.brandSoft
        : Colors.white;
    final border = completed
        ? WntColors.success
        : missed || temporaryDispenserQuantity > 0
        ? WntColors.error
        : widget.isSkipped
        ? WntColors.error
        : widget.isNext
        ? WntColors.brand
        : WntColors.line;

    return Card(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: border,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${widget.index}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (address.isNotEmpty)
                        Text(
                          address,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: WntColors.muted),
                        ),
                      const SizedBox(height: 5),
                      Text(
                        widget.isSkipped && !missed
                            ? 'Pominięty — wymaga obsługi'
                            : completed
                            ? 'Obsłużony'
                            : _statusLabel(status, missed),
                        style: TextStyle(
                          color: border,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (temporaryDispenserQuantity > 0) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: WntColors.errorSoft,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: WntColors.error),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.assignment_return_outlined,
                      color: WntColors.error,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Dystrybutor do zwrotu: $temporaryDispenserQuantity szt.',
                        style: const TextStyle(
                          color: WntColors.error,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (sanitization != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: sanitizationOverdue
                      ? WntColors.errorSoft
                      : WntColors.warningSoft,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: sanitizationOverdue
                        ? WntColors.error
                        : WntColors.warning,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.cleaning_services_outlined,
                      color: sanitizationOverdue
                          ? WntColors.error
                          : WntColors.warning,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sanitizationOnRequest
                                ? 'Sanityzacja na żądanie'
                                : sanitizationOverdue
                                ? 'Zaległa sanityzacja'
                                : 'Sanityzacja do wykonania',
                            style: TextStyle(
                              color: sanitizationOverdue
                                  ? WntColors.error
                                  : WntColors.warning,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$sanitizationCount ${sanitizationCount == 1 ? 'element' : 'elementów'}'
                            '${sanitizationDate.isEmpty ? '' : ' · termin $sanitizationDate'}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            for (final service in freeServices) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final serviceCompleted =
                      service['status']?.toString() == 'completed';
                  final notes = service['admin_notes']?.toString().trim() ?? '';
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: serviceCompleted
                          ? WntColors.successSoft
                          : WntColors.brandSoft,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: serviceCompleted
                            ? WntColors.success
                            : WntColors.brand,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          serviceCompleted
                              ? Icons.check_circle_outline
                              : Icons.build_outlined,
                          color: serviceCompleted
                              ? WntColors.success
                              : WntColors.brand,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                serviceCompleted
                                    ? 'Bezpłatny serwis wykonany'
                                    : 'Bezpłatny serwis do wykonania',
                                style: TextStyle(
                                  color: serviceCompleted
                                      ? WntColors.success
                                      : WntColors.brand,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                service['description']?.toString() ??
                                    'Serwis urządzenia',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (notes.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(notes),
                              ],
                              if (!serviceCompleted) ...[
                                const SizedBox(height: 8),
                                FilledButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _completeFreeService(service),
                                  icon: const Icon(Icons.check),
                                  label: const Text('Oznacz jako wykonany'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            if (packagesToIssue.isNotEmpty || itemsToIssue.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: WntColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Do wydania',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    for (final package in packagesToIssue)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${package['name'] ?? 'Pakiet'} x ${_int(package['quantity'])}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            for (final component in _list(
                              package['components'],
                            ))
                              Text(
                                '  ${component['name'] ?? 'Produkt'}: ${_int(component['selected_quantity'] ?? component['quantity'])} szt.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    for (final item in itemsToIssue)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item['product_name']?.toString() ?? 'Produkt',
                              ),
                            ),
                            Text(
                              '${_int(item['quantity'])} szt.',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (callAndAsk) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7E6),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.phone_in_talk_outlined,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Text(
                        'Zadzwoń i zapytaj, czy klient potrzebuje wody',
                        style: TextStyle(
                          color: Color(0xFF92400E),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (phone.isNotEmpty)
                      IconButton(
                        tooltip: 'Zadzwoń',
                        color: const Color(0xFFB45309),
                        onPressed: () async {
                          final normalized = phone.replaceAll(
                            RegExp(r'[^0-9+]'),
                            '',
                          );
                          if (normalized.isNotEmpty) {
                            await launchUrl(
                              Uri(scheme: 'tel', path: normalized),
                            );
                          }
                        },
                        icon: const Icon(Icons.call),
                      ),
                  ],
                ),
              ),
            ],
            if (driverNote.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF3B82F6)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, color: Color(0xFF1D4ED8)),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Uwaga dla kierowcy',
                            style: TextStyle(
                              color: Color(0xFF1E3A8A),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            driverNote,
                            style: const TextStyle(color: Color(0xFF1E3A8A)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (completed && !freeServiceOnly) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DriverServiceScreen(
                          document: widget.document,
                          products: widget.products,
                        ),
                      ),
                    );
                    widget.onRefresh();
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edytuj WZ'),
                ),
              ),
            ] else if (!freeServiceOnly && status != 'completed') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy || !widget.canServeToday
                          ? null
                          : () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => DriverServiceScreen(
                                    document: widget.document,
                                    products: widget.products,
                                  ),
                                ),
                              );
                              if (!context.mounted) return;
                              widget.onRefresh();
                            },
                      icon: const Icon(Icons.inventory_2_outlined),
                      label: const Text('Obsłuż klienta'),
                    ),
                  ),
                  if (phone.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Zadzwoń',
                      onPressed: () async {
                        final normalized = phone.replaceAll(
                          RegExp(r'[^0-9+]'),
                          '',
                        );
                        if (normalized.isEmpty) return;
                        await launchUrl(Uri(scheme: 'tel', path: normalized));
                      },
                      icon: const Icon(Icons.phone_outlined),
                    ),
                  ],
                  if (navigationDestination != null) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Nawiguj do klienta',
                      onPressed: _busy
                          ? null
                          : () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => DriverNavigationScreen(
                                    destinations: [navigationDestination],
                                    title: navigationDestination.title,
                                  ),
                                ),
                              );
                              if (mounted) widget.onRefresh();
                            },
                      icon: const Icon(Icons.navigation_outlined),
                    ),
                  ],
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: 'Nie zastano klienta',
                    onPressed: _busy ? null : _missed,
                    icon: const Icon(Icons.person_off_outlined),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

bool _isToday(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return false;
  final now = DateTime.now();
  return date.year == now.year &&
      date.month == now.month &&
      date.day == now.day;
}

List<DriverNavigationDestination> _routeDestinations(
  List<Map<String, dynamic>> documents,
) => documents
    .where(
      (document) =>
          !_isServed(document) && document['status'] != 'missed_closed',
    )
    .map((document) {
      final client = _map(document['client']) ?? const <String, dynamic>{};
      final location = _map(document['location']);
      final latitude = double.tryParse(
        '${location?['latitude'] ?? client['latitude'] ?? ''}',
      );
      final longitude = double.tryParse(
        '${location?['longitude'] ?? client['longitude'] ?? ''}',
      );
      if (!_validCoordinates(latitude, longitude)) return null;
      return DriverNavigationDestination(
        latitude: latitude!,
        longitude: longitude!,
        title: '${client['name'] ?? 'Punkt trasy'}',
      );
    })
    .whereType<DriverNavigationDestination>()
    .toList();

DriverNavigationDestination? _documentDestination(
  Map<String, dynamic> document,
) {
  final client = _map(document['client']) ?? const <String, dynamic>{};
  final location = _map(document['location']);
  final latitude = double.tryParse(
    '${location?['latitude'] ?? client['latitude'] ?? ''}',
  );
  final longitude = double.tryParse(
    '${location?['longitude'] ?? client['longitude'] ?? ''}',
  );
  if (!_validCoordinates(latitude, longitude)) return null;
  final clientName = client['name']?.toString() ?? 'Punkt trasy';
  final locationName = location?['name']?.toString().trim() ?? '';
  return DriverNavigationDestination(
    latitude: latitude!,
    longitude: longitude!,
    title: locationName.isEmpty ? clientName : '$clientName - $locationName',
  );
}

bool _validCoordinates(double? latitude, double? longitude) =>
    latitude != null &&
    longitude != null &&
    latitude.isFinite &&
    longitude.isFinite &&
    latitude >= -90 &&
    latitude <= 90 &&
    longitude >= -180 &&
    longitude <= 180 &&
    !(latitude == 0 && longitude == 0);

bool _isServed(Map<String, dynamic> document) =>
    (document['status'] == 'completed' &&
        document['has_pending_free_service'] != true) ||
    document['free_service_only_completed'] == true ||
    (document['completed_at']?.toString().trim().isNotEmpty ?? false);

String _statusLabel(String status, bool missed) {
  if (missed && status != 'completed') {
    return 'Nie zastano';
  }
  return switch (status) {
    'completed' => 'Obsłużony',
    'planned' => 'Do obsługi',
    'in_progress' => 'W obsłudze',
    _ => 'Do obsługi',
  };
}

List<Map<String, dynamic>> _list(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList()
    : const [];
Map<String, dynamic>? _map(dynamic value) =>
    value is Map ? value.cast<String, dynamic>() : null;
int _int(dynamic value) => int.tryParse('$value') ?? 0;
