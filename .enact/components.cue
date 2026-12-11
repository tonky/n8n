package n8n

import (
	"enact.dev/schema"
	"list"
	"strings"
)

// One component per pnpm workspace package (packages.cue, generated from upstream's
// workspace by tools/gen_packages.py), plus hand-declared overrides for db, cli,
// playwright and @n8n/task-runner-python.

_lint: {
	#dir:    string
	#pkg:    string
	#styles: bool | *false
	#format: bool | *false
	command: "helpers/lint-runner.sh" + [if #styles {" --styles"}, ""][0] + [if #format {" --format"}, ""][0] + " " + #dir + " " + #pkg + " {relative_changed_files}"
	env: {GOMEMLIMIT: "2048MiB", GOGC: "50", NODE_OPTIONS: *"--max-old-space-size=2048" | string}
}

_typecheck: {
	#dir:          string
	#pkg:          string
	#declarations: bool | *false
	command: "helpers/typecheck-runner.sh" + [if #declarations {" --declarations"}, ""][0] + " " + #dir + " " + #pkg
	env: {NODE_OPTIONS: *"--max-old-space-size=2048" | string}
}

_vitest: "helpers/vitest-runner.sh {relative_targets}"

// A whole traced suite on a fresh map (the nightly) runs past the 600 s default step limit,
// which judges a shard with no recorded durations: frontend's 6 shards take ~1,200 s traced.
_wholeSuiteTimeout: "45m"

_unsetPgEnv: [
	"PGHOST", "PGPORT", "PGDATABASE", "PGUSER", "PGPASSWORD",
	"DB_POSTGRESDB_HOST", "DB_POSTGRESDB_PORT", "DB_POSTGRESDB_DATABASE", "DB_POSTGRESDB_USER", "DB_POSTGRESDB_PASSWORD",
]

_target_scope: {
	#dir:      string
	#tests:    [...string]
	#ignore:   [...string] | *[]
	#runner:   [...string] | *[]
	fallback:         *"all" | "none"
	tests:            #tests
	incidental_reads: *["**/.gitignore"] | [...string]
	rules: [
		if len(#ignore) > 0 {match: #ignore, action: "ignore"},
		{match: ["docs/generated/**", ".tbls.*.yml", "packages/**/{README,AGENTS,CHANGELOG,LICENSE}*.md"], action: "ignore"},
		{match: [for _, p in _packages if p.dir != #dir {p.dir + "/**/*.{test,spec,stories}.{ts,tsx,mts,cts,js,jsx,mjs,cjs}"}], action: "ignore"},
		if #dir != "packages/frontend/@n8n/i18n" {match: ["packages/frontend/@n8n/i18n/src/locales/*.json"], action: "ignore"},
		if len(#runner) > 0 {match: #runner, action: "full_component"},
		{match: ["packages/**/*.{ts,tsx,mts,cts,js,mjs,cjs,vue,md}", "packages/**/package.json"], engine: "reach"},
		{match: ["packages/**/{src,evaluations,test,__tests__,nodes,credentials,data,expectations,templates}/**/*.{json,jsonl,yml,yaml,mjml,handlebars}"], engine: "reach"},
	]
}

pipeline: schema.#Pipeline & {
	name:        "n8n-platform"
	description: "n8n Workflow Automation Platform (enact + enve accelerated)"

	workspace_scope: {
		ignore: [
			".actrc", ".agents/**", ".aikido", ".claude/**", ".claude-plugin/**", ".devcontainer/**", ".dockerignore",
			".env.*.example", ".git-blame-ignore-revs", ".jscpd.json", ".github/ISSUE_TEMPLATE/**",
			".github/actionlint.yml", ".github/actions/**", ".github/docker-compose.yml",
			".github/poutine-rules/**", ".github/scripts/**", ".github/test-metrics/e2e-impact-map.json", ".github/upstream-workflows/**",
			".npmignore", ".opencode", ".poutine.yml", ".vscode/**", "OWNERS", "assets/**",
			"codecov.yml", "cubic.yaml", "docker/**", "docs/backend/**", "packages/extensions/.gitkeep",
			"security/**", "scripts/cloud-session*.mjs", "scripts/lint-parity/[!v]*",
		]
		include: [
			"enve.cue", "enve.lock", ".enact", "cue.mod", "bin", "helpers", "patches", "scripts",
			"package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml", "turbo.json",
			"tsconfig.json", "tsconfig.configs.json", "biome.jsonc", "vitest.workspace.ts",
			".prettierrc.js", ".prettierignore", ".boundaries-baseline.json",
			"packages/@n8n/eslint-plugin-community-nodes", "packages/@n8n/module-cli", "packages/@n8n/typescript-config",
		]
	}

	analysis: recorders: {"e2e-footprint.mjs": "1", "n8n-services": "1"}

	let _dualTsc = {"base": true, "@n8n/ai-node-sdk": true, "@n8n/ai-utilities": true}
	let _nodePkg = {"nodes-base": true, "@n8n/n8n-nodes-langchain": true}
	let _noSrcDir = {
		"@n8n/code-health": true, "@n8n/eslint-config": true,
		"@n8n/json-schema-to-zod": true, "@n8n/oxlint-config": true, "@n8n/playwright-janitor": true,
		"@n8n/rules-engine": true, "@n8n/stylelint-config": true, "@n8n/test-impact": true, "@n8n/vitest-config": true,
	}
	let _cliExtraOutputs = [
		"packages/cli/dist/timezones.json",
		"packages/cli/dist/agent-library-bundle.js",
		"packages/cli/dist/user-management/email/templates/**",
		"packages/cli/dist/public-api/v1/openapi.yml",
		"packages/cli/dist/modules/agents/integrations/platforms/*/assets/**",
		"packages/cli/dist/eventbus/message-event-bus-writer/message-event-bus-log-writer-worker.*",
	]
	let _nodeMetaOutputs = ["/dist/known/**", "/dist/types/**", "/dist/methods/**", "/dist/node-definitions/**"]

	analysis: derived: [
		for n, p in _packages if p.built && n != "@n8n/expression-runtime" {
			let Bundles = [if n != "@n8n/mcp-apps" for b in p.bundles {b}]
			outputs: [p.dir + "/dist/**", p.dir + "/.turbo/**"]
			if n == "cli" {exclude_outputs: _cliExtraOutputs}
			if n == "@n8n/db" {exclude_outputs: [for db in ["sqlite", "postgresdb"] {p.dir + "/dist/migrations/" + db + "/index.*"}]}
			if _nodePkg[n] != _|_ {exclude_outputs: [for g in _nodeMetaOutputs {p.dir + g}]}
			inputs: [p.dir + "/**", for b in Bundles {b + "/**"}]
			exclude: [
				for d in [p.dir, for b in Bundles {b}] for e in ["/dist/**", "/evaluations/**", "/**/*.test.ts", "/**/*.spec.ts", "/**/*.stories.*", "/**/__tests__/**", "/**/test/**", "/**/*.md"] {d + e},
				for db in ["sqlite", "postgresdb"] {"packages/@n8n/db/src/migrations/" + db + "/index.ts"},
				"packages/cli/templates/**",
				"packages/@n8n/expression-runtime/src/bridge/isolated-vm-bridge.ts",
				"packages/@n8n/expression-runtime/src/pool/**",
			]
			mapped: [for d in [p.dir, for b in Bundles {b}] {d + "/**"}]
			if !p.bundled && _noSrcDir[n] == _|_ {
				if _dualTsc[n] != _|_ {
					transpiled: [{from: p.dir + "/src", to: [p.dir + "/dist/cjs", p.dir + "/dist/esm"]}]
				}
				if _nodePkg[n] != _|_ {
					transpiled: [{from: p.dir, to: [p.dir + "/dist"]}]
				}
				if _dualTsc[n] == _|_ && _nodePkg[n] == _|_ {
					transpiled: [{from: p.dir + "/src", to: [p.dir + "/dist"]}]
				}
			}
		},
		for n in ["nodes-base", "@n8n/n8n-nodes-langchain"] {
			let P = _packages[n]
			outputs: [P.dir + "/dist/known/credentials.json", P.dir + "/dist/types/credentials.json"]
			inputs:  [P.dir + "/package.json", P.dir + "/credentials/**"]
			exclude: [for e in ["/**/*.test.ts", "/**/*.spec.ts", "/**/__tests__/**", "/**/test/**", "/**/*.md"] {P.dir + e}]
		},
		for n in ["nodes-base", "@n8n/n8n-nodes-langchain"] {
			let P = _packages[n]
			outputs: [P.dir + "/dist/known/nodes.json", P.dir + "/dist/types/nodes.json", P.dir + "/dist/methods/**", P.dir + "/dist/node-definitions/**"]
			inputs:  [P.dir + "/package.json", P.dir + "/nodes/**", P.dir + "/utils/**"]
			exclude: [for e in ["/**/methods/**", "/**/types.ts", "/**/*.test.ts", "/**/*.spec.ts", "/**/__tests__/**", "/**/test/**", "/**/*.md"] {P.dir + e}]
		},
		{
			outputs: ["packages/cli/dist/timezones.json"]
			inputs:  ["packages/cli/scripts/build.mjs", "packages/cli/package.json", "pnpm-lock.yaml"]
		},
		{
			outputs: ["packages/cli/dist/agent-library-bundle.js"]
			inputs:  ["packages/cli/scripts/bundle-agent-library.mjs", "packages/@n8n/agents/src/sdk/**"]
			exclude: ["packages/@n8n/agents/**/*.test.ts", "packages/@n8n/agents/**/__tests__/**"]
		},
		{
			outputs: ["packages/cli/dist/user-management/email/templates/**"]
			inputs:  ["packages/cli/scripts/build.mjs", "packages/cli/src/user-management/email/templates/**"]
		},
		{
			outputs: ["packages/cli/dist/public-api/v1/openapi.yml"]
			inputs:  ["packages/cli/scripts/build.mjs", "packages/cli/src/public-api/**"]
			exclude: ["packages/cli/src/public-api/**/*.test.ts", "packages/cli/src/public-api/**/__tests__/**"]
		},
		{
			outputs: ["packages/cli/dist/modules/agents/integrations/platforms/*/assets/**"]
			inputs:  ["packages/cli/scripts/build.mjs", "packages/cli/src/modules/agents/integrations/platforms/**"]
			exclude: ["packages/cli/src/modules/agents/integrations/platforms/**/*.test.ts", "packages/cli/src/modules/agents/integrations/platforms/**/__tests__/**"]
		},
		{
			outputs: ["packages/cli/dist/eventbus/message-event-bus-writer/message-event-bus-log-writer-worker.*"]
			inputs:  ["packages/cli/src/eventbus/**", "packages/cli/tsconfig.json", "packages/cli/tsconfig.build.json", "packages/cli/package.json"]
			exclude: ["packages/cli/src/eventbus/**/*.test.ts", "packages/cli/src/eventbus/**/__tests__/**"]
		},
		{
			let P = _packages["@n8n/expression-runtime"]
			outputs:         [P.dir + "/dist/**", P.dir + "/.turbo/**"]
			exclude_outputs: [P.dir + "/dist/bundle/**"]
			inputs:          [P.dir + "/**"]
			exclude:         [for e in ["/dist/**", "/**/*.test.ts", "/**/*.spec.ts", "/**/__tests__/**", "/**/test/**", "/**/*.md"] {P.dir + e}]
			mapped:          [P.dir + "/**"]
			transpiled:      [{from: P.dir + "/src", to: [P.dir + "/dist/cjs", P.dir + "/dist/esm"]}]
		},
		{
			let P = _packages["@n8n/expression-runtime"]
			outputs: [P.dir + "/dist/bundle/**"]
			inputs:  [P.dir + "/esbuild.config.js", P.dir + "/package.json", P.dir + "/src/{runtime,extensions,types}/**", P.dir + "/src/bridge/bridge-messages.ts", for b in P.bundles {b + "/**"}]
			exclude: [for d in [P.dir, for b in P.bundles {b}] for e in ["/dist/**", "/**/*.test.ts", "/**/*.spec.ts", "/**/__tests__/**", "/**/test/**", "/**/*.md"] {d + e}]
			mapped:  [P.dir + "/src/{runtime,extensions,types}/**", for b in P.bundles {b + "/**"}]
		},
		{outputs: ["packages/cli/test-exports-*/**"], inputs: ["packages/cli/test/integration/environments/source-control-export.service.test.ts"]},
		{
			outputs: [
				"packages/quality/testing/playwright/test-results/**",
				"packages/quality/testing/playwright/playwright-report/**",
			]
			inputs: ["packages/quality/testing/playwright/playwright.config.ts"]
		},
		{
			// schema-docs.mjs migrates this temporary SQLite database, then removes it.
			// Its observed bytes depend on the DB implementation and schema helpers.
			outputs: ["packages/@n8n/db/.tmp-schema-docs", "packages/@n8n/db/.tmp-schema-docs/**"]
			inputs: ["packages/@n8n/db/src/**", "packages/@n8n/db/scripts/schema-docs.mjs", "helpers/schema-check.sh", "helpers/schema-docs-postgres.mjs"]
			exclude: ["**/*.test.ts", "**/*.spec.ts", "**/__tests__/**"]
			mapped:  ["packages/@n8n/db/src/**"]
		},
		{
			outputs: ["packages/@n8n/workflow-sdk/test-fixtures/real-workflows/[0-9]*.json"]
			inputs:  ["packages/@n8n/workflow-sdk/test-fixtures/real-workflows/public_published_templates.zip", "packages/@n8n/workflow-sdk/test-fixtures/real-workflows/manifest.json"]
		},
		{
			outputs: ["packages/@n8n/n8n-node-codegen/dist", "packages/@n8n/n8n-node-codegen/dist/**"]
			inputs:  ["packages/cli/src/public-api/v1/**"]
		},
		{
			outputs: [".turbo", ".turbo/**"]
			inputs:  ["package.json", "pnpm-lock.yaml", "turbo.json"]
		},
		for db in ["sqlite", "postgresdb"] {
			outputs: [
				"packages/@n8n/db/src/migrations/" + db + "/index.ts",
				"packages/@n8n/db/dist/migrations/" + db + "/index.*",
				"packages/@n8n/db/dist/index.*",
			]
			inputs: ["packages/@n8n/db/scripts/generate-migration-index.mjs", "packages/@n8n/db/src/migrations/common/[0-9]*.ts", "packages/@n8n/db/src/migrations/" + db + "/[0-9]*.ts"]
		},
		{
			outputs: ["packages/@n8n/task-runner-python/.venv/**"]
			inputs:  ["packages/@n8n/task-runner-python/pyproject.toml", "packages/@n8n/task-runner-python/uv.lock", "packages/@n8n/task-runner-python/.python-version"]
		},
		// The editable install's setuptools metadata, written into the source tree by
		// `uv run` (LEARNINGS.md): PKG-INFO and requires.txt from pyproject.toml and the
		// README, SOURCES.txt from the files under src/.
		{
			outputs: ["packages/@n8n/task-runner-python/*.egg-info/**"]
			inputs:  ["packages/@n8n/task-runner-python/pyproject.toml", "packages/@n8n/task-runner-python/README.md"]
			layout:  ["packages/@n8n/task-runner-python/src/**"]
		},
	]

	caches: {
		vitest_transforms: {paths: [".enact/state/cache/vitest"], key: ["pnpm-lock.yaml", "enve.lock", "helpers/vitest-runner.sh"], scope: "shared", host: true, used_by: {components: [for n, p in _packages if len(p.tests) > 0 {n}], jobs: ["test", "unit", "integration", "migrate", "migrate_sqlite"]}}
		node_build:           {paths: [".turbo"], key: ["package.json", "pnpm-lock.yaml", "enve.lock", "helpers/typecheck-runner.sh"], scope: "task", host: true, optional: true, refresh: "rolling", used_by: {components: [for n, _ in _packages {n}], jobs: ["build", "typecheck"]}}
		node_build_langchain:     {paths: [".turbo"], key: ["package.json", "pnpm-lock.yaml", "enve.lock", "helpers/build-workspace-deps.sh"], scope: "task", host: true, optional: true, refresh: "rolling", used_by: {components: ["@n8n/n8n-nodes-langchain"], jobs: ["lint", "test"]}}
		node_build_frontend_lint: {paths: [".turbo"], key: ["package.json", "pnpm-lock.yaml", "enve.lock", "helpers/build-workspace-deps.sh"], scope: "task", host: true, optional: true, refresh: "rolling", used_by: {components: ["frontend"], jobs: ["lint"]}}
		frontend_tsbuildinfo: {
			paths:    [".enact/state/frontend-tsbuildinfo"]
			key:      [
				"package.json",
				"pnpm-lock.yaml",
				"enve.lock",
				"helpers/typecheck-runner.sh",
				"packages/frontend/editor-ui/tsconfig.json",
				"packages/@n8n/typescript-config/tsconfig.frontend.json",
				"packages/@n8n/typescript-config/tsconfig.common.json",
			]
			scope:    "shared"
			host:     true
			optional: true
			refresh:  "rolling"
			used_by:  {components: ["frontend"], jobs: ["typecheck"]}
			seed: {
				command:  "env NODE_OPTIONS=--max-old-space-size=10240 helpers/typecheck-runner.sh packages/frontend/editor-ui n8n-editor-ui"
				worker:   "github"
				install:  ["node"]
				schedule: "0 3 * * 0"
			}
		}
	}

	components: {
		[string]: environment_file: *"enve.cue" | string
		root: {
			name: "root", title: "n8n Environment & Pipeline", root: "."
			watch_paths: [
				"enve.cue", "enve.lock", "ENACT.md", ".enact/{ci,components,packages}.cue", ".enact/environments/shared/**", "bin/**", ".github/CODEOWNERS",
				".githooks/**", ".gitignore", ".gitattributes", ".editorconfig",
			]
			depends_on:      []
			workspace_scope: include_dependencies: true
		}

		// Temporary user-authorized component-optimization phase isolation (093-agy, 094-opus, 095-codex):
		// binary pins, schema pins, and explicit generated workflows do not invalidate `root` until
		// AX102 + semantic binary diff land. `ci.cue` and component CUE files remain on `root` via brace glob.
		"ci-infra": {
			name: "ci-infra", title: "CI binary pins and generated workflows", root: "."
			watch_paths: [
				".enact/ci_binaries.cue",
				"cue.mod",
				".github/workflows/enact-ci.yml",
				".github/workflows/enact-ci-matrix.yml",
				".github/workflows/enact-warm.yml",
				".github/workflows/enact-promote.yml",
				".github/workflows/enact-pr-cleanup.yml",
			]
			depends_on: []
		}

		"js-root": {
			name: "js-root", title: "pnpm Workspace", technology: "typescript", root: "."
			environment_file: ".enact/environments/checks/enve.cue"
			depends_on: ["root"]
			workspace_scope: include_dependencies: true
			watch_paths: [
				".enact/environments/checks/**",
				"package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml", "turbo.json",
				"tsconfig.json", "tsconfig.configs.json", "biome.jsonc", "vitest.workspace.ts",
				".prettierrc.js", ".prettierignore", "lefthook.yml", "knip.ts",
				".boundaries-baseline.json", ".code-health-baseline.json", "agent-harness.lock.json",
				"patches/**", "scripts/[!c]*", "scripts/check-*.mjs", "scripts/ci-*.mjs", "scripts/codespace-*.mjs",
				"scripts/backend-module/**", "scripts/codespace-preview/**", "scripts/dev-metrics/**",
				"scripts/instance-seeding/**", "scripts/licenses/**", "scripts/lint-parity/verify-raw-enum-bridge.mjs",
				"scripts/mutation-health/**", "scripts/schema-telemetry/**", "scripts/telemetry/**",
				"helpers/vitest-runner.sh", "helpers/lint-runner.sh", "helpers/typecheck-runner.sh",
				"helpers/repair-node-modules.sh", "helpers/pnpm-store.sh",
				"helpers/build-workspace-deps.sh", "helpers/check-cross-pkg-test-imports.mjs", "helpers/schema-docs-postgres.mjs", "helpers/trace/**",
			]
		}

		// Leaf component for workspace-recursive integrity, boundaries, formatting, and
		// packaging checks (`pnpm format:check`, `pnpm -r pack --dry-run`, `n8n-node-dev^...`).
		// Kept separate from `js-root` so narrow package components do not inherit `packages/**`.
		"workspace-lint": {
			name: "workspace-lint", title: "Workspace Integrity, Formatting & Packaging", technology: "typescript", root: "."
			environment_file: ".enact/environments/checks/enve.cue"
			depends_on: ["js-root"]
			workspace_scope: {
				include_dependencies: true
				include: ["packages"]
			}
			jobs: lint: {
				name:      "Workspace Integrity, Boundaries, Formatting & Packaging"
				direct:    true
				services:  false
				resources: {cpus: 4.0, memory_mb: 8192}
				tasks: [
					{name: "Check workspace package integrity", command: "node scripts/check-workspace-private-deps.mjs"},
					{name: "Check cross-package test imports", command: "node helpers/check-cross-pkg-test-imports.mjs"},
					{name: "Check module boundaries", command: "node scripts/check-boundaries.mjs"},
					{name: "Check formatting", command: "pnpm format:check"},
					{name: "Check packaging", command: "helpers/build-workspace-deps.sh --checked 'n8n-node-dev^...' && CI=true pnpm -r --reporter=silent pack --dry-run >/dev/null"},
				]
			}
		}

		for n, p in _packages {
			(n): {
				name:        n
				root:        p.dir
				watch_paths: *[p.dir + "/**", for f in p.reads {f}] | [...string]
				depends_on:  *["js-root", for d in p.deps {d}] | [...string]
				workspace_scope: {
					include_dependencies: true
					if len(p.reads) > 0 {include: *[p.dir, for f in p.reads {f}] | [...string]}
				}
				if p.shards > 0 {shards: *p.shards | int}
				if len(p.tests) > 0 {
					target_scope:     _target_scope & {#dir: p.dir, #tests: p.tests, if len(p.exclude) > 0 {#ignore: p.exclude}}
					recorder:         *"own_linux" | string
					recorded_by:      *["enact-node"] | [...string]
					resources:        {cpus: *2.0 | number, memory_mb: *2048 | int}
					record_resources: {cpus: *2.0 | number, memory_mb: *2048 | int}
					jobs: test: {
						environment_file: *".enact/environments/checks/enve.cue" | string
						name:             *"Test" | string
						tasks:            *[{name: "Run Tests", command: _vitest, env: NODE_OPTIONS: *"--max-old-space-size=2048" | string}] | [...schema.#Task]
					}
				}
				if len(p.exclude) > 0 {target_scope: exclude: p.exclude}
				if len(p.handoff) > 0 {target_scope: handoff: p.handoff}
				if p.lint {
					jobs: lint: {
						environment_file: ".enact/environments/checks/enve.cue"
						name:      "Lint"
						direct:    true
						services:  false
						resources: {cpus: *2.0 | number, memory_mb: *2048 | int}
						tasks:     [_lint & {#dir: p.dir, #pkg: p.pkg, #styles: p.lint_styles, #format: p.format_check, name: "Run Linter"}]
					}
				}
				if p.typecheck {
					jobs: typecheck: {
						environment_file: ".enact/environments/checks/enve.cue"
						name:      "Typecheck"
						direct:    true
						services:  false
						resources: {cpus: *2.0 | number, memory_mb: *2048 | int}
						tasks:     [_typecheck & {#dir: p.dir, #pkg: p.pkg, #declarations: p.declarations, name: "Typecheck"}]
					}
				}
			}
		}

		cli: jobs: lint: {
			resources: {cpus: 2.0, memory_mb: 4608}
			tasks: [{env: NODE_OPTIONS: "--max-old-space-size=6144"}]
		}

		"nodes-base": jobs: typecheck: {
			resources: {cpus: 2.0, memory_mb: 6144}
			tasks: [{env: NODE_OPTIONS: "--max-old-space-size=6144"}]
		}

		"@n8n/frontend-test-utils": jobs: typecheck: {
			resources: {cpus: 2.0, memory_mb: 3072}
			tasks: [{env: NODE_OPTIONS: "--max-old-space-size=3072"}]
		}

		"@n8n/n8n-nodes-langchain": {
			resources:        {cpus: 2.0, memory_mb: 3072}
			record_resources: {cpus: 2.0, memory_mb: 3072}
			jobs: {
				lint: {
					// Measured N5 canary (#209): 1671 MB task / 1680 MB cgroup nonreclaim; 2048M -> c2m4g (2.4x headroom).
					resources: {cpus: 2.0, memory_mb: 2048}
					tasks: [{env: NODE_OPTIONS: "--max-old-space-size=2560"}]
				}
				typecheck: {
					// Measured N5 canary (#209): 1168 MB task / 1465 MB cgroup nonreclaim; 2048M -> c2m4g (2.8x headroom).
					resources: {cpus: 2.0, memory_mb: 2048}
					tasks: [{env: NODE_OPTIONS: "--max-old-space-size=2560"}]
				}
			}
		}

		frontend: {
			resources:        {cpus: 4.0, memory_mb: 4096}
			record_resources: {cpus: 4.0, memory_mb: 6144}
			jobs: {
				lint: {
					// Measured N9/N10 (#213/#214): 1860 MB task / 928–1143 MB cgroup nonreclaim; 2048M -> c2m4g (3.6-4.4x headroom).
					resources: {cpus: 2.0, memory_mb: 2048}
					tasks: [{env: NODE_OPTIONS: "--max-old-space-size=2560"}]
				}
				typecheck: {
					// Measured N7 canary (#211): 5276 MB peak RAM; 8192M -> c2m10g fits mac1/ibp8 (13312M cap) with hosted spill.
					resources: {cpus: 2.0, memory_mb: 8192}
					tasks: [{env: NODE_OPTIONS: "--max-old-space-size=8192"}]
				}
				test: {
					pr_pass_reuse: true
					tasks: [{name: "Run Tests", command: _vitest, timeout: _wholeSuiteTimeout}]
				}
			}
		}

		for n in ["@n8n/expression-runtime", "@n8n/n8n-nodes-langchain", "@n8n/playwright-janitor", "nodes-base"] {
			(n): jobs: test: tasks: [{name: "Run Tests", command: _vitest, env: N8N_TESTS_READ_OWN_BUILD: "1"}]
		}

		"@n8n/playwright-janitor": jobs: test: environment_file: "enve.cue"

		"@n8n/mcp-apps": {
			let P = _packages["@n8n/mcp-apps"]
			// Its server entrypoint (`@n8n/mcp-apps/server`, imported by cli) is pure backend TS;
			// its single-file UI preview imports primitives from @n8n/design-system source (staged
			// via workspace_scope.include) without making cli depend on @n8n/design-system.
			depends_on:      ["js-root", for d in P.deps if d != "@n8n/design-system" {d}]
			workspace_scope: include: [P.dir, for b in P.bundles {b}]
		}

		for n in ["@n8n/node-engine-compatibility"] {
			(n): {
				let Services = [n8n.services.postgres]
				services:    Services
				recorded_by: ["enact-node"]
				jobs: test: {
					environment_file: "enve.cue"
					tasks: [{
						name:    "Run Tests"
						command: _vitest
						env: {
							ENACT_FOOTPRINT_SERVICES: strings.Join([for service in Services {service.name}], " ")
							NODE_OPTIONS:             "--max-old-space-size=2048"
						}
					}]
				}
			}
		}

		"@n8n/node-cli": jobs: {
			test: {resource_forecast: {mode: "advisory"}}
		}

		"@n8n/performance": jobs: {
			// microbenchmarks depends on cli (`n8n`), whose package.json declares `n8n-editor-ui: workspace:*`
			// for runtime serving; it never imports editor-ui, so reuse cli:build's verified backend outputs.
			typecheck: needs: ["cli:build"]
		}

		"@n8n/code-health": {
			let P = _packages["@n8n/code-health"]
			workspace_scope: include: [P.dir, "packages"]
		}

		"@n8n/frontend-module-html-display-mode": {
			let P = _packages["@n8n/frontend-module-html-display-mode"]
			workspace_scope: include: [P.dir, "packages/frontend/@n8n/stores/src/shims.d.ts"]
		}

		"@n8n/frontend-module-roles": {
			resources:        {cpus: 2.0, memory_mb: 4096}
			record_resources: {cpus: 2.0, memory_mb: 4096}
			jobs: {
				test: tasks: [{name: "Run Tests", command: _vitest, env: NODE_OPTIONS: "--max-old-space-size=4096"}]
				typecheck: {
					resources: {cpus: 2.0, memory_mb: 4096}
					tasks: [{env: NODE_OPTIONS: "--max-old-space-size=4096"}]
				}
			}
		}

		"@n8n/n8n-node-codegen": {
			jobs: test: tasks: [
				{name: "Bundle OpenAPI Spec", command: "pnpm --filter @n8n/n8n-node-codegen bundle-spec", env: NODE_OPTIONS: "--max-old-space-size=2048"},
				{name: "Run Tests", command: _vitest, env: NODE_OPTIONS: "--max-old-space-size=2048"},
			]
		}

		"nodes-base": {
			let P = _packages["nodes-base"]
			resources:        {cpus: 2.0, memory_mb: 6144}
			record_resources: {cpus: 4.0, memory_mb: 6144}
			let Services = {kafka: n8n.services.kafka, mysql: n8n.services.mysql}
			// Its services are the integration job's: the unit suite starts none.
			services: Services
			jobs: {
				lint: {
					resources: {cpus: 2.0, memory_mb: 3584}
					tasks: [{env: NODE_OPTIONS: "--max-old-space-size=6144"}]
				}
				test: {
					environment_file: "enve.cue"
					services:         false
					pr_pass_reuse:    true
					resources: {cpus: 2.0, memory_mb: 6144}
					// Full-suite --logHeapUsage scan (1,169 specs, 105-opus): only
					// `nodes/Aws/S3/test/regression/requests.test.ts` exceeds 1 GiB (2,889 MB heap /
					// 3.37 GiB RSS; #2 is 837 MB; #3+ <= 186 MB). Isolate that spec to a 1-worker
					// subshell with a 3584M-4096M heap while keeping all 8 shards multi-worker.
					tasks: [{
						name:    "Run Tests"
						command: _vitest
						env: {
							NODE_OPTIONS:       "--max-old-space-size=4096"
							VITEST_HEAVY_SPECS: "nodes/Aws/S3/test/regression/requests.test.ts"
							VITEST_HEAVY_HEAP_MB: "3584"
						}
					}]
				}
				// Every `*.integration.test.ts`, under upstream's integration config (upstream runs
				// them by hand, test:integration:skip). Kafka's and MySQL's reach enve's broker and
				// server (N8N_TEST_KAFKA_BROKER, N8N_TEST_MYSQL_*: patches/0001), not testcontainers.
				integration: {
					recorder:         "own_linux"
					recorded_by:      ["enact-node"]
					shards:           1
					resources:        {cpus: 2.0, memory_mb: 4096}
					record_resources: {cpus: 2.0, memory_mb: 4096}
					target_scope:     _target_scope & {#dir: P.dir, #tests: [P.dir + "/{credentials,nodes}/**/*.integration.test.ts"]}
					tasks: [{
						name:    "integration"
						command: "VITEST_RUNNER_ARGS='--config vitest.integration.config.ts --coverage.enabled=false' helpers/vitest-runner.sh {relative_targets}"
						env: ENACT_FOOTPRINT_SERVICES: strings.Join([for name, _ in Services {name}], " ")
					}]
				}
			}
		}

		"@n8n/agents": target_scope: not_run: [{
			tests:  [_packages["@n8n/agents"].dir + "/src/__tests__/integration/**"]
			reason: "real model providers and vector stores (API keys): upstream runs them by hand (test:integration)"
		}]

		"@n8n/engine": target_scope: not_run: [{
			tests:  [_packages["@n8n/engine"].dir + "/**/*.integration.test.ts"]
			reason: "uses @testcontainers/redis: upstream runs them via test:integration and excludes them in vitest.config.ts"
		}]

		"@n8n/engine-parity": {
			let P = _packages["@n8n/engine-parity"]
			let Services = [n8n.services.postgres]
			// Its service is the integration job's: the unit suite starts none.
			services: Services
			jobs: {
				test: services: false
				// Parity integration tests (`*.integration.test.ts`) under upstream's parity config
				// (`test:parity`), using enve's rootless Postgres (N8N_TEST_POSTGRES_URI: patches/0009).
				integration: {
					recorder:     "own_linux"
					recorded_by:  ["enact-node"]
					target_scope: _target_scope & {#dir: P.dir, #tests: [P.dir + "/src/**/*.integration.test.ts"]}
					tasks: [{
						name:    "integration"
						command: "N8N_TEST_POSTGRES_URI=\"postgresql://postgres@127.0.0.1:${ENVE_SERVICE_POSTGRES_PORT}/postgres\" VITEST_RUNNER_ARGS='--config vitest.parity.config.ts' helpers/vitest-runner.sh {relative_targets}"
						env: {
							ENACT_FOOTPRINT_SERVICES: strings.Join([for service in Services {service.name}], " ")
							NODE_OPTIONS:             "--max-old-space-size=2048"
						}
					}]
				}
			}
		}

		"@n8n/workflow-sdk": target_scope: not_run: [{
			tests:  [_packages["@n8n/workflow-sdk"].dir + "/src/codegen/codegen-roundtrip.test.ts"]
			reason: "57 real-workflow roundtrips fail against the manifest's expected warnings once the fixtures are extracted (a fresh checkout loads none at parse time and runs one test)"
		}]

		task_runner_python: {
			let Dir = "packages/@n8n/task-runner-python"
			name:             "@n8n/task-runner-python"
			title:            "n8n Python Task Runner"
			technology:       "python"
			kind:             "service"
			domain:           "execution"
			root:             Dir
			environment_file: ".enact/environments/checks/enve.cue"
			watch_paths:      [Dir + "/**"]
			depends_on:       ["root"]
			workspace_scope: include_dependencies: true
			target_scope: {
				fallback: "all"
				tests:    [Dir + "/tests/unit/test_*.py", Dir + "/tests/integration/test_*.py"]
				rules: [
					{match: [Dir + "/**/*.py"], engine: "python"},
					{match: [Dir + "/{pyproject.toml,uv.lock,.python-version,README.md}"], engine: "reach"},
				]
			}
			recorder: "trace"
			jobs: {
				lint: {
					name:      "Lint & Typecheck"
					direct:    true
					services:  false
					resources: {cpus: 1, memory_mb: 1024}
					tasks: [
						{
							name:      "Ruff format & lint"
							command:   "uv run --frozen --all-extras --group dev ruff format --check && uv run --frozen --all-extras --group dev ruff check"
							env: UV_LINK_MODE: "copy"
							unset_env: ["NODE_OPTIONS"]
						},
						{
							name:      "Typecheck (ty)"
							command:   "uv run --frozen --all-extras --group dev ty check src/"
							env: UV_LINK_MODE: "copy"
							unset_env: ["NODE_OPTIONS"]
						},
					]
				}
				test: {
					name:             "Test"
					resources:        {cpus: 1, memory_mb: 1024}
					record_resources: {cpus: 1, memory_mb: 2048}
					tasks: [{
						command:   "uv run --frozen --all-extras --group dev pytest {relative_targets}"
						env: UV_LINK_MODE: "copy"
						unset_env: ["NODE_OPTIONS"]
					}]
				}
			}
		}

		"@n8n/db": {
			let P = _packages["@n8n/db"]
			let Services = [n8n.services.postgres]
			title:           "n8n Database & Entities"
			kind:            "library"
			domain:          "backend"
			uses:            [{protocol: schema.#Protocol.Sql, target: "postgres", title: "Workflow & execution persistence"}]
			watch_paths:     [P.dir + "/**", "docs/generated/**", ".tbls.*.yml", "helpers/schema-check.sh"]
			workspace_scope: include: [P.dir, "docs/generated", ".tbls.postgres.yml", ".tbls.sqlite.yml", "packages/cli/src/services/ownership-transfer/ownership-transfer.manifest.json"]
			services:        Services
			recorded_by:     ["enact-node", "n8n-services"]
			jobs: {
				build: {
					environment_file: ".enact/environments/checks/enve.cue"
					name: "Build @n8n/db", services: false, direct: true, worker: "github"
					// Preserve the previous cold producer allocation as a workload floor.
					resources: {cpus: 4.0, memory_mb: 8192}
					outputs: {
						arch_independent: true
						paths: [
							for d in _dbBuilds {d + "/dist"},
							P.dir + "/dist/index.js",
							P.dir + "/src/migrations/sqlite/index.ts",
							P.dir + "/src/migrations/postgresdb/index.ts",
						]
						key: [
							for d in _dbBuilds {d + "/**"},
							"helpers/build-workspace-deps.sh", "helpers/pnpm-store.sh",
							"package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml",
							"tsconfig.json", "turbo.json",
						]
						exclude: ["**/*.test.ts", "**/*.spec.ts", "**/__tests__/**", "**/*.md", "**/*.stories.*", "**/test/**", "**/evaluations/**"]
					}
					tasks: [{command: "helpers/build-workspace-deps.sh --only " + strings.Join([for _, p in _packages if list.Contains(_dbBuilds, p.dir) {p.pkg}], " ")}]
				}
				schema_check: {
					name:   "Schema Check"
					recorder: "trace"
					recorded_by: ["enact-trace"]
					target_scope: {
						fallback: "all"
						tests: [P.dir + "/scripts/schema-docs.mjs"]
						rules: [
							{match: ["helpers/schema-check.sh"], action: "full_component"},
							{match: ["packages/**/*.{ts,tsx,mts,cts,js,mjs,cjs,vue}", "packages/**/package.json", "docs/generated/**", ".tbls.*.yml"], engine: "reach"},
						]
					}
					let _schemaFilter = [P.dir + "/src/migrations/**", P.dir + "/src/entities/**", P.dir + "/scripts/schema-docs.mjs", "docs/generated/sqlite-schema/**", "docs/generated/postgres-schema/**", ".tbls.sqlite.yml", ".tbls.postgres.yml"]
					tasks: [
						{
							name:    "Build @n8n/db for Schema Check"
							command: "helpers/build-workspace-deps.sh " + P.pkg
							filter:  {include: _schemaFilter, on_empty: "skip"}
							env: NODE_OPTIONS: "--max-old-space-size=2048"
						},
						{
							name:      "Verify SQLite and Postgres Schema Docs"
							command:   "helpers/schema-check.sh {relative_targets}"
							unset_env: ["CI"]
							env: NODE_OPTIONS: "--max-old-space-size=2048"
						},
					]
				}
				test: {
					environment_file: "enve.cue"
					tasks: [{
						name:    "Run Tests"
						command: _vitest
						env: {
							ENACT_FOOTPRINT_SERVICES: strings.Join([for service in Services {service.name}], " ")
							NODE_OPTIONS:             "--max-old-space-size=2048"
						}
					}]
				}
			}
		}

		cli: {
			let P = _packages.cli
			let Services = [n8n.services.postgres, n8n.services.redis]
			let _cliIncidental = ["**/.gitignore", "packages/frontend/editor-ui/package.json"]
			let _migrationScope = _target_scope & {#dir: P.dir, #tests: [P.dir + "/test/migration/**/*.test.ts"], incidental_reads: _cliIncidental}
			title:  "n8n CLI & Backend Service"
			kind:   "service"
			domain: "backend"
			uses: [
				{protocol: schema.#Protocol.Sql, target: "postgres", title: "Stores workflows, credentials & executions"},
				{protocol: schema.#Protocol.Redis, target: "redis", title: "Queue mode job coordination & cache"},
				{protocol: schema.#Protocol.Tcp, target: "@n8n/task-runner-python", title: "Dispatches Python code node tasks"},
			]
			watch_paths: [P.dir + "/**", "helpers/n8n-template-db.cjs", ".enact/environments/browser/**"]
			workspace_scope: include: [P.dir, "packages/@n8n/task-runner-python"]
			services:         Services
			service:          n8n.services.cli
			resources:        {cpus: 2.0, memory_mb: 4096}
			record_resources: {cpus: 4.0, memory_mb: 6144}
			recorded_by:      ["enact-node", "n8n-services"]
			target_scope: {
				#ignore: [
					for n, p in _packages if n != "cli" && n != "@n8n/instance-ai" {p.dir + "/**/*.{test,spec,stories}.{ts,tsx,mts,cts,js,jsx,mjs,cjs}"},
					for n, p in _packages if n != "cli" && n != "@n8n/instance-ai" {p.dir + "/**/{__tests__,__mocks__}/**"},
					"packages/@n8n/instance-ai/src/**/*.{test,spec}.{ts,tsx,mts,cts,js,jsx,mjs,cjs}",
					"packages/@n8n/instance-ai/src/**/{__tests__,__mocks__}/**",
				]
				incidental_reads: _cliIncidental
				not_run: [{
					tests: [
						P.dir + "/test/integration/commands/credentials.cmd.test.ts",
						P.dir + "/test/integration/ldap/ldap.api.test.ts",
					]
					reason: "assume single-connection SQLite test:integration timing/locks: credentials.cmd.test.ts asserts 2 DbLockService.withLock calls while PostgreSQL DbConnection.migrate() adds a 3rd; ldap.api.test.ts:381 calls getPersonalProject(memberUser) without await so beforeEach UserRepository.delete() races on PostgreSQL's pool"
				}]
				untraced: [{
					tests:  [P.dir + "/src/controllers/__tests__/e2e-coverage-windows.test.ts"]
					reason: "spawns a NODE_V8_COVERAGE child process that fails under traced Vitest runs (T17: rootCount=2 vs 1); runs untraced in CI on Node 24.22.2"
				}]
			}
			jobs: {
				lint: needs: ["build"]
				typecheck: {
					// Cold cli:typecheck peaks above 6 GiB RSS (n8n #145); give V8's 6144 MiB heap
					// 2 GiB cgroup headroom for native/turbo overhead.
					// Reuse cli:build's verified backend outputs instead of letting turbo traverse
					// packages/cli/package.json's runtime `n8n-editor-ui: workspace:*` edge.
					needs: ["build"]
					resources: {cpus: 2.0, memory_mb: 8192}
					tasks: [{env: NODE_OPTIONS: "--max-old-space-size=6144"}]
				}
				build: {
					environment_file: ".enact/environments/checks/enve.cue"
					name: "Build CLI runtime dependencies", services: false, direct: true, worker: "github", resources: {cpus: 4.0, memory_mb: 8192}
					needs: ["@n8n/db:build"]
					outputs: {
						arch_independent: true
						paths: [for d in _cliBuilds {d + "/dist"}, "packages/cli/dist/constants.js"]
						key: [for d in _cliBuilds {d + "/**"}, "helpers/build-workspace-deps.sh", "helpers/pnpm-store.sh", "package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml", "tsconfig.json", "turbo.json"]
						exclude: ["**/*.test.ts", "**/*.spec.ts", "**/__tests__/**", "**/*.md", "**/*.stories.*", "**/test/**", "**/evaluations/**"]
					}
					tasks: [{command: "helpers/build-workspace-deps.sh --only --upstream-key-file=.enact/state/outputs/-n8n-db--build.key " + strings.Join([for _, p in _packages if list.Contains(_cliBuilds, p.dir) {p.pkg}], " ")}]
				}
				test: {
					environment_file: ".enact/environments/browser/enve.cue"
					worker:           "github_2404"
					needs:            ["build"]
					pr_pass_reuse:    true
					fixture: {
						scope:   "shard"
						setup:   "helpers/vitest-runner.sh --setup-fixture {relative_targets}"
						release: "helpers/vitest-runner.sh --release-fixture"
					}
					tasks: [{
						name:    "Run Tests"
						command: _vitest
						timeout: _wholeSuiteTimeout
						env: {
							ENACT_FOOTPRINT_SERVICES: strings.Join([for service in Services {service.name}], " ")
							// The event bus's log writer runs cli's own build in a worker thread
							// (`dist/eventbus/.../message-event-bus-log-writer-worker.js` under NODE_ENV=test).
							N8N_TESTS_READ_OWN_BUILD: "1"
						}
					}]
				}
				// Migrations run one file at a time in one process (`fileParallelism: false`):
				// PostgreSQL and SQLite are two jobs of 1 cpu each, sharded side by side. A
				// recording shard traces at most 2 workers (helpers/vitest-runner.sh).
				migrate: {
					needs: ["build"]
					// Pin to free GitHub-hosted x86_64 (4c/16G) so 9 GiB recording shards never queue behind frontend:test on ibp8 (l7 caps at 8 GiB, mac1 is ARM64).
					worker:           "github"
					recorder:         "own_linux"
					recorded_by:      ["enact-node", "n8n-services"]
					shards:           4
					resources:        {cpus: 1.0, memory_mb: 4096}
					record_resources: {cpus: 2.0, memory_mb: 6144}
					target_scope:     _migrationScope
					tasks: [
						{
							name:    "migrate"
							command: "VITEST_MIGRATION=1 helpers/vitest-runner.sh {relative_targets}"
							timeout: "20m"
							env: {
								ENACT_FOOTPRINT_SERVICES: strings.Join([for service in Services {service.name}], " ")
								N8N_LOG_LEVEL:            "silent"
								DB_TYPE:                  "postgresdb"
								DB_POSTGRESDB_SCHEMA:     "alt_schema"
								DB_TABLE_PREFIX:          "test_"
							}
						},
					]
				}
				// SQLite owns a whole-command trace, distinct from PostgreSQL's per-file keys.
				// Its one script runs up to four nonempty partitions; a reached command runs all tests.
				migrate_sqlite: {
					needs: ["build"]
					// Pin to free GitHub-hosted x86_64 (4c/16G) so 12 GiB c4m12g never bottlenecks on ibp8.
					worker: "github"
					services: false
					shards: 1
					resources: {cpus: 4.0, memory_mb: 10240}
					record_resources: {cpus: 4.0, memory_mb: 10240}
					recorder: "trace"
					recorded_by: ["enact-trace"]
					target_scope: {
						fallback:         "all"
						tests:            [P.dir + "/scripts/check-migrations-sqlite.sh"]
						incidental_reads: _cliIncidental
						rules: [
							{match: [P.dir + "/scripts/check-migrations-sqlite.sh", "helpers/vitest-runner.sh"], action: "full_component"},
							{match: ["packages/**/*.{ts,tsx,mts,cts,js,mjs,cjs,vue,handlebars}", "packages/**/package.json"], engine: "reach"},
						]
					}
					tasks: [
						{
							name:    "migrate-sqlite"
							command: "scripts/check-migrations-sqlite.sh {relative_targets}"
							timeout: "20m"
							env: {
								N8N_LOG_LEVEL:       "silent"
								// Declared build need settles before this command is traced.
								N8N_WORKSPACE_DEPS_BUILT: "1"
								DB_SQLITE_POOL_SIZE: "4"
							}
						},
					]
				}
			}
		}

		playwright: {
			let P = _packages.playwright
			environment_file: ".enact/environments/playwright/enve.cue"
			title:       "n8n End-to-End Playwright Suite"
			kind:        "verification"
			domain:      "verification"
			watch_paths: [
				P.dir + "/**", ".enact/environments/playwright/**", "helpers/playwright-runner.sh", "helpers/playwright.enact.config.ts",
				"helpers/editor-chunks.mjs", "helpers/pw-spec-env.mjs", "helpers/n8n-ready.mjs",
				"helpers/native-proxy.mjs", "helpers/pw-capability.mjs",
				for r in P.reads {r},
			]
			workspace_scope: include: [P.dir, for r in P.reads {r}, "packages"]
			uses:        [{protocol: schema.#Protocol.Http, target: "proxy", title: "Local HTTP proxy for Playwright tests"}]
			shards:      14
			recorder:    "own"
			target_scope: _target_scope & {
				let _notRun = [{
					tests:  [for d in ["cli-workflows", "deployment", "evals", "infrastructure", "performance"] {P.dir + "/tests/" + d + "/**/*.spec.ts"}]
					reason: "Playwright projects other than e2e and dev-server-smoke: upstream runs them against published nightly/container images (deployment via test-deployment-cells.yml, infrastructure, performance), workflow fixtures (cli-workflows) or an LLM (evals)"
				}, {
					tests: [for s in [
						"auth/token-exchange", "settings/log-streaming/log-streaming", "settings/log-streaming/log-streaming-delivery", "workflow-reviews/required-approval", "workflow-reviews/review-round-trip",
						"type-availability-policies/credential-type-policy", "type-availability-policies/credential-type-policy-worker",
						"type-availability-policies/instance-policy-bulk", "type-availability-policies/instance-policy-focus",
						"type-availability-policies/node-type-policy",
					] {P.dir + "/tests/e2e/" + s + ".spec.ts"}]
					reason: "@licensed specs whose module starts only with an enterprise license (upstream's N8N_LICENSE_CERT/N8N_LICENSE_ACTIVATION_KEY secrets; its fork PRs run --grep-invert=@licensed): enableFeature can't start it later"
				}, {
					tests: [
						P.dir + "/tests/e2e/api/workflow-publication-service.spec.ts",
						P.dir + "/tests/e2e/agents/background-workflow-stop.spec.ts",
						P.dir + "/tests/e2e/settings/external-secrets/vault.spec.ts",
					]
					reason: "fixtures/hooks dereference n8nContainer services/mainUrls or unguarded @licensed cleanup outside container mode before local skip applies (upstream, on x86 and ARM)"
				}, {
					tests:  [P.dir + "/tests/e2e/ai/hitl-for-tools.spec.ts"]
					reason: "upstream scripts/distribute-tests.mjs QUARANTINE excludes this spec from orchestrated distribution and PR shards (34.2% flakyRate)"
				}, {
					tests: [for s in [
						"auth/oidc",
						"auth/password-reset",
						"dynamic-credentials/execution-status",
						"dynamic-credentials/external-user-trigger",
						"dynamic-credentials/form-trigger-end-user-credential-shell",
						"dynamic-credentials/mcp-trigger-credential-gate",
						"dynamic-credentials/resolver-deletion",
						"dynamic-credentials/webhook-trigger-private-credential",
						"instance-ai/instance-ai-onboarding",
						"nodes/email-send-node",
						"nodes/kafka-nodes",
						"sentry/sentry-baseline",
						"settings/community-nodes/node-api-version-guard",
						"settings/environments/promotion-environments",
						"settings/environments/source-control",
						"settings/external-secrets/aws-secrets-manager",
						"settings/external-secrets/secret-providers-connections-ui",
						"settings/external-secrets/secret-providers-connections",
						"settings/log-streaming/log-streaming-observability",
						"settings/log-streaming/log-streaming-ui-e2e",
						"source-control/pull",
						"source-control/push",
					] {P.dir + "/tests/e2e/" + s + ".spec.ts"}]
					reason: "100% of tests require non-proxy container services (keycloak, mailpit, kafka, kent, npmRegistry, gitea, localstack, observability, sandbox) that containerRequirement unconditionally skips in local mode"
				}, {
					tests: [for s in [
						"instance-ai/instance-ai-multimain",
						"instance-ai/instance-ai-out-of-credits",
						"instance-ai/instance-ai-remediation-guard",
						"push/sse-push-backend",
						"scheduling/schedule-trigger-multimain",
						"scheduling/schedule-trigger-restart",
						"workflows/editor/expressions/env-access",
					] {P.dir + "/tests/e2e/" + s + ".spec.ts"}]
					reason: "100% of tests unconditionally skip in single-main local mode (!n8nContainer or mainUrls.length < 2)"
				}, {
					tests: [for s in [
						"ai/evaluations",
						"ai/langchain-memory",
						"ai/langchain-tools",
						"app-config/nps-survey",
						"instance-ai/instance-ai-timeouts",
						"node-creator/categories",
						"workflows/editor/execution/previous-nodes",
						"workflows/editor/workflow-actions/copy-paste",
						"workflows/editor/workflow-actions/duplicate",
						"workflows/editor/workflow-actions/run",
						"workflows/editor/workflow-actions/settings",
					] {P.dir + "/tests/e2e/" + s + ".spec.ts"}]
					reason: "100% of tests in the spec are unconditionally disabled upstream via file-level test.fixme or test.skip"
				}]
				#dir:   P.dir
				#tests: [P.dir + "/tests/**/*.spec.ts"]
				#ignore: [
					P.dir + "/tests/dev-server-smoke/**/*.spec.ts",
					P.dir + "/**/*.test.{ts,mjs}",
					for g in _notRun for t in g.tests if !strings.Contains(t, "::") {t},
				]
				exclude: [P.dir + "/tests/dev-server-smoke/**/*.spec.ts"]
				#runner: [
					"helpers/playwright-runner.sh", "helpers/playwright.enact.config.ts",
					"helpers/editor-chunks.mjs", "helpers/pw-spec-env.mjs",
					"helpers/native-proxy.mjs", "helpers/pw-capability.mjs",
				]
				// Not run either: the `engine-v2:e2e` project (upstream's "E2E on engine v2", the
				// `@engine:*` specs of tests/e2e, which this suite runs on engine v1). It exists only
				// in container mode: n8n-containers starts Postgres, a main in remote engine mode and
				// an `n8n engine` container sharing its storage, and the parity fixture reads the
				// engine mode from that stack's config.
				not_run: _notRun
			}
			resources: {cpus: 4.0, memory_mb: 6144}
			jobs: {
				build: {
					environment_file: ".enact/environments/checks/enve.cue"
					name: "Build Playwright workspace dependencies", services: false, direct: true, worker: "github", resources: {cpus: 4.0, memory_mb: 8192}
					needs: ["cli:build"]
					outputs: {
						arch_independent: true
						// Every package build the suite imports or serves, not only cli's and the
						// editor's: a shard restoring these runs on them as they are.
						paths: [
							for d in _e2eBuilds if !list.Contains(_cliBuilds, d) && !list.Contains(_dbBuilds, d) {d + "/dist"},
							"packages/frontend/editor-ui/dist/index.html",
							"packages/frontend/editor-ui/dist/.enact-editor-chunks.json",
						]
						key: [
							for _, d in _packages if d.built {d.dir + "/**"},
							"helpers/build-workspace-deps.sh", "helpers/editor-chunks.mjs", "helpers/pnpm-store.sh",
							"package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml",
							"tsconfig.json", "turbo.json",
						]
						exclude: ["**/*.test.ts", "**/*.spec.ts", "**/__tests__/**", "**/*.md", "**/*.stories.*", "**/test/**", "**/evaluations/**"]
					}
					tasks: [
						{command: "helpers/build-workspace-deps.sh --only --upstream-key-file=.enact/state/outputs/cli--build.key " + strings.Join([for _, p in _packages if list.Contains(_e2eBuilds, p.dir) && !list.Contains(_cliBuilds, p.dir) && !list.Contains(_dbBuilds, p.dir) {p.pkg}], " ")},
						{name: "Index editor UI Vite chunks", command: "node helpers/editor-chunks.mjs packages/frontend/editor-ui/dist/.enact-editor-chunks.json"},
					]
				}
				lint: {
					services: false
				}
				typecheck: {
					services: false
				}
				dev_server_smoke: {
					name:             "Dev-Server Boot Smoke"
					// Pin to free GitHub-hosted x86_64 (4c/16G) so 12 GiB c4m12g recording never bottlenecks on ibp8.
					worker:           "github"
					services:         false
					needs:            ["build", "@n8n/db:build"]
					recorder:         "trace"
					record_resources: {cpus: 4.0, memory_mb: 10240}
					target_scope: _target_scope & {
						let _ed = "packages/frontend/editor-ui"
						let _vc = "packages/frontend/@n8n/frontend-vite-config"
						#dir:   P.dir
						#tests: [P.dir + "/tests/dev-server-smoke/**/*.spec.ts"]
						#runner: [
							"helpers/playwright-runner.sh",
							"helpers/pw-spec-env.mjs",
							"helpers/n8n-ready.mjs",
							_vc + "/**",
							for f in ["index.html", "package.json", "postcss.config.cjs", "tailwind.config.js", "tsconfig.json", "vite.config.mts"] {_ed + "/" + f},
							for d in ["public", "vite"] {_ed + "/" + d + "/**"},
							_ed + "/src/*.{ts,scss}",
							_ed + "/src/app/**",
							for f in [
								"core", "workflows/canvas", "workflows/components", "workflows/composables",
								"workflows/workflowHistory", "ndv", "credentials", "collaboration", "shared",
							] {_ed + "/src/features/" + f + "/**"},
						]
						#ignore: [
							P.dir + "/tests/e2e/**/*.spec.ts",
							for d in ["cli-workflows", "deployment", "evals", "infrastructure", "performance"] {P.dir + "/tests/" + d + "/**/*.spec.ts"},
							P.dir + "/**/*.test.{ts,mjs}",
							for n, p in _packages if n != "playwright" {p.dir + "/**/*.{test,spec,stories}.{ts,tsx,mts,cts,js,jsx,mjs,cjs}"},
							for n, p in _packages if n != "playwright" {p.dir + "/**/{__tests__,__mocks__}/**"},
							_ed + "/**/*.{test,spec,stories}.{ts,tsx,mts,cts,js,jsx,mjs,cjs}",
							_ed + "/**/{__tests__,__mocks__,test,tests}/**",
							_vc + "/**/*.{test,spec}.{ts,mts,js,mjs}",
							_vc + "/**/{__tests__,__mocks__,test,tests}/**",
							_ed + "/*.md",
						]
					}
					// `--trace=off`: the config's `trace: 'on'` writes and rereads trace resources
					// under test-results/ while a spec runs, which unsettles its footprint.
					tasks: [
						{
							name:      "Run dev-server smoke spec (non-default ports)"
							command:   "helpers/playwright-runner.sh --ensure-browsers && DB_TYPE=sqlite pnpm test:dev-server-smoke:alt-port --reporter=list --trace=off {relative_targets}"
							env:       DB_TYPE: "sqlite"
							unset_env: _unsetPgEnv
						},
						{
							name:      "Run dev-server smoke spec"
							command:   "DB_TYPE=sqlite pnpm test:dev-server-smoke --reporter=list --trace=off {relative_targets}"
							env:       DB_TYPE: "sqlite"
							unset_env: _unsetPgEnv
						},
					]
				}
				unit: {
					name:             "Unit Tests"
					services:         false
					environment_file: ".enact/environments/checks/enve.cue"
					recorder:         "own_linux"
					recorded_by:      ["enact-node"]
					shards:           1
					// Measured N8 canary (#212): 172 MB task / 1728 MB cgroup nonreclaim (pnpm install); 2048M -> c2m4g (2.4x headroom).
					resources:        {cpus: 2.0, memory_mb: 2048}
					record_resources: {cpus: 2.0, memory_mb: 2048}
					target_scope: _target_scope & {
						#dir:    P.dir
						#tests:  [P.dir + "/**/*.test.{ts,mjs}"]
						#ignore: [P.dir + "/tests/**/*.spec.ts"]
					}
					tasks: [{name: "Run Unit Tests", command: _vitest}]
				}
				test: {
					name:          "Test"
					needs:         ["build", "@n8n/db:build"]
					pr_pass_reuse: true
					// Keep the owned recorder within the 12 GiB carrier (10 GiB payload + 2 GiB reserve).
					record_resources: {cpus: 4.0, memory_mb: 10240}
					recorded_by: ["e2e-footprint.mjs"]
					tasks: [{
						name:      "Run Tests"
						command:   "helpers/playwright-runner.sh {relative_targets}"
						services: ["proxy"]
						// Cold footprint recording boots a fresh n8n server per spec (~60 specs/shard).
						timeout:   "75m"
						env:       DB_TYPE: "sqlite"
						unset_env: _unsetPgEnv
					}]
				}
			}
		}
	}
}
