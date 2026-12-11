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
		[for name, _ in _matrixTypecheck if name != "workspace-lint" && name != "@n8n/task-runner-python" {component: name, job: J.typecheck}],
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
		gate:                true
		plan_artifact:       true
		publish_environment: "enact-publisher"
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
				    S_enact="ac5693a5bbcb16b3ca6796c88fc05ba51cf0d44e7b643c505530d5cc80473cb8"
				    S_enve="9dbb6bac081c80b786738bc586142969dfbca34e7d073487386f75ff862dcf1e"
				    S_loader="9f1fe1ab2285068a3ab8ff190d5c765ebb1fb561d966854329e94006faf70c12"
				    ;;
				  *)
				    P=linux-x86_64
				    S_enact="6b7907ca07b0573385e89a979abf266ffa6153e1adea48595c3ef0b906461675"
				    S_enve="485f6451b6ebdeed4fc5fb977aba43df036553cb8581bdac00072f9493a2bfb4"
				    S_loader="7092905f3ce00245ca8ed8e0a12de307167293b78a8fe7580075f4687f67d927"
				    ;;
				esac
				tag="enact-bin-3a0ee04d54aaf23b-cb-e21ae1a1dc65"
				base="https://github.com/tonky/n8n/releases/download/$tag"
				dest="${ENACT_BINARIES_DIR:?}/$P"
				mkdir -p "$dest"
				bins=(enact enve enact-ebpf-loader)
				verify_bins() {
				  local d="$1" s="${2:-}"
				  printf '%s  %s
%s  %s
%s  %s
' "$S_enact" "$d/enact$s" "$S_enve" "$d/enve$s" "$S_loader" "$d/enact-ebpf-loader$s" | sha256sum -c --quiet -
				}
				dl() { for b in "${bins[@]}"; do curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 "$base/$b-$P" -o "$1/$b$2"; done; }
				if [ -n "${ENACT_HOST_CACHE:-}" ] && [ -d "$ENACT_HOST_CACHE" ]; then
				  cdir="$ENACT_HOST_CACHE/shared/enact-bin/$tag/$P"
				  mkdir -p "$cdir"
				  (
				    flock -x 9
				    trap 'rm -f "$cdir"/*.tmp.$$' EXIT
				    if [ ! -f "$cdir/.complete" ] || ! verify_bins "$cdir"; then
				      rm -f "$cdir/.complete"
				      dl "$cdir" ".tmp.$$"
				      verify_bins "$cdir" ".tmp.$$"
				      for b in "${bins[@]}"; do chmod +x "$cdir/$b.tmp.$$" && mv -f "$cdir/$b.tmp.$$" "$cdir/$b"; done
				      touch "$cdir/.complete"
				    fi
				    cp -p "$cdir/enact" "$cdir/enve" "$cdir/enact-ebpf-loader" "$dest/"
				  ) 9>"$cdir/.lock"
				else
				  dl "$dest" "" && chmod +x "$dest/enact" "$dest/enve" "$dest/enact-ebpf-loader"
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
