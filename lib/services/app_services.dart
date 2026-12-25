import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/sync/sync_service.dart';
import '../data/task_repository.dart';
import '../domain/agent_proposal.dart' show agentProposalsEnabled;
import 'agenda_phone_sync.dart';
import 'agenda_service.dart';
import 'agenda_web_service.dart';
import 'agent_proposals.dart';
import 'ai_control.dart';
import 'ai_settings.dart';
import 'android_agenda_service.dart';
import 'auto_backup_service.dart';
import 'calendar_shortcut_service.dart';
import 'civil_day_clock.dart';
import 'cloud_backup_service.dart';
import 'dashboard_journal.dart';
import 'dashboard_sheet.dart';
import 'diagnostic_log_service.dart';
import 'email_replies.dart';
import 'email_rewriter.dart';
import 'foreground_jobs.dart';
import 'platform_runtime_native.dart'
    if (dart.library.js_interop) 'platform_runtime_web.dart';
import 'quick_add_service.dart';

/// Composition root: every service of the running app, built once from what
/// bootstrap opened (local repository, optional Supabase client and sync)
/// and handed to the widgets through `AppServicesScope`.
///
/// Widgets read services from here and own only interface state. Nothing is
/// created eagerly: each service is built at its first use, as when the
/// shell created them, so startup does no extra work.
final class AppServices {
  AppServices({
    required this.repository,
    this.enablePlatformServices = true,
    this.clock,
    SupabaseClient? syncClient,
    SyncService? syncService,
  }) {
    bindRemote(syncClient, syncService);
  }

  final TaskRepository repository;

  /// False in widget tests: no platform channels, timers or permissions.
  final bool enablePlatformServices;

  /// Wall clock for the civil day; only tests replace it.
  final DateTime Function()? clock;

  SupabaseClient? get syncClient => _syncClient;
  SupabaseClient? _syncClient;

  SyncService? get syncService => _syncService;
  SyncService? _syncService;

  /// Current civil day; only tests replace its clock.
  late final dayClock = CivilDayClock(now: clock);

  late final quickAdd = QuickAddService(repository);

  late final foregroundJobs = ForegroundJobs(
    onFailure: (job, error) => unawaited(
      DiagnosticLogService.instance.event(
        'foreground_job_failed',
        fields: {'phase': job, 'error_type': error.runtimeType.toString()},
      ),
    ),
  );

  final calendarShortcut = CalendarShortcutService();

  /// Agenda on Android (phone calendars) and on the web (the phone's mirror,
  /// read-only, when sync is configured).
  bool get agendaAvailable =>
      enablePlatformServices &&
      (isAndroidPlatform || (isWebPlatform && syncClient != null));

  late final AgendaService agendaService = isAndroidPlatform
      ? AndroidAgendaService(repository.db)
      : WebAgendaService(repository.db, syncClient!);

  /// Encrypted weekly snapshot; Android Keystore only, never on the Web.
  late final AutoBackupService? autoBackup =
      enablePlatformServices && isAndroidPlatform
      ? AutoBackupService(repository.db)
      : null;

  /// Phone side of the web Agenda (mirror upload, queued web edits); null
  /// elsewhere.
  AgendaPhoneSync? get agendaSync => _agendaSync;
  AgendaPhoneSync? _agendaSync;

  /// Daily copy in the Supabase account; Android with an account only.
  CloudBackupService? get cloudBackup => _cloudBackup;
  CloudBackupService? _cloudBackup;

  /// «Da approvare»: proposals of external assistants (build 385); null
  /// without an account, and while the feature is archived.
  AgentProposalsService? get agentProposals => _agentProposals;
  AgentProposalsService? _agentProposals;

  /// Reply drafts of tasks born from an email: read when such a task is
  /// opened, sent only from a tap. Null without an account.
  EmailReplies? get emailReplies => _emailReplies;
  EmailReplies? _emailReplies;

  /// Switch and spending of the AI functions. Null without an account.
  AiControl? get aiControl => _aiControl;
  AiControl? _aiControl;

  /// Writes in DASHBOARD AZIONI what the user tapped, now or when the network
  /// is back; Android only.
  late final DashboardJournal? dashboard =
      enablePlatformServices && isAndroidPlatform
      ? DashboardJournal(
          repository,
          DashboardSheet(
            accessToken: ({required ask}) => EmailReplies.androidAccessToken(
              ask ? 'sheets' : 'sheets-silent',
            ),
          ),
        )
      : null;

  /// Remote startup finished, failed or was retried: the services that need
  /// the account are rebuilt for the new client. The caller attaches them.
  void bindRemote(SupabaseClient? client, SyncService? service) {
    _agendaSync?.detach();
    _agentProposals?.dispose();
    _syncClient = client;
    _syncService = service;
    final remote =
        enablePlatformServices && isAndroidPlatform && client != null;
    _agendaSync = remote
        ? AgendaPhoneSync(
            service: agendaService,
            client: client,
            deviceId: repository.deviceId,
          )
        : null;
    _agentProposals =
        agentProposalsEnabled && enablePlatformServices && client != null
        ? AgentProposalsService(repository, SupabaseAgentProposalRemote(client))
        : null;
    final ai = _aiControl = enablePlatformServices && client != null
        ? SupabaseAiControl(client)
        : null;
    _emailReplies = enablePlatformServices && client != null
        ? EmailReplies(
            SupabaseEmailDraftRemote(client),
            accessToken: isAndroidPlatform
                ? EmailReplies.androidAccessToken
                : null,
            rewrite: isAndroidPlatform
                ? EmailRewriter(
                    AiClient(AiSettings(), onCost: ai?.addCost),
                  ).rewrite
                : null,
            aiEnabled: () async => (await ai?.read())?.enabled ?? true,
          )
        : null;
    _cloudBackup = remote
        ? CloudBackupService(
            repository.db,
            SupabaseCloudBackupRemote(client),
            deviceId: repository.deviceId,
          )
        : null;
  }

  /// The repository and the sync service belong to bootstrap (`AppRuntime`)
  /// and are not closed here.
  void dispose() {
    _agendaSync?.detach();
    _agentProposals?.dispose();
    if (enablePlatformServices && isAndroidPlatform) calendarShortcut.detach();
    dashboard?.dispose();
    foregroundJobs.dispose();
    dayClock.dispose();
  }
}
