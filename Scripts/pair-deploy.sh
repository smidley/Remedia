#!/bin/sh
# Publishes the pairing service and its page. Only the maintainer publishes, and only after the
# privacy page's part about it is live: docs-site/drafts/privacy-pairing.html says what to do.
set -eu
cd "$(dirname "$0")/.."
grep -q 'id="pairing"' docs-site/public/privacy.html || { echo "The privacy page has no part on pairing yet. See docs-site/drafts/privacy-pairing.html."; exit 1; }
python3 Scripts/pair-site.py
(cd pair-site && node --test "test/unit/*.test.js")
(cd pair-site && lockf -k /tmp/remedia-tests.lock node --test --test-concurrency=1 "test/live/*.test.js")
(cd pair-site && sh wrangler.sh deploy)
python3 Scripts/pair-site.py --live || { echo "The service is published. Each line above is something that is not served as it is here."; exit 1; }
