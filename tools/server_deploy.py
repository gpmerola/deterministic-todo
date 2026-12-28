#!/usr/bin/env python3
"""Publish the server side: Supabase migrations and Google Apps Script code.

    python3 tools/server_deploy.py                 # read-only plan and its code
    python3 tools/server_deploy.py --apply CODE    # publish exactly that plan

Only what is merged in origin/main is published. The code is a fingerprint of
the plan: if the server, a script or the repository changed meanwhile, it no
longer matches and nothing is written. Sign-ins belong to the official tools
(`supabase login`, `clasp login`); this file never reads or prints them.
Procedure: docs/operations/SERVER_DEPLOY.md.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

import supabase_migrations as registry

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "tools" / "server-deploy" / "node_modules" / ".bin"
CONFIG = Path.home() / ".config" / "todo-server" / "config.json"
SCRIPTS = ("second-brain", "second-brain-archive", "email-tasks")
BACKUP_MAX_HOURS = 48
MANIFEST = "appsscript.json"


class Stop(Exception):
    """A reason to write nothing (more)."""


def run(command: list[str], cwd: Path = ROOT, timeout: int = 120) -> str:
    env = {**os.environ, "SUPABASE_TELEMETRY_DISABLED": "1", "NO_COLOR": "1"}
    name = Path(command[0]).name
    try:
        done = subprocess.run(
            command, cwd=cwd, env=env, capture_output=True, text=True,
            timeout=timeout, stdin=subprocess.DEVNULL,
        )
    except FileNotFoundError:
        raise Stop(f"{name} non installato: eseguire make server-setup")
    except subprocess.TimeoutExpired:
        raise Stop(f"{name}: nessuna risposta in {timeout} s, esito sconosciuto")
    if done.returncode:
        detail = (done.stdout + "\n" + done.stderr).strip()[-1500:]
        raise Stop(f"{name}: errore\n{detail}")
    return done.stdout


# --- Repository -----------------------------------------------------------


def check_repository() -> str:
    """Published code is merged code: clean paths, identical to origin/main."""
    run(["git", "fetch", "--quiet", "origin", "main"])
    paths = ["supabase/migrations", *(f"tools/{name}" for name in SCRIPTS)]
    if run(["git", "status", "--porcelain", "--", *paths]).strip():
        raise Stop("modifiche locali non salvate in migrazioni o script")
    if run(["git", "diff", "--name-only", "origin/main", "--", *paths]).strip():
        raise Stop("migrazioni o script diversi da origin/main: unire prima la PR")
    found = registry.problems()
    if found:
        raise Stop("\n".join(found))
    return run(["git", "rev-parse", "--short", "origin/main"]).strip()


# --- Supabase -------------------------------------------------------------


def rows_in(value: object) -> list[dict] | None:
    """The result rows, wherever the CLI's JSON envelope keeps them."""
    if isinstance(value, list) and all(isinstance(item, dict) for item in value):
        return value
    if isinstance(value, dict):
        for key in ("rows", "result", "data"):
            if key in value:
                found = rows_in(value[key])
                if found is not None:
                    return found
    return None


def query(ref: str, sql: str) -> list[dict]:
    out = run([
        str(CLI / "supabase"), "db", "query", f"--remote={ref}", "--read-only",
        "--agent", "no", "--output-format", "json", sql,
    ])
    try:
        rows = rows_in(json.loads(out))
    except json.JSONDecodeError:
        rows = None
    if rows is None:
        raise Stop("risposta di Supabase non riconosciuta")
    return rows


def applied(ref: str) -> list[dict]:
    rows = query(ref, "select name, sha256 from public.schema_migrations order by name")
    if not rows or any(set(row) != {"name", "sha256"} for row in rows):
        raise Stop("registro delle migrazioni vuoto o non riconosciuto")
    return rows


def pending(rows: list[dict], items: list[tuple[str, str]]) -> list[tuple[str, str]]:
    result = registry.compare(rows, items)
    for kind, text in (
        ("different", "contenuto diverso sul server"),
        ("unknown", "sul server ma non nel repository"),
    ):
        if result[kind]:
            raise Stop(f"{text}: {', '.join(result[kind])}")
    newest = max(row["name"] for row in rows)
    skipped = [name for name in result["missing"] if name < newest]
    if skipped:
        raise Stop(f"mancano migrazioni più vecchie dell'ultima: {', '.join(skipped)}")
    return [(name, digest) for name, digest in items if name in result["missing"]]


def check_backup(ref: str) -> str:
    rows = query(ref, (
        "select floor(extract(epoch from now() - max(saved_at)) / 3600)::int as hours "
        "from public.todo_cloud_backups"
    ))
    hours = rows[0].get("hours") if rows else None
    if hours is None or int(hours) > BACKUP_MAX_HOURS:
        raise Stop(
            f"nessun backup nel cloud nelle ultime {BACKUP_MAX_HOURS} ore: "
            "nell'app, Impostazioni → Backup → Crea ora"
        )
    return f"ultimo backup nel cloud: {int(hours)} ore fa"


def apply_migration(ref: str, name: str) -> None:
    # One request holds the whole file, registration included, and no file
    # opens its own transaction (tested), so it applies entirely or not at all.
    run([
        str(CLI / "supabase"), "db", "query", f"--remote={ref}", "--agent", "no",
        "--output-format", "json", "--yes",
        "--file", str(registry.MIGRATIONS / name),
    ], timeout=300)


# --- Apps Script ----------------------------------------------------------


def normal(name: str, text: str) -> str:
    if name == MANIFEST:
        return json.dumps(json.loads(text), sort_keys=True)
    return text.replace("\r\n", "\n").rstrip() + "\n"


def digest(files: dict[str, str]) -> str:
    """Fingerprint of the one code file and the manifest, whatever its name."""
    code = [text for name, text in files.items() if name != MANIFEST]
    if len(code) != 1 or MANIFEST not in files:
        raise Stop(f"file inattesi nel progetto Google: {', '.join(sorted(files))}")
    content = normal("code", code[0]) + "\0" + normal(MANIFEST, files[MANIFEST])
    return hashlib.sha256(content.encode()).hexdigest()


def local_files(name: str) -> dict[str, str]:
    folder = ROOT / "tools" / name
    return {f: (folder / f).read_text(encoding="utf-8") for f in ("Code.js", MANIFEST)}


def history(name: str) -> set[str]:
    """Fingerprints of every version of a script ever merged in main."""
    folder = f"tools/{name}"
    commits = run(["git", "log", "--format=%H", "origin/main", "--", folder]).split()
    known = set()
    for commit in commits:
        try:
            known.add(digest({
                f: run(["git", "show", f"{commit}:{folder}/{f}"])
                for f in ("Code.js", MANIFEST)
            }))
        except Stop:
            continue  # a commit where the script was not complete yet
    return known


def pull(script_id: str) -> dict[str, str]:
    with tempfile.TemporaryDirectory() as temporary:
        folder = Path(temporary)
        project = {"scriptId": script_id, "rootDir": "."}
        (folder / ".clasp.json").write_text(json.dumps(project))
        run([str(CLI / "clasp"), "pull"], cwd=folder)
        return {
            str(path.relative_to(folder)): path.read_text(encoding="utf-8")
            for path in folder.rglob("*")
            if path.is_file() and path.name != ".clasp.json"
        }


def push(script_id: str, files: dict[str, str], code_name: str) -> None:
    with tempfile.TemporaryDirectory() as temporary:
        folder = Path(temporary)
        project = {"scriptId": script_id, "rootDir": "."}
        (folder / ".clasp.json").write_text(json.dumps(project))
        (folder / code_name).write_text(files["Code.js"], encoding="utf-8")
        (folder / MANIFEST).write_text(files[MANIFEST], encoding="utf-8")
        # --force only answers the manifest question: the plan already showed it.
        run([str(CLI / "clasp"), "push", "--force"], cwd=folder)


@dataclass
class Script:
    name: str
    script_id: str
    remote: str
    target: str
    code_name: str
    new_manifest: bool
    edited: bool = False


def inspect(name: str, script_id: str) -> Script:
    remote, local = pull(script_id), local_files(name)
    script = Script(
        name=name, script_id=script_id, remote=digest(remote), target=digest(local),
        code_name=next(f for f in remote if f != MANIFEST),
        new_manifest=normal(MANIFEST, remote[MANIFEST]) != normal(MANIFEST, local[MANIFEST]),
    )
    script.edited = script.remote != script.target and script.remote not in history(name)
    return script


# --- Plan -----------------------------------------------------------------


@dataclass
class Plan:
    ref: str
    migrations: list[tuple[str, str]] = field(default_factory=list)
    scripts: list[Script] = field(default_factory=list)

    @property
    def changed(self) -> list[Script]:
        return [s for s in self.scripts if s.remote != s.target]

    @property
    def empty(self) -> bool:
        return not self.migrations and not self.changed

    @property
    def code(self) -> str:
        content = json.dumps([
            self.ref, self.migrations,
            [[s.name, s.script_id, s.remote, s.target] for s in self.changed],
        ])
        return hashlib.sha256(content.encode()).hexdigest()[:10]


def load_config(path: Path = CONFIG) -> dict:
    if not path.exists():
        raise Stop(f"manca {path}: vedere docs/operations/SERVER_DEPLOY.md")
    config = json.loads(path.read_text(encoding="utf-8"))
    scripts = config.get("scripts", {})
    if not re.fullmatch(r"[a-z]{20}", config.get("supabase_project_ref", "")):
        raise Stop("supabase_project_ref mancante o non valido")
    if set(scripts) != set(SCRIPTS) or len(set(scripts.values())) != len(SCRIPTS):
        raise Stop(f"scripts deve avere un ID diverso per: {', '.join(SCRIPTS)}")
    if not all(re.fullmatch(r"[\w-]{30,}", value) for value in scripts.values()):
        raise Stop("ID di uno script non valido")
    return config


def make_plan(config: dict, say=print) -> Plan:
    say(f"Repository: origin/main {check_repository()}")
    ref = config["supabase_project_ref"]
    rows = applied(ref)
    plan = Plan(ref, pending(rows, registry.entries()))
    say(f"Supabase: {len(rows)} migrazioni applicate, {len(plan.migrations)} da applicare")
    for name, sha in plan.migrations:
        say(f"  + {name} ({sha[:12]})")
    if plan.migrations:
        say(f"  {check_backup(ref)}")
    for name in SCRIPTS:
        script = inspect(name, config["scripts"][name])
        plan.scripts.append(script)
        same = script.remote == script.target
        say(f"Google {name}: {'aggiornato' if same else 'da aggiornare'}")
        if not same and script.new_manifest:
            say("  il manifest cambia: Google può chiedere una nuova autorizzazione")
        if script.edited:
            say("  il codice su Google non corrisponde a nessuna versione del repository")
    return plan


def apply_plan(plan: Plan, say=print) -> None:
    for name, sha in plan.migrations:
        apply_migration(plan.ref, name)
        if {"name": name, "sha256": sha} not in applied(plan.ref):
            raise Stop(f"{name}: non risulta registrata, controllare prima di riprovare")
        say(f"Applicata {name}")
    for script in plan.changed:
        push(script.script_id, local_files(script.name), script.code_name)
        if digest(pull(script.script_id)) != script.target:
            raise Stop(f"{script.name}: il codice riletto da Google è diverso")
        say(f"Aggiornato {script.name}")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Pubblica la parte server")
    parser.add_argument("--apply", metavar="CODICE", help="codice mostrato dal piano")
    parser.add_argument(
        "--overwrite", action="append", default=[], choices=SCRIPTS,
        help="sostituisce uno script modificato a mano su Google",
    )
    options = parser.parse_args(argv)
    try:
        plan = make_plan(load_config())
        if plan.empty:
            print("Tutto aggiornato: niente da pubblicare.")
            return 0
        edited = [s.name for s in plan.changed if s.edited and s.name not in options.overwrite]
        if options.apply is None:
            print(f"\nNulla è stato modificato. Per pubblicare: "
                  f"make server-deploy CODE={plan.code}")
            if edited:
                print(f"Prima confrontare a mano: {', '.join(edited)}")
            return 0
        if options.apply != plan.code:
            raise Stop("il codice non corrisponde al piano attuale: rileggere il piano")
        if edited:
            raise Stop(f"modificato a mano su Google: {', '.join(edited)}")
        apply_plan(plan)
        print("Pubblicato e verificato.")
        return 0
    except Stop as reason:
        print(f"FERMO: {reason}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
