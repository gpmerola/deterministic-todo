# check-once: make check only if the tree changed since the last green run.
.PHONY: check check-once check-generated check-docs test-tools todo-test todo-test-adb todo-test-remote todo-test-ci

.PHONY: check-core
check: check-core
	flutter test

check-core: context-budgets test-tools check-docs check-clock check-features check-layers check-unused check-ci check-migrations check-sql check-ai-ignore
	flutter analyze

check-once:
	python3 tools/check_once.py

check-generated:
	dart run build_runner build
	git diff --exit-code -- lib/data/local/database.g.dart
	$(MAKE) schema-dump
	git diff --exit-code -- drift_schemas test/generated_migrations

# Records the schema of the current schemaVersion and regenerates the classes
# used by test/migrations/schema_history_test.dart. Run it after every change
# of schemaVersion and commit the result; earlier versions are never rewritten.
.PHONY: schema-dump
schema-dump:
	dart run drift_dev schema dump lib/data/local/database.dart drift_schemas/
	SCHEMA_OUT=$(CURDIR)/drift_schemas/sqlite flutter test test/migrations/dump_current_schema.dart
	dart run drift_dev schema generate drift_schemas/ test/generated_migrations/

# Local Markdown links resolve and docs/README.md lists every document.
check-docs:
	python3 tools/check_docs.py

# One Flutter version (.flutter-version) for this Mac and every workflow;
# actions pinned by commit SHA; Dependabot configured.
.PHONY: check-ci
check-ci:
	python3 tools/check_ci.py --local

# Every Supabase migration ends with its own registration and fingerprint.
.PHONY: check-migrations
check-migrations:
	python3 tools/supabase_migrations.py check

.PHONY: check-features
check-features:
	python3 tools/check_feature_boundaries.py

# Domain pure, UI out of data and services, Supabase and Calendar behind
# their layers (docs/ARCHITETTURA.md, Livelli controllati).
.PHONY: check-layers
check-layers:
	python3 tools/check_layers.py

# Top-level code used nowhere in lib/ or test/.
.PHONY: check-unused
check-unused:
	python3 tools/check_unused.py

# DateTime.now is allowed only in lib/domain/clock.dart (AppClock).
.PHONY: check-clock
check-clock:
	python3 tools/check_clock.py

test-tools:
	python3 -m unittest discover -s tools -p 'test_*.py'
	node tools/second-brain/test.mjs
	node tools/second-brain-archive/test.mjs
	node tools/agent-api/test.mjs
	node tools/email-tasks/test.mjs

# Fastest safe delivery: ADB when connected, otherwise publish the locally built APK.
todo-test:
	python3 tools/todo_test_fast.py $(if $(filter 1,$(ROLLING)),--rolling)

todo-test-adb:
	python3 tools/todo_test_fast.py --mode adb

todo-test-remote:
	python3 tools/todo_test_fast.py --mode remote

todo-test-ci:
	gh workflow run publish-todo-test-fast.yml --ref $$(git branch --show-current)

# Optional features compiled out: the app still builds its screens, the
# Semble entry is gone and its background check does nothing.
.PHONY: check-flags-off
check-flags-off:
	flutter test --dart-define=SEMBLE=false --dart-define=H96_REMOTE=false test/feature_flags_off_test.dart

# The whole suite again where the civil day differs from UTC, plus the
# calendar edge tests where March and October really change the clock.
.PHONY: check-timezones
check-timezones:
	TZ=Europe/London flutter test test/clock_calendar_edges_test.dart test/civil_day_clock_test.dart
	TZ=America/New_York flutter test
	TZ=Australia/Sydney flutter test

.PHONY: check-sql
check-sql:
	npm ci --prefix tools/sql-tests --ignore-scripts --no-audit --no-fund
	node tools/sql-tests/safe_purge.mjs
	node tools/sql-tests/task_fingerprints_v2.mjs
	node tools/sql-tests/agenda_mirror.mjs
	node tools/sql-tests/agenda_backup.mjs
	node tools/sql-tests/agenda_requests.mjs
	node tools/sql-tests/second_brain.mjs
	node tools/sql-tests/second_brain_archive.mjs
	node tools/sql-tests/todo_cloud_backups.mjs
	node tools/sql-tests/todo_cloud_backup_tiers.mjs
	node tools/sql-tests/schema_migrations.mjs
	node tools/sql-tests/migration_rehearsal.mjs
	node tools/sql-tests/user_preferences.mjs
	node tools/sql-tests/agent_api.mjs
	node tools/sql-tests/agent_proposals.mjs
	node tools/sql-tests/sync_overview_preferences.mjs
	node tools/sql-tests/agenda_snapshot_delta.mjs
	node tools/sql-tests/email_tasks.mjs

# Migrations and Google scripts in one step, only from merged code.
# server-plan reads and shows a code; server-deploy publishes that plan.
.PHONY: server-setup server-login-google server-login-supabase server-plan server-deploy
server-setup:
	npm ci --prefix tools/server-deploy --ignore-scripts --no-audit --no-fund

server-login-google:
	cd tools/server-deploy && npx --no-install clasp login

# The CLI can mistake the user's Terminal for an agent and refuse; the terminal
# test keeps this sign-in for a person.
server-login-supabase:
	@test -t 0 || { echo "Accesso riservato all'utente: eseguirlo nel Terminale"; exit 1; }
	cd tools/server-deploy && SUPABASE_TELEMETRY_DISABLED=1 npx --no-install supabase login --agent no --output-format text

server-plan:
	@python3 tools/server_deploy.py

server-deploy:
	@test -n "$(CODE)" || { echo "Prima make server-plan, poi make server-deploy CODE=..."; exit 1; }
	@python3 tools/server_deploy.py --apply "$(CODE)" $(if $(OVERWRITE),--overwrite "$(OVERWRITE)")

.PHONY: build-web
build-web:
	python3 tools/build_web.py

.PHONY: benchmark-backup
# Synthetic host measurement only; no production database, keys or files.
benchmark-backup:
	flutter test test/backup_preparation_benchmark_test.dart --dart-define=RUN_BACKUP_BENCHMARK=true --reporter expanded

.PHONY: context context-budgets
export FEATURE
context:
	@python3 tools/context.py $${FEATURE:+--feature "$$FEATURE"}

context-budgets:
	@python3 tools/context.py --budgets

# .geminiignore, .claude/settings.json and AGENTS.md repeat .aiignore exactly.
.PHONY: check-ai-ignore
check-ai-ignore:
	python3 tools/ai_ignore.py
