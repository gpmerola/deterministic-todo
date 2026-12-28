import contextlib
import io
import json
import re
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import server_deploy as tool
import supabase_migrations as registry

ITEMS = [("202601010001_a.sql", "a" * 64), ("202601020001_b.sql", "b" * 64)]
ROWS = [{"name": name, "sha256": sha} for name, sha in ITEMS]
MANIFEST = '{"timeZone": "Europe/London", "oauthScopes": []}'
IDS = {name: str(n) * 40 for n, name in enumerate(tool.SCRIPTS)}
CONFIG = {"supabase_project_ref": "a" * 20, "scripts": IDS}


class Server:
    """Synthetic Supabase and Google: records every write."""

    def __init__(self, rows, code="new\n"):
        self.rows = list(rows)
        self.google = {i: {"Codice.js": code, tool.MANIFEST: MANIFEST} for i in IDS.values()}
        self.writes = []
        self.register = True

    def apply_migration(self, ref, name):
        self.writes.append(name)
        if self.register:
            self.rows.append({"name": name, "sha256": dict(ITEMS)[name]})

    def push(self, script_id, files, code_name):
        self.writes.append(script_id)
        self.google[script_id] = {code_name: files["Code.js"], tool.MANIFEST: files[tool.MANIFEST]}


class ServerDeployTest(unittest.TestCase):
    def go(self, server, *argv, known=()):
        patches = {
            "check_repository": lambda: "abc",
            "load_config": lambda: CONFIG,
            "applied": lambda ref: list(server.rows),
            "check_backup": lambda ref: "backup",
            "apply_migration": server.apply_migration,
            "local_files": lambda name: {"Code.js": "new\n", tool.MANIFEST: MANIFEST},
            "pull": lambda i: dict(server.google[i]),
            "push": server.push,
            "history": lambda name: set(known),
        }
        out = io.StringIO()
        with mock.patch.multiple(tool, **patches), \
                mock.patch.object(registry, "entries", lambda: ITEMS), \
                contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            status = tool.main(list(argv))
        return status, out.getvalue()

    def code(self, text):
        return re.search(r"CODE=(\w+)", text).group(1)

    OLD = tool.digest({"x.js": "old\n", tool.MANIFEST: MANIFEST})

    def test_nothing_to_do_writes_nothing(self):
        server = Server(ROWS)
        status, text = self.go(server)
        self.assertEqual((status, server.writes), (0, []))
        self.assertIn("Tutto aggiornato", text)

    def test_the_plan_never_writes_and_its_code_publishes_everything_once(self):
        server = Server(ROWS[:1], code="old\n")
        status, text = self.go(server, known=[self.OLD])
        self.assertEqual((status, server.writes), (0, []))
        status, _ = self.go(server, "--apply", self.code(text), known=[self.OLD])
        self.assertEqual(status, 0)
        self.assertEqual(server.writes, [ITEMS[1][0], *IDS.values()])
        self.assertIn("Codice.js", server.google[IDS["email-tasks"]])
        self.assertIn("Tutto aggiornato", self.go(server)[1])

    def test_a_wrong_or_old_code_writes_nothing(self):
        server = Server(ROWS[:1], code="old\n")
        code = self.code(self.go(server, known=[self.OLD])[1])
        self.assertEqual(self.go(server, "--apply", "0" * 10, known=[self.OLD])[0], 1)
        server.google[IDS["email-tasks"]]["Codice.js"] = "new\n"
        self.assertEqual(self.go(server, "--apply", code, known=[self.OLD])[0], 1)
        self.assertEqual(server.writes, [])

    def test_code_edited_on_google_needs_an_explicit_overwrite(self):
        server = Server(ROWS)
        server.google[IDS["second-brain"]]["Codice.js"] = "edited by hand\n"
        code = self.code(self.go(server)[1])
        self.assertEqual(self.go(server, "--apply", code)[0], 1)
        self.assertEqual(server.writes, [])
        self.assertEqual(
            self.go(server, "--apply", code, "--overwrite", "second-brain")[0], 0)

    def test_an_unregistered_migration_stops_before_the_scripts(self):
        server = Server(ROWS[:1], code="old\n")
        code = self.code(self.go(server, known=[self.OLD])[1])
        server.register = False
        self.assertEqual(self.go(server, "--apply", code, known=[self.OLD])[0], 1)
        self.assertEqual(server.writes, [ITEMS[1][0]])

    def test_an_inconsistent_registry_stops(self):
        for rows in (
            [{"name": ITEMS[0][0], "sha256": "f" * 64}],
            [*ROWS, {"name": "202601030001_c.sql", "sha256": "c" * 64}],
            [ROWS[1]],
        ):
            with self.assertRaises(tool.Stop):
                tool.pending(rows, ITEMS)

    def test_unexpected_google_files_stop(self):
        with self.assertRaises(tool.Stop):
            tool.digest({"a.js": "", "b.js": "", tool.MANIFEST: MANIFEST})

    def test_rows_are_found_in_every_envelope_and_only_there(self):
        self.assertEqual(tool.rows_in(ROWS), ROWS)
        self.assertEqual(tool.rows_in({"target": {}, "data": {"rows": ROWS}}), ROWS)
        self.assertIsNone(tool.rows_in({"error": {"code": "x"}}))

    def test_an_old_or_missing_backup_stops(self):
        for hours in (None, tool.BACKUP_MAX_HOURS + 1):
            with mock.patch.object(tool, "query", lambda *_: [{"hours": hours}]):
                with self.assertRaises(tool.Stop):
                    tool.check_backup("ref")

    def test_config_is_validated(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "config.json"
            path.write_text(json.dumps(CONFIG))
            self.assertEqual(tool.load_config(path), CONFIG)
            same = {name: "x" * 40 for name in tool.SCRIPTS}
            path.write_text(json.dumps({**CONFIG, "scripts": same}))
            with self.assertRaises(tool.Stop):
                tool.load_config(path)

    def test_no_migration_controls_its_own_transaction(self):
        pattern = re.compile(r"^\s*(begin|commit|rollback|vacuum)\b[^;]*;|\bconcurrently\b", re.I | re.M)
        for path in registry.MIGRATIONS.glob("*.sql"):
            text = re.sub(r"(\$\w*\$).*?\1", "", path.read_text(encoding="utf-8"), flags=re.S)
            text = re.sub(r"--.*", "", text)
            self.assertIsNone(pattern.search(text), path.name)


if __name__ == "__main__":
    unittest.main()
