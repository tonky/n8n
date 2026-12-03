package enve

import (
	"n8n.io/.enact/environments/shared"
	"github.com/tonky/enve/schema/v1:schema"
	"github.com/tonky/enve/pkgs:pkgs"
)

// The installer and static jobs share exact Node, pnpm and Python identities.
// Services remain declared for port expansion, but their packages are inactive.
profiles: dev: schema.#Profile & shared.#Runtime & {
	name: "n8n-checks"
	tools: [
		shared.#Pnpm,
		pkgs.nodejs & {version: "24"},
		pkgs.python & {version: "3.13"},
		pkgs.uv,
		{pname: "curl"},
		{pname: "ripgrep"},
		{pname: "bash"},
		{pname: "coreutils"},
		{pname: "flock"},
	]
}
