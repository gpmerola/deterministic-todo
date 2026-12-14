import unittest

from check_layers import rule
from context import FEATURES, ROOT, graph, reachable, render, selected, sources


class ContextTest(unittest.TestCase):
    def test_routes_cover_sources_contracts_and_tests(self):
        lib = sources(ROOT, 'lib')
        tests = sources(ROOT, 'test')
        for name, (doc, src, test) in FEATURES.items():
            with self.subTest(feature=name):
                self.assertTrue((ROOT / 'docs/architecture' / (doc + '.md')).is_file())
                self.assertTrue(selected(lib, src))
                self.assertTrue(selected(tests, test, '_test'))

    def test_index_is_bounded_to_source_and_excludes_generated_code(self):
        index = '\n'.join(render(ROOT))
        for path in ['drift_worker.js', '.g.dart', 'generated_migrations',
                     'private_release_keys', 'node_modules', 'supabase/config']:
            self.assertNotIn(path, index)
        editor = '\n'.join(render(ROOT, 'task-editor', full=True))
        self.assertIn('class TaskEditor ', editor)
        self.assertIn('widget_editor_test.dart', editor)
        self.assertNotIn('class SettingsView ', editor)

    def test_module_boundaries(self):
        edges = graph(sources(ROOT, 'lib'))
        for source, forbidden in {
            'ui/task_editor': ['main', 'ui/settings_view', 'ui/views/agenda_view'],
            'ui/views/agenda_week_view': ['ui/views/agenda_day_view', 'ui/views/agenda_weeks_view'],
            'data/task_repository': ['domain/quick_add_parser', 'data/sync/task_sync_writer'],
            'data/sync/sync_upload': ['data/sync/sync_service', 'data/sync/sync_pull'],
            'data/sync/sync_pull': ['data/sync/sync_service', 'data/sync/sync_upload'],
            'services/agenda_web_service': ['services/android_agenda_service'],
            'services/android_agenda_service': ['services/agenda_web_service'],
            'ui/views/agenda_load_controller': ['features/semble/semble'],
        }.items():
            deps = reachable(edges, ['lib/' + source + '.dart'])
            for path in forbidden:
                self.assertNotIn('lib/' + path + '.dart', deps, source)
        self.assertIsNotNone(rule('lib/domain/a.dart', 'lib/features/semble/semble.dart'))

    def test_import_export_part_cycles_and_platforms(self):
        edges = graph({'lib/a.dart': "part 'b.dart';\nexport 'c.dart';",
                       'lib/b.dart': "part of 'a.dart';",
                       'lib/c.dart': "import 'd.dart'\n if (dart.library.js_interop) 'e.dart';",
                       'lib/d.dart': '', 'lib/e.dart': ''})
        self.assertEqual(reachable(edges, ['lib/b.dart']), set(edges))
