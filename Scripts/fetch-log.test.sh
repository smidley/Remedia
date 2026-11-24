#!/bin/bash
# Checks Scripts/fetch-log.sh against a stand-in Jellyfin server on this Mac and a stand-in
# `security`. It reads no real Keychain item and calls no real server.
#
#   Scripts/fetch-log.test.sh
set -uo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
server_pid=""
trap '[ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null; rm -rf "$work"' EXIT

key="test-key-0123456789abcdef"
mine="upload_Remedia_0.1.0_20261110203015_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.log"

# What the real server answers, from Jellyfin 12.4's SystemController: one file of its log
# folder by name, to an administrator.
cat > "$work/server.py" <<'EOF'
import http.server, sys, urllib.parse

KEY, ASKED = sys.argv[1], sys.argv[2]
LOGS = {
    "log_20261110.log": "the server's own log\n",
    "upload_Remedia_0.2.0_20261109101500_" + "a" * 32 + ".log": "older, from a higher version\n",
    "upload_Remedia_0.1.0_20261110203015_" + "b" * 32 + ".log": "12:00:01.000 [playback] the log that was sent\n",
    "upload_Jellyfin Web_10.0.0_20261110235959_" + "c" * 32 + ".log": "another client's, newer still\n",
    # Any user of the server can upload under Remedia's name. This one is the newest.
    "upload_Remedia_0.1.0_20261110235959_" + "d" * 32 + ".log": "planted by another user of the server\n",
}

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        with open(ASKED, "a") as asked:
            asked.write(urllib.parse.unquote(self.path) + "\n")
        if self.headers.get("Authorization") != 'MediaBrowser Token="%s"' % KEY:
            return self.answer(401, "")
        if url.path == "/jf/System/Logs/Log":
            name = urllib.parse.parse_qs(url.query).get("name", [""])[0]
            return self.answer(200, LOGS[name]) if name in LOGS else self.answer(404, "Log file not found.")
        self.answer(404, "")

    def answer(self, status, body):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body.encode())))
        self.end_headers()
        self.wfile.write(body.encode())

    def log_message(self, *args):
        pass

server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
print(server.server_address[1], flush=True)
server.serve_forever()
EOF
: > "$work/asked"
python3 "$work/server.py" "$key" "$work/asked" > "$work/port" &
server_pid=$!
for _ in $(seq 50); do [ -s "$work/port" ] && break; sleep 0.1; done
port=$(cat "$work/port")
address="127.0.0.1:$port"

# `security find-generic-password -a remedia -s <service> -w`, answering from the environment.
mkdir "$work/bin"
cat > "$work/bin/security" <<'EOF'
#!/bin/bash
service=""
while [ $# -gt 0 ]; do [ "$1" = "-s" ] && service=$2; shift; done
case "$service" in
  remedia-jellyfin-url) value=${FAKE_URL-} ;;
  remedia-jellyfin-key) value=${FAKE_KEY-} ;;
  *) value="" ;;
esac
[ -n "$value" ] || { echo "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain." >&2; exit 44; }
printf '%s\n' "$value"
EOF
chmod +x "$work/bin/security"

failures=0
check() {  # check <what> <command...>
  local what=$1; shift
  if "$@"; then echo "ok    $what"; else echo "FAIL  $what"; failures=$((failures + 1)); fi
}

run() {  # run <url> <key> [name]: leaves the exit status in $status, and out.txt and err.txt in $work
  local url=$1 secret=$2; shift 2
  FAKE_URL=$url FAKE_KEY=$secret PATH="$work/bin:$PATH" Scripts/fetch-log.sh "$@" > "$work/out.txt" 2> "$work/err.txt"
  status=$?
}
says_neither() { ! grep -q -e "$address" -e "$key" "$work/out.txt" "$work/err.txt"; }
asked_for() { grep -q -F -- "$1" "$work/asked"; }

# The log that was named: the one the Apple TV said it sent, not the newest on the server.
run "http://$address/jf/" "$key" "$mine"
path=$(cat "$work/out.txt")
check "exits 0" [ "$status" -eq 0 ]
check "prints one line" [ "$(wc -l < "$work/out.txt" | tr -d ' ')" = 1 ]
check "the line is the path of the log that was named, in build/logs" [ "$path" = "$PWD/build/logs/$mine" ]
check "the file holds what the server sent" [ "$(cat "$path" 2>/dev/null)" = "12:00:01.000 [playback] the log that was sent" ]
check "a newer log under Remedia's name is not fetched" [ -z "$(ls build/logs | grep dddddddd)" ]
check "prints neither the address nor the key" says_neither
check "writes nothing to standard error" [ ! -s "$work/err.txt" ]
rm -f "build/logs/$mine"

# No name: the newest log is not always yours, so none is picked.
run "http://$address/jf" "$key"
check "no name: exits 1" [ "$status" -eq 1 ]
check "no name: asks for the name the Apple TV showed" grep -q "the name the Apple TV showed" "$work/err.txt"
check "no name: prints no path" [ ! -s "$work/out.txt" ]

# A name that is not one the server gives Remedia's uploads: the server's own log, another
# client's upload, a path out of build/logs, an id that is too short. The server is not asked.
: > "$work/asked"
refused=0
for name in "log_20261110.log" "upload_Jellyfin Web_10.0.0_20261110235959_cccccccccccccccccccccccccccccccc.log" \
            "../../etc/passwd" "upload_Remedia_0.1.0_20261110203015_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.log/../../x.log" \
            "upload_Remedia_0.1.0_20261110203015_bbbb.log" "$mine extra"; do
  run "http://$address/jf" "$key" "$name"
  { [ "$status" -eq 1 ] && grep -q "not the name of a log from Remedia" "$work/err.txt" && [ ! -s "$work/out.txt" ]; } && refused=$((refused + 1))
done
check "a name that is not Remedia's: all six refused" [ "$refused" -eq 6 ]
check "a name that is not Remedia's: the server is not asked" [ ! -s "$work/asked" ]

# A name of the right shape that the server does not hold: mistyped, or older than three days.
gone="upload_Remedia_0.1.0_20261101080000_eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.log"
run "http://$address/jf" "$key" "$gone"
check "a log the server does not hold: exits 1" [ "$status" -eq 1 ]
check "a log the server does not hold: says so" grep -q "holds no log by that name" "$work/err.txt"
check "a log the server does not hold: leaves no file" [ ! -e "build/logs/$gone" ]

# A key the server refuses.
run "http://$address/jf" "not-the-key" "$mine"
check "a refused key: exits 1" [ "$status" -eq 1 ]
check "a refused key: says so" grep -q "refused the API key" "$work/err.txt"
check "a refused key: prints no path" [ ! -s "$work/out.txt" ]
check "a refused key: prints neither the address nor the key" says_neither

# Nothing stored in the Keychain.
run "" "$key" "$mine"
check "nothing stored: exits 1" [ "$status" -eq 1 ]
check "nothing stored: names the item" grep -q "remedia-jellyfin-url" "$work/err.txt"

# A server that does not answer.
kill "$server_pid"; wait "$server_pid" 2>/dev/null; server_pid=""
run "http://$address/jf" "$key" "$mine"
check "no answer: exits 1" [ "$status" -eq 1 ]
check "no answer: says so" grep -q "did not answer" "$work/err.txt"
check "no answer: prints neither the address nor the key" says_neither

[ "$failures" -eq 0 ] && echo "fetch-log: all checks passed" || { echo "fetch-log: $failures check(s) failed"; exit 1; }
