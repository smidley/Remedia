#!/bin/sh
# Publishes docs-site/ to https://docs.remediatv.com.
# It checks the pages and the search box first and stops on a fault. The Cloudflare login is wrangler's own
# (`npx wrangler@4 login`); no key is kept in the repository.
# Last it reads the site back as a browser asks for it, and exits 1 when a file is not served
# as it is here. Right after a deploy that can be the new files still on their way: run
# `python3 Scripts/docs-site.py --live` again before believing it.
set -eu
cd "$(dirname "$0")/.."
python3 Scripts/docs-site.py --trial
node --test docs-site/test/search.test.js >/dev/null || { echo "The search box's tests fail: node --test docs-site/test/search.test.js"; exit 1; }
python3 Scripts/docs-site.py
(cd docs-site && npx --yes wrangler@4 deploy)
python3 Scripts/docs-site.py --live || { echo "The pages are published. Each line above is a file that a browser is not served as it is here."; exit 1; }
