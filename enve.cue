package enve

import (
	"n8n.io/.enact/environments/shared"
	"github.com/tonky/enve/schema/v1:schema"
)

profiles: dev: schema.#Profile & shared.#Runtime & {
	name:  "n8n-platform-dev"
	tools: shared.#RuntimeTools
}
