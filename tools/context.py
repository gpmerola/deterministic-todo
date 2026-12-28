"""Read-only project map. No dependency on Flutter or network access."""
from __future__ import annotations

import argparse
from pathlib import Path
import re

from check_feature_boundaries import DIRECTIVE, resolve
from check_unused import declarations, sources

ROOT = Path(__file__).resolve().parents[1]
# Contract, entry points and matching tests. Symbols and imports come from disk.
TODO = 'TODO_PLANNING_MODEL'
SYNC = 'TODO_SYNC_AND_HISTORY'
FEATURES = {
    'today': (TODO, 'today_view|evening_routine.*|task_order|today_agenda_strip', 'task_views|evening_routine'),
    'upcoming': (TODO, 'upcoming_view|task_queries|task_order', 'task_views'),
    'task-editor': (TODO, 'task_editor.*|editor_drafts|task_planning', 'widget_editor|task_editor.*|editor_drafts|evening_routine'),
    'tasks': (TODO, 'task_repository|task_queries|task_status|task_repository_occurrences', 'database|task_views|daily_reschedule.*'),
    'projects': (TODO, 'projects_view|task_repository_projects|project_intents', 'project.*|widget_projects.*'),
    'quick-add': (TODO, 'quick_add.*|task_planning', 'quick_add.*|widget_composer'),
    'settings': ('TODO_UX_HARDENING', 'settings_.*|optional_settings|sync_account.*', 'maintenance.*|widget_trash'),
    'shell': ('STARTUP_AND_CALENDAR_LOADING', 'main|shell_.*|app_services.*|app_runtime|todo_app|bootstrap_app', 'startup.*|widget'),
    'calendar': ('AGENDA', 'agenda|agenda_view|agenda_load_controller|agenda_period', 'agenda|agenda_loading|agenda_navigation'),
    'calendar-weeks': ('AGENDA', 'agenda_weeks_view|agenda_chip|calendar_visit_group|agenda_period|agenda_page_cache|agenda_pager', 'agenda_weeks.*|agenda_page.*|calendar_visit.*'),
    'calendar-day': ('AGENDA', 'agenda_day_view|agenda_grid_parts|agenda_timeline|agenda_period', 'agenda_day.*|agenda_layout.*'),
    'calendar-events': ('AGENDA', 'agenda_event_(editor|sheet|flows)', 'agenda_creation|agenda_editing'),
    'calendar-android': ('AGENDA', 'android_agenda_service|agenda_service|agenda_phone_sync', 'agenda_loading|agenda_occurrence.*|agenda_cloud.*'),
    'calendar-web': ('AGENDA', 'agenda_web_service|agenda_requests?|agenda_mirror', 'agenda_(requests|mirror|web.*)'),
    'semble': ('SEMBLE', 'semble|semble_(availability|time|bookings|layer|conflicts)', 'semble.*|private_earnings'),
    'sync': (SYNC, 'sync_(service|machine|policy|connection|status)', 'sync_(service|machine|network.*|lifecycle)'),
    'upload': (SYNC, 'sync_upload|.*_sync_writer|sync_request_scope', 'sync_(data_loss|isolation|service)'),
    'pull': (SYNC, 'sync_pull|task_fingerprints|paged_remote|remote_batch_merge|sync_overview', 'sync_(bucket.*|overview|pull.*)'),
    'backup': ('TODO_BACKUP_AND_LIFECYCLE', '.*backup_service|backup_schedule|export_service', '.*backup_service|export_service|backup_schedule'),
    'remote': ('H96_REMOTE', 'h96_.*', 'h96.*'),
    'proposals': ('AGENT_PROPOSALS', 'agent_proposal.*', 'agent_proposal.*'),
}
BUDGETS = {'lib/main.dart': 1800, 'lib/ui/task_editor.dart': 1300,
           'lib/data/sync/sync_service.dart': 1000, 'lib/services/agenda_service.dart': 600}


def graph(lib):
    edges = {p: set() for p in lib}
    for p, text in lib.items():
        for directive in DIRECTIVE.finditer(text):
            target = resolve(p, directive[1] or directive[2])
            if target in lib:
                edges[p].add(target)
                if directive[0].strip().startswith('part '):
                    edges[target].add(p)
    return edges


def reachable(edges, files):
    seen, queue = set(), list(files)
    while queue:
        node = queue.pop()
        if node not in seen:
            seen.add(node)
            queue.extend(edges[node])
    return seen


def selected(files, pattern, suffix=''):
    return sorted(p for p in files if re.fullmatch(f'(?:{pattern}){suffix}', Path(p).stem))


def describe(path, text):
    names = dict.fromkeys(declarations(text))
    return f'{path} [{len(text.splitlines())}] {" ".join(names)}'


def render(root, feature=None, full=False, titles=False):
    lib = sources(root, 'lib')
    tests = {p: s for p, s in sources(root, 'test').items()
             if p.endswith('_test.dart') and '/generated_migrations/' not in p}
    edges = graph(lib)
    if feature:
        contract, src, test = FEATURES[feature]
        paths = selected(lib, src)
        cases = selected(tests, test, '_test')
        yield f'docs/architecture/{contract}.md'
        yield 'Sorgenti e simboli pubblici principali'
        for p in paths:
            yield describe(p, lib[p])
        yield 'Dipendenze dirette esterne alla selezione'
        for dep in sorted(set().union(*(edges[p] for p in paths)) - set(paths)):
            yield describe(dep, lib[dep])
        yield 'Test mirati'
    else:
        yield 'make context FEATURE=<area>   |   python3 tools/context.py --help'
        yield ' '.join(FEATURES)
        yield 'Dart [righe] e simboli principali'
        for p in sorted(lib):
            yield describe(p, lib[p])
        for pattern in ('android/*/src/main/**/*.java', 'supabase/functions/**/*.ts',
                        'supabase/migrations/*.sql', 'tools/*.py', 'tools/*/*.mjs',
                        'tools/second-brain/*.js', 'tools/second-brain-archive/*.js', '.github/workflows/*.yml',
                        'integration_test/*.dart', 'docs/architecture/*.md'):
            for p in sorted(root.glob(pattern)):
                yield p.relative_to(root).as_posix()
        cases = sorted(tests)
    for p in cases:
        yield p
        if titles:
            yield from re.findall(r"""\btest(?:Widgets)?\(\s*['"]([^'"\n]+)""", tests[p])
    if feature and full:
        for p in paths:
            yield f'\n### {p}\n{lib[p]}'


def budgets(lib):
    edges = graph(lib)
    for p, limit in BUDGETS.items():
        parts = [q for q in edges[p] if lib[q].lstrip().startswith('part of ')]
        lines = sum(len(lib[q].splitlines()) for q in [p, *parts])
        yield (f'{p}: {lines}/{limit} righe con parti, '
               f'{len(reachable(edges, [p]))} file raggiungibili'
               + (' (rivedere)' if lines > limit else ''))


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--feature', choices=FEATURES)
    cli.add_argument('--source', action='store_true', help='Include selected Dart sources')
    cli.add_argument('--titles', action='store_true', help='Include literal test titles')
    cli.add_argument('--budgets', action='store_true', help='Report sizes and reachability')
    args = cli.parse_args()
    if args.source and not args.feature:
        cli.error('--source requires --feature')
    output = budgets(sources(ROOT, 'lib')) if args.budgets else render(
        ROOT, args.feature, args.source, args.titles)
    print('\n'.join(output))
