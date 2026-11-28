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
		concurrency: max_parallel_jobs: 64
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
				arch=$(uname -m)
				case "$arch" in
				  x86_64|aarch64) ;;
				  arm64) arch=aarch64 ;;
				  *) echo "unsupported arch: $arch" >&2; exit 1 ;;
				esac
				mkdir -p "bin/linux-${arch}"
				base="https://github.com/tonky/n8n/releases/download/enact-bin-c139e9261c9480ef"
				curl -fsSL "$base/enact-linux-${arch}" -o "bin/linux-${arch}/enact"
				curl -fsSL "$base/enve-linux-${arch}" -o "bin/linux-${arch}/enve"
				curl -fsSL "$base/enact-ebpf-loader-linux-${arch}" -o "bin/linux-${arch}/enact-ebpf-loader"
				chmod +x "bin/linux-${arch}/enact" "bin/linux-${arch}/enve" "bin/linux-${arch}/enact-ebpf-loader"
				"""
		}
		budget: {enforce: false, untraced_tests: 20, wall_minutes: 30}
		workers: {
			github: {
				// Standard x86_64 public capacity (20-VM quota_group). Public spill uses x64 only;
				// self-hosted keeps mac1 ARM64 + ibp8/l7 x64 (avoids noisy ubuntu-24.04-arm VMs).
				preset: "github-public", labels: ["ubuntu-26.04"], quota_group: "github-public"
				tier: "on_demand", available: 20, cost_per_min: 0
				// Calibrated from measured ~80s cold preparation on ubuntu-24.04.
				setup_overhead_sec: 80
				throughput:         0.75
				timeout_minutes:    90
			}
			"mac1": {
				labels:          ["self-hosted", "Linux", "ARM64", "tonky-ci"]
				host_id:         "mac1"
				tier:            "dedicated"
				available:       1
				cost_per_min:    0.010
				throughput:      1.35
				timeout_minutes: 90
				pool: {
					cpus:      16
					memory_mb: 36864
					quantization: {
						label_prefix:       "tonky-ci"
						cpu_step:           1
						memory_step_mb:     1024
						runtime_reserve_mb: 2048
						min: {cpus: 1, memory_mb: 4096}
						max: {cpus: 6, memory_mb: 13312}
						control: {cpus: 2, memory_mb: 6144}
					}
				}
			}
			"standard": {
				labels:          ["self-hosted", "Linux", "X64", "tonky-ci"]
				host_id:         "ibp8"
				tier:            "dedicated"
				available:       1
				cost_per_min:    0.010
				timeout_minutes: 90
				pool: {
					cpus:      14
					memory_mb: 28672
					quantization: {
						label_prefix:       "tonky-ci"
						cpu_step:           1
						memory_step_mb:     1024
						runtime_reserve_mb: 2048
						min: {cpus: 1, memory_mb: 4096}
						max: {cpus: 6, memory_mb: 13312}
						control: {cpus: 2, memory_mb: 6144}
					}
				}
			}
			l7: {
				// A second X64 host (16t, ~13 GiB free), up to 8c/8G allocations when idle.
				// A gate lane holding l7 drains its dispatcher to zero.
				labels: ["self-hosted", "Linux", "X64", "tonky-ci"], host_id: "l7", tier: "dedicated", available: 1, cost_per_min: 0.006, throughput: 0.95, timeout_minutes: 90
				pool: {
					cpus: 16, memory_mb: 13312
					quantization: {
						label_prefix:       "tonky-ci"
						cpu_step:           1
						memory_step_mb:     1024
						runtime_reserve_mb: 2048
						min: {cpus: 1, memory_mb: 4096}
						max: {cpus: 8, memory_mb: 8192}
						control: {cpus: 2, memory_mb: 6144}
					}
				}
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
