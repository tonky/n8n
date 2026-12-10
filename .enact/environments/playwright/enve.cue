package enve

import (
	"n8n.io/.enact/environments/shared"
	"github.com/tonky/enve/schema/v1:schema"
	"github.com/tonky/enve/pkgs:pkgs"
)

// Slim runtime for Playwright E2E and dev-server-smoke jobs: Node, pnpm, Chromium browsers,
// and basic POSIX utilities. Services remain declared via shared.#Runtime (proxy pulls
// n8n-mockserver + jdk21_headless only when started).
profiles: dev: schema.#Profile & shared.#Runtime & {
	name: "n8n-playwright"
	tools: [
		shared.#Pnpm,
		pkgs.nodejs & {version: "24"},
		pkgs.python & {version: "3.13"},
		pkgs.#PlaywrightBrowsers & {version: "1.62.1", features: ["chromium-headless-shell", "ffmpeg"]},
		{pname: "curl"},
		{pname: "ripgrep"},
		{pname: "bash"},
		{pname: "coreutils"},
		{pname: "flock"},
		{pname: "lsof"},
	]
}
