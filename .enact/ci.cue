package n8n

import (
	"enact.dev/schema"
	"n8n.io:enve"
)

let J = pipeline.#jobs

n8n: services: enve.profiles.dev.services & {
	postgres: enact: kind: "postgres"
	redis: enact: kind:    "redis"
	kafka: enact: kind:    "kafka"
	mysql: enact: kind:    "mysql"
	cli: enact: kind:      "http"
	proxy: {name: "proxy", enact: kind: "http"}
}

pipeline: schema.#Pipeline & {
	services: n8n.services
	// Local runs need --memory 8GiB for this Node heap and native tools.
	env: NODE_OPTIONS: "--max-old-space-size=6144"
	toolchain: node: {
		package_manager: "pnpm"
		env: {ELECTRON_SKIP_BINARY_DOWNLOAD: "1", GITHUB_TOKEN: "", npm_config_build_from_source: "false"}
	}
	ci: {
		gate:           true
		soft_placement: {fallback_seconds: 15}
		scheduler: {makespan_tolerance: 1.05}
		history: {workflow: ".github/workflows/enact-ci.yml"}
		rerun: {labels: ["rerun", "showcase"], branch_prefixes: ["proof/", "showcase/proof/"]}
		allow_broad: branch_prefixes: ["mirror-broad/", "proof/", "showcase/proof/"]
		concurrency: max_parallel_jobs: 20
		remote_cache: {
			secrets: {
				bucket:                 "R2_BUCKET"
				access_key_id:          "R2_ACCESS_KEY_ID"
				secret_access_key:      "R2_SECRET_ACCESS_KEY"
				read_access_key_id:     "R2_READ_ACCESS_KEY_ID"
				read_secret_access_key: "R2_READ_SECRET_ACCESS_KEY"
			}
			public_url: "https://n8n-cache.tonky.dev"
			public_key: "enve-r2-1:ckHPTeWVef6mba+1AwWHjKYCsUWKPfP9IXPm5YXNoHg="
			repo:       "tonky/n8n"
			branch:     "enact"
		}
		binaries: {
			inputs: [".enact/ci.cue"]
			fetch: """
				set -euo pipefail
				mkdir -p bin/linux-x86_64
				base="https://github.com/tonky/n8n/releases/download/enact-bin-c139e9261c9480ef"
				curl -fsSL "$base/enact-linux-x86_64" -o bin/linux-x86_64/enact
				curl -fsSL "$base/enve-linux-x86_64" -o bin/linux-x86_64/enve
				curl -fsSL "$base/enact-ebpf-loader-linux-x86_64" -o bin/linux-x86_64/enact-ebpf-loader
				chmod +x bin/linux-x86_64/enact bin/linux-x86_64/enve bin/linux-x86_64/enact-ebpf-loader
				"""
		}
		budget: {enforce: false, untraced_tests: 20, wall_minutes: 30}
		workers: {
			standard: {
				// Standard public-repository capacity; the quota is shared across images.
				preset: "github-public", labels: ["ubuntu-26.04"]
				tier: "on_demand", available: 20, cost_per_min: 0
				// Calibrated from measured ~99s cold preparation on ubuntu-24.04.
				setup_overhead_sec: 80
				timeout_minutes:    90
			}
		}
	}
	workflows: {
		ci: {
			layout: "staged", services: "on_demand"
			concurrency: {scope: "branch", cancel_in_progress: true}
			triggers: {
				pull_request: branches: ["enact"]
			}
			stages: [{
				name: "test", matrix: true
				select: [J.lint, J.typecheck, J.schema_check, J.test, J.migrate, J.migrate_sqlite, J.integration, J.dev_server_smoke]
				fail_fast: false, services: "on_demand"
			}]
		}
		local: {
			services: "on_demand"
			stages:   [{name: "dev", select: [J.test, J.migrate, J.migrate_sqlite, J.integration, J.dev_server_smoke]}]
		}
	}
}
