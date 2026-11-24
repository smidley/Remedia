#!/bin/sh
# The one place that names the wrangler this service is run and published with.
WRANGLER_SEND_METRICS=false exec npx --yes wrangler@4.167.0 "$@"
