package enve

import (
	"list"
	"n8n.io/.enact/environments/shared"
	"github.com/tonky/enve/schema/v1:schema"
	"github.com/tonky/enve/pkgs:pkgs"
)

profiles: dev: schema.#Profile & shared.#Runtime & {
	name: "n8n-browser"
	tools: list.Concat([shared.#RuntimeTools, [
		pkgs.#PlaywrightBrowsers & {version: "1.62.1", features: ["chromium-headless-shell", "ffmpeg"]},
	]])
}
