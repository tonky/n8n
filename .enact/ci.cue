package n8n

import (
	"list"
	"enact.dev/schema"
	"n8n.io:enve"
)

let J = pipeline.#jobs

// Keep heavy (>4 GiB RAM), build-dependent (`needs: ["build"]`), full-repo-cone, and
// Python lint/typecheck jobs in the matrix stage so `Stage: Preflight` stays lightweight
// and packs standard JS/TS `lint` + `typecheck` jobs onto a single checks-env VM.
let _matrixLint = {
	"workspace-lint":           true
	"cli":                      true
	"frontend":                 true
	"nodes-base":               true
	"@n8n/n8n-nodes-langchain": true
	"@n8n/task-runner-python":  true
	"@n8n/code-health":         true
	"playwright":               true
}
let _matrixTypecheck = _matrixLint & {
	"@n8n/performance": true
}

_preflightStage: {
	name: "preflight"
	select: list.Concat([
		[for n, p in _packages if _matrixLint[n] == _|_ && p.lint {
			component: n, job: J.lint
		}],
		[for n, p in _packages if _matrixTypecheck[n] == _|_ && p.typecheck {
			component: n, job: J.typecheck
		}],
	])
	fail_fast: true
	services:  "disabled"
}

_testStage: {
	name:   "test"
	matrix: true
	select: list.Concat([
		[J.schema_check, J.test, J.unit, J.migrate, J.migrate_sqlite, J.integration, J.dev_server_smoke],
		[for name, _ in _matrixLint {component: name, job: J.lint}],
		[for name, _ in _matrixTypecheck if name != "workspace-lint" {component: name, job: J.typecheck}],
	])
	fail_fast: false
	services:  "on_demand"
}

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
		plan_artifact:  true
		soft_placement: {fallback_seconds: 15, ranked_fallback: true, weight_by_planned_host: true}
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
			dest:   "job_local"
			inputs: [".enact/ci.cue"]
			fetch: """
				set -euo pipefail
				case "$(uname -m)" in
				  aarch64|arm64)
				    P=linux-aarch64
				    S_enact="8b14802068f40ca5d508c8cff98cc6a6aadd9cdd06b42eac1f9968402397e377"
				    S_enve="9dbb6bac081c80b786738bc586142969dfbca34e7d073487386f75ff862dcf1e"
				    S_loader="d8423337e403c7178c8e3aac1331fe32a88113d68388c167f3ed822bce885028"
				    ;;
				  *)
				    P=linux-x86_64
				    S_enact="69d559ec7c2860f060cc071a651f40c7f03fa7830689181a19f4b8efb332b5b7"
				    S_enve="485f6451b6ebdeed4fc5fb977aba43df036553cb8581bdac00072f9493a2bfb4"
				    S_loader="7639da42920f85a3c3b20378a02acfe0192dc3dbfe648a72afc44ed9a8ca4330"
				    ;;
				esac
				tag="enact-bin-8a07bb9856816a66-cb-9c566929b171"
				base="https://github.com/tonky/n8n/releases/download/$tag"
				dest="${ENACT_BINARIES_DIR:?}/$P"
				mkdir -p "$dest"
				verify_bins() {
				  local d="$1"
				  printf '%s  %s
%s  %s
%s  %s
' "$S_enact" "$d/enact" "$S_enve" "$d/enve" "$S_loader" "$d/enact-ebpf-loader" | sha256sum -c --quiet -
				}
				if [ -n "${ENACT_HOST_CACHE:-}" ] && [ -d "$ENACT_HOST_CACHE" ]; then
				  cdir="$ENACT_HOST_CACHE/shared/enact-bin/$tag/$P"
				  mkdir -p "$cdir"
				  (
				    flock -x 9
				    if [ ! -f "$cdir/.complete" ] || ! verify_bins "$cdir"; then
				      rm -f "$cdir/.complete"
				      curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 "$base/enact-$P"             -o "$cdir/enact.tmp"
				      curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 "$base/enve-$P"              -o "$cdir/enve.tmp"
				      curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 "$base/enact-ebpf-loader-$P" -o "$cdir/enact-ebpf-loader.tmp"
				      chmod +x "$cdir/enact.tmp" "$cdir/enve.tmp" "$cdir/enact-ebpf-loader.tmp"
				      mv -f "$cdir/enact.tmp"             "$cdir/enact"
				      mv -f "$cdir/enve.tmp"              "$cdir/enve"
				      mv -f "$cdir/enact-ebpf-loader.tmp" "$cdir/enact-ebpf-loader"
				      verify_bins "$cdir"
				      touch "$cdir/.complete"
				    fi
				  ) 9>"$cdir/.lock"
				  cp -p "$cdir/enact" "$cdir/enve" "$cdir/enact-ebpf-loader" "$dest/"
				else
				  curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 "$base/enact-$P"             -o "$dest/enact"
				  curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 "$base/enve-$P"              -o "$dest/enve"
				  curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 "$base/enact-ebpf-loader-$P" -o "$dest/enact-ebpf-loader"
				  chmod +x "$dest/enact" "$dest/enve" "$dest/enact-ebpf-loader"
				fi
				verify_bins "$dest"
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
			github_2404: {
				// Narrow Ubuntu 24.04 hosted pool for cli:test only: simple-git .env() strips PATH and falls back to host /usr/bin/git (671/672/673).
				preset: "github-public", labels: ["ubuntu-24.04"], quota_group: "github-public"
				tier: "on_demand", available: 20, cost_per_min: 0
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
				throughput:      1.6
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
				labels: ["self-hosted", "Linux", "X64", "tonky-ci"], host_id: "l7", tier: "dedicated", available: 1, cost_per_min: 0.006, throughput: 1.35, timeout_minutes: 90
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
			stages: [_preflightStage, _testStage]
		}
		local: {
			services: "on_demand"
			stages:   [{name: "dev", select: [J.test, J.unit, J.migrate, J.migrate_sqlite, J.integration, J.dev_server_smoke]}]
		}
	}
}
