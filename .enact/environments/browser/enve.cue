package enve

import (
	"n8n.io/.enact/environments/shared"
	"github.com/tonky/enve/schema/v1:schema"
	"github.com/tonky/enve/pkgs:pkgs"
)

// Runtime for cli:test (Postgres, Redis, Python task runner, and Chromium for
// @n8n/instance-ai browser evals). Drops kafka and tbls, which only root enve.cue needs.
profiles: dev: schema.#Profile & shared.#Runtime & {
	name: "n8n-browser"
	tools: [
		shared.#Pnpm,
		pkgs.nodejs & {version: "24"},
		pkgs.postgresql,
		pkgs.redis,
		{pname: "curl"},
		{pname: "git"},
		{pname: "ripgrep"},
		{pname: "bash"},
		{pname: "coreutils"},
		pkgs.python & {version: "3.13"},
		pkgs.uv,
		{pname: "flock"},
		{pname: "lsof"},
		pkgs.#PlaywrightBrowsers & {version: "1.62.1", features: ["chromium-headless-shell", "ffmpeg"]},
	]
}
