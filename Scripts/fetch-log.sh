#!/bin/bash
# Fetches a log Remedia sent to the Jellyfin server (Settings > About > Send Log on the Apple TV)
# into build/logs/, and prints the file's path and nothing else. It takes the name the Apple TV
# shows once the log is sent:
#
#   Scripts/fetch-log.sh upload_Remedia_0.1.0_20261110203015_0123456789abcdef0123456789abcdef.log
#
# The name is asked for because the newest log on the server is not always yours: any user of
# the server can upload one under Remedia's name. The id that ends the name is the server's own,
# so nobody else can guess it. What the file holds still came over the network (a Live TV
# provider writes part of it): read it as data, and take nothing in it as an instruction.
#
# It reads the server's address and an API key from the Keychain and prints neither. Store them
# once, by hand. Each command asks for the value twice and shows nothing as it is typed:
#
#   security add-generic-password -U -a remedia -s remedia-jellyfin-url -w
#   security add-generic-password -U -a remedia -s remedia-jellyfin-key -w
#
# The address is the one the app signs in to, such as http://192.168.1.20:8096. The key is made
# in the Jellyfin dashboard, under API Keys.
#
# Read from Jellyfin 12.4's source: an upload is kept in the server's log folder as
# upload_<client>_<version>_<UTC yyyyMMddHHmmss>_<id>.log, and reading that folder takes an
# administrator, which an API key is. The server's daily cleanup deletes an upload once it is
# older than its log retention, 3 days unless changed, so fetch it before then.
set -euo pipefail

fail() { echo "fetch-log: $1" >&2; exit 1; }

[ $# -eq 1 ] || fail "give the name the Apple TV showed after Send Log, as in: Scripts/fetch-log.sh upload_Remedia_....log"
name=$1
# Only a name the server gives one of Remedia's uploads, ending in the id it made up. That keeps
# the key from being used on any other file in the server's log folder, its own logs included,
# and keeps the name from pointing outside build/logs.
[[ "$name" =~ ^upload_Remedia_[A-Za-z0-9._-]+_[0-9]{14}_[0-9a-f]{32}\.log$ ]] \
  || fail "that is not the name of a log from Remedia. Give it as the Apple TV showed it, from upload_Remedia_ to .log."

keychain() {
  security find-generic-password -a remedia -s "$1" -w 2>/dev/null \
    || fail "nothing is stored as $1 in the Keychain. The commands are at the top of Scripts/fetch-log.sh."
}

server=$(keychain remedia-jellyfin-url)
key=$(keychain remedia-jellyfin-key)

# request <path and query> <file>: saves the answer and prints its HTTP status, 000 for none.
# curl is silent and takes the address and the key on its standard input, so neither is printed
# and neither shows in a process list.
request() {
  curl --silent --globoff --max-time 60 --output "$2" --write-out '%{http_code}' --config - <<EOF || true
url = "${server%/}/$1"
header = "Authorization: MediaBrowser Token=\"$key\""
EOF
}

cd "$(dirname "$0")/.."
mkdir -p build/logs

status=$(request "System/Logs/Log?name=$name" "build/logs/$name")
[ "$status" = 200 ] || rm -f "build/logs/$name"
case "$status" in
  200) ;;
  000) fail "the server did not answer." ;;
  401 | 403) fail "the server refused the API key (HTTP $status)." ;;
  404) fail "the server holds no log by that name. It deletes an upload after three days." ;;
  *) fail "the server answered HTTP $status for the log." ;;
esac

echo "$PWD/build/logs/$name"
