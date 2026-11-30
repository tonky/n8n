package enve

import (
	"github.com/tonky/enve/schema/v1:schema"
	"github.com/tonky/enve/pkgs:pkgs"
)

// package.json's `packageManager` pnpm, exactly (checked by tests/conformance.rs).
#Pnpm: schema.#ArchiveBuildSpec & {
	pname:   "pnpm"
	version: "12.4.2"
	src: {
		"x86_64-linux":   "https://registry.npmjs.org/@pnpm/exe.linux-x64/-/exe.linux-x64-12.4.2.tgz"
		"aarch64-linux":  "https://registry.npmjs.org/@pnpm/exe.linux-arm64/-/exe.linux-arm64-12.4.2.tgz"
		"x86_64-darwin":  "https://registry.npmjs.org/@pnpm/exe.darwin-x64/-/exe.darwin-x64-12.4.2.tgz"
		"aarch64-darwin": "https://registry.npmjs.org/@pnpm/exe.darwin-arm64/-/exe.darwin-arm64-12.4.2.tgz"
	}
	sha256: {
		"x86_64-linux":   "545b89d5c6026ac33d4c28bd3c6cc38cc050d571b35a4e69f13aad4a441af142"
		"aarch64-linux":  "c3bb8caba00f308733b0876d245e1e1f3ad656e6605f4f85dd861457267ae9f2"
		"x86_64-darwin":  "135624819b30eecad9265a45ae08de4947ee259378d81971df721e72814454a6"
		"aarch64-darwin": "74e32d56a464eca1f2b3dbfc37adb6c017eb6449c455b87be98e7fa620d315af"
	}
	installPhase: "mkdir -p \"$out/bin\" && cp pnpm \"$out/bin/\" && chmod +x \"$out/bin/pnpm\""
}

// Pinned to upstream packages/@n8n/db/scripts/schema-docs.mjs (1.94.5) so nixpkgs tbls
// bumps (e.g. 1.97.0) never drift SQLite composite-PK or Postgres relationship doc output.
#Tbls: schema.#ArchiveBuildSpec & {
	pname:   "tbls"
	version: "1.94.5"
	src: {
		"x86_64-linux":   "https://github.com/k1LoW/tbls/releases/download/v1.94.5/tbls_v1.94.5_linux_amd64.tar.gz"
		"aarch64-linux":  "https://github.com/k1LoW/tbls/releases/download/v1.94.5/tbls_v1.94.5_linux_arm64.tar.gz"
		"x86_64-darwin":  "https://github.com/k1LoW/tbls/releases/download/v1.94.5/tbls_v1.94.5_darwin_amd64.zip"
		"aarch64-darwin": "https://github.com/k1LoW/tbls/releases/download/v1.94.5/tbls_v1.94.5_darwin_arm64.zip"
	}
	sha256: {
		"x86_64-linux":   "0ee4381c65fb222c64f0dba039dc956a20097167500e2cf96fd7264249b94f79"
		"aarch64-linux":  "cf8e47fe2b5bde9b6ec919ead72667b1774a94ac3cff75f37c96d045aad50098"
		"x86_64-darwin":  "c090035eacd3452f57510c616884ed3e9e8fb2e3e5fcf883c65101a388d730ec"
		"aarch64-darwin": "da1d17f3174c9aa6ca78925f9af27588ad5c733dbddf8ff539533ab2946b3693"
	}
	installPhase: "mkdir -p \"$out/bin\" && cp tbls \"$out/bin/\" && chmod +x \"$out/bin/tbls\""
}

// Every PostgreSQL service's server flags and its n8n database, in UTC.
let _postgres = {
	command: "postgres -D \"$DATA_DIR\" -k \"$SOCKET_DIR\" -p $PORT -c shared_buffers=32MB -c work_mem=4MB -c max_connections=100 -c max_locks_per_transaction=256 -c fsync=off -c synchronous_commit=off"
	environment: {TZ: "UTC", PGTZ: "UTC"}
	lifecycle: postStart: "createdb -h 127.0.0.1 -p $PORT -U postgres n8n 2>/dev/null || true; psql -h 127.0.0.1 -p $PORT -U postgres -c \"ALTER DATABASE n8n SET timezone TO 'UTC';\" -c \"ALTER ROLE postgres SET timezone TO 'UTC';\" || true"
}

profiles: dev: schema.#Profile & #Runtime & {
	name:  "n8n-platform-dev"
	tools: #RuntimeTools
}

// Runtime tools shared by application tests; browser execution adds its own archive.
#RuntimeTools: [
	#Pnpm,
	pkgs.nodejs & {version: "24"},
	pkgs.postgresql,
	pkgs.redis,
	#Tbls,
	{pname: "curl"},
	{pname: "git"},
	{pname: "ripgrep"},
	{pname: "bash"},
	{pname: "coreutils"},
	pkgs.python & {version: "3.13"},
	pkgs.uv,
	{pname: "flock"},
	{pname: "lsof"},
	// nodes-base's Kafka integration test drives the broker's CLI (kafka-topics.sh, ...).
	pkgs.kafka,
]

// Shared service ports and application variables; tools are role-specific.
let _inRepoRoot = "root=$PWD; while [ ! -f \"$root/cue.mod/module.cue\" ] && [ \"$root\" != / ]; do root=$(dirname \"$root\"); done; cd \"$root\" && "
#Runtime: {
	services: {
		proxy: {
			package: schema.#ArchiveBuildSpec & {
				pname:   "n8n-mockserver"
				version: "5.15.0"
				src:     "https://repo.maven.apache.org/maven2/org/mock-server/mockserver-netty/5.15.0/mockserver-netty-5.15.0-shaded.jar"
				sha256:  "866bd44bfda37a3dc7d95f89c3abb34175dab5014326cd74b3e03fd023eddebf"
				installPhase: """
					set -eu
					mkdir -p "$out/share/n8n-mockserver" "$out/bin"
					cp n8n-mockserver "$out/share/n8n-mockserver/mockserver.jar"
					cat > "$out/bin/n8n-mockserver" <<'LAUNCHER'
					#!/bin/sh
					set -eu
					home="$(cd "$(dirname "$(readlink -f "$0")")/../share/n8n-mockserver" && pwd)"
					exec java -Xms128m -Xmx512m -Dmockserver.localBoundIP=127.0.0.1 -Dmockserver.proactivelyInitialiseTLS=true -Dmockserver.dynamicallyCreateCertificateAuthorityCertificate=true -Dmockserver.directoryToSaveDynamicSSLCertificate="${DATA_DIR:?managed proxy data directory required}" -jar "$home/mockserver.jar" "$@"
					LAUNCHER
					chmod 0755 "$out/bin/n8n-mockserver"
					"""
			}
			packages: [{pname: "jdk21_headless"}]
			port: 1088
			resources: {cpu: "0.5", ramMb: 768}
			command: "n8n-mockserver -serverPort $PORT -logLevel WARN"
			lifecycle: postStart: _inRepoRoot + "node helpers/native-proxy.mjs publish-ca http://127.0.0.1:$PORT \"$DATA_DIR/CertificateAuthorityCertificate.pem\""
			readinessProbe: {
				command: "curl -fsS --connect-timeout 1 --max-time 3 -X PUT http://127.0.0.1:$PORT/mockserver/status >/dev/null"
				timeout: "60s"
			}
		}
		postgres: _postgres & {name: "postgres", port: 5438}
		// nodes-base's Kafka and MySQL integration tests (n8n-containers' kafka and mysql
		// services): a KRaft broker, and the database and user its MySqlContainer creates.
		kafka: port: 9095
		mysql: {
			port: 3329
			lifecycle: postStart: "mysql -h 127.0.0.1 -P $PORT -u root -e \"CREATE DATABASE IF NOT EXISTS n8n_test\" && mysql -h 127.0.0.1 -P $PORT -u root -e \"CREATE USER IF NOT EXISTS 'n8n_user'@'%' IDENTIFIED BY 'test_password'\" && mysql -h 127.0.0.1 -P $PORT -u root -e \"GRANT ALL PRIVILEGES ON n8n_test.* TO 'n8n_user'@'%'\""
		}
		redis: {name: "redis", port: 6386}
		cli: {
			name:    "cli"
			command: "sh -c 'root=$PWD; while [ ! -f \"$root/cue.mod/module.cue\" ] && [ \"$root\" != / ]; do root=$(dirname \"$root\"); done; cd \"$root\"; mkdir -p node_modules/@n8n && for p in packages/@n8n/*; do [ -d \"$p\" ] && [ ! -e \"node_modules/@n8n/$(basename \"$p\")\" ] && ln -sfn \"$PWD/$p\" \"node_modules/@n8n/$(basename \"$p\")\"; done; helpers/build-workspace-deps.sh n8n... && exec node packages/cli/bin/n8n start'"
			port:    5678
			ports: {broker: 5679}
			dependsOn: [{service: "postgres"}, {service: "redis"}]
			environment: {
				N8N_PORT:                          "${ENVE_SERVICE_CLI_PORT}"
				N8N_RUNNERS_BROKER_PORT:           "$PORT_BROKER"
				N8N_HOST:                          "127.0.0.1"
				N8N_DIAGNOSTICS_ENABLED:           "false"
				N8N_VERSION_NOTIFICATIONS_ENABLED: "false"
				N8N_ENCRYPTION_KEY:                "e2e-test-encryption-key-n8n"
				N8N_USER_FOLDER:                   "$DATA_DIR"
				E2E_TESTS:                         "true"
			}
			readinessProbe: {
				command: "curl -s -f --connect-timeout 1 --max-time 3 http://127.0.0.1:$PORT/healthz || exit 1"
				port:    5678
				timeout: "90s"
			}
		}
	}
	environment: {
		ENACT_NATIVE_PROXY_URL:               "http://127.0.0.1:${ENVE_SERVICE_PROXY_PORT}"
		TZ:                                   "UTC"
		PGTZ:                                 "UTC"
		DATABASE_URL:                         "postgresql://postgres@127.0.0.1:${ENVE_SERVICE_POSTGRES_PORT}/postgres"
		DB_TYPE:                              "postgresdb"
		DB_POSTGRESDB_HOST:                   "127.0.0.1"
		DB_POSTGRESDB_PORT:                   "${ENVE_SERVICE_POSTGRES_PORT}"
		DB_POSTGRESDB_DATABASE:               "n8n"
		DB_POSTGRESDB_USER:                   "postgres"
		DB_POSTGRESDB_PASSWORD:               ""
		PGUSER:                               "postgres"
		PGDATABASE:                           "n8n"
		QUEUE_BULL_REDIS_HOST:                "127.0.0.1"
		QUEUE_BULL_REDIS_PORT:                "${ENVE_SERVICE_REDIS_PORT}"
		N8N_TEST_REDIS_HOST:                  "127.0.0.1"
		N8N_TEST_REDIS_PORT:                  "${ENVE_SERVICE_REDIS_PORT}"
		N8N_TEST_KAFKA_BROKER:                "127.0.0.1:${ENVE_SERVICE_KAFKA_PORT}"
		N8N_TEST_MYSQL_HOST:                  "127.0.0.1"
		N8N_TEST_MYSQL_PORT:                  "${ENVE_SERVICE_MYSQL_PORT}"
		N8N_TEST_MYSQL_DATABASE:              "n8n_test"
		N8N_TEST_MYSQL_USER:                  "n8n_user"
		N8N_TEST_MYSQL_PASSWORD:              "test_password"
		TESTCONTAINERS_ENABLED:               "false"
		COREPACK_ENABLE_DOWNLOAD_PROMPT:      "0"
		PNPM_MANAGE_PACKAGE_MANAGER_VERSIONS: "false"
		PYTHONNOUSERSITE:                     "1"
		UV_PYTHON_PREFERENCE:                 "only-system"
		UV_PYTHON_DOWNLOADS:                  "never"
	}
}
