/// Proposals from external assistants (build 385): an agent never writes a
/// task, it leaves a proposal that the user approves or rejects in «Da
/// approvare». See docs/architecture/AGENT_PROPOSALS.md.
library;

/// Archived on 21 December 2026 at the user's request: code and tests stay,
/// nothing is built into the screens and nothing is read from the server.
/// `--dart-define=AGENT_PROPOSALS=true` brings it back; the steps are in the
/// document above.
const bool agentProposalsEnabled = bool.fromEnvironment('AGENT_PROPOSALS');

/// `tasks.external_source` of a task created by approving a proposal:
/// `agent:<name of the token>`. `external_id` holds the proposal id.
const agentSourcePrefix = 'agent:';

String agentSource(String agentLabel) => '$agentSourcePrefix$agentLabel';

/// The assistant that proposed a task, or null for a task the user wrote
/// (or imported from Todoist).
String? agentOriginLabel(String? externalSource) {
  if (externalSource == null || !externalSource.startsWith(agentSourcePrefix)) {
    return null;
  }
  final label = externalSource.substring(agentSourcePrefix.length).trim();
  return label.isEmpty ? null : label;
}

enum AgentProposalKind {
  create('task.create', 'Nuova attività'),
  update('task.update', 'Modifica'),
  complete('task.complete', 'Completa'),
  reopen('task.reopen', 'Riapri'),
  delete('task.delete', 'Sposta nel cestino'),
  restore('task.restore', 'Ripristina dal cestino');

  const AgentProposalKind(this.wire, this.label);
  final String wire;
  final String label;

  static AgentProposalKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// The only fields an agent may propose, as the server checks them.
const agentProposalFields = {
  'title',
  'notes',
  'show_date',
  'priority',
  'project_id',
  'section_id',
};

final class AgentProposal {
  const AgentProposal({
    required this.id,
    required this.agentLabel,
    required this.kind,
    required this.taskId,
    required this.fields,
    required this.createdAt,
    this.reason,
  });

  final String id;
  final String agentLabel;
  final AgentProposalKind kind;

  /// The task changed, or for [AgentProposalKind.create] the id the new
  /// task takes: approving twice never creates two tasks.
  final String taskId;
  final Map<String, Object?> fields;
  final String? reason;
  final DateTime createdAt;

  bool has(String field) => fields.containsKey(field);
  String? text(String field) => fields[field] as String?;
  int? get priority => (fields['priority'] as num?)?.toInt();

  /// A row of `agent_proposals`, or null when it is not one this version
  /// understands (an unknown kind or field is never applied).
  static AgentProposal? fromRow(Map<String, dynamic> row) {
    final kind = AgentProposalKind.fromWire(row['kind']);
    final id = row['id'];
    final taskId = row['task_id'];
    final label = row['agent_label'];
    final fields = row['fields'];
    if (kind == null ||
        id is! String ||
        taskId is! String ||
        label is! String ||
        fields is! Map) {
      return null;
    }
    if (fields.keys.any((key) => !agentProposalFields.contains(key))) {
      return null;
    }
    final title = fields['title'];
    if (title != null && (title is! String || title.trim().isEmpty)) {
      return null;
    }
    final date = fields['show_date'];
    if (date != null &&
        (date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date))) {
      return null;
    }
    final priority = fields['priority'];
    if (priority != null &&
        (priority is! num || priority < 1 || priority > 4)) {
      return null;
    }
    if (kind == AgentProposalKind.create && title == null) return null;
    final reason = row['reason'];
    return AgentProposal(
      id: id,
      agentLabel: label,
      kind: kind,
      taskId: taskId,
      fields: Map<String, Object?>.from(fields),
      reason: reason is String && reason.trim().isNotEmpty
          ? reason.trim()
          : null,
      createdAt:
          DateTime.tryParse(row['created_at'] as String? ?? '')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}
