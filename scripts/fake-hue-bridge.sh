#!/usr/bin/env bash
# Starts a stand-in Hue bridge on this Mac, runs the encrypted connection test against it, and stops it.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source scripts/sdk.sh

folder="$(mktemp -d)"
started=()
trap 'kill "${started[@]}" 2>/dev/null || true; rm -rf "${folder}"' EXIT

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj "/CN=0017880000000000" \
    -keyout "${folder}/key.pem" -out "${folder}/cert.pem" 2>/dev/null
cat > "${folder}/bridge.py" << 'PY'
import http.server, socketserver, ssl, sys
class Bridge(http.server.BaseHTTPRequestHandler):
    def answer(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        body = b'[{"success":{"username":"app-key","clientkey":"00112233445566778899AABBCCDDEEFF"}}]'
        self.send_response(200)
        self.send_header("hue-application-id", "app-id")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    do_GET = do_POST = answer
    def log_message(self, *arguments): pass
# HTTPServer would look up this Mac's name first, which can take many seconds.
socketserver.ThreadingTCPServer.allow_reuse_address = True
server = socketserver.ThreadingTCPServer(("127.0.0.1", 18443), Bridge)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(sys.argv[1] + "/cert.pem", sys.argv[1] + "/key.pem")
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
PY
python3 "${folder}/bridge.py" "${folder}" &
started+=($!)
# Keeps standard input open, because openssl stops when it ends.
mkfifo "${folder}/input"
exec 3<>"${folder}/input"
openssl s_server -dtls1_2 -accept 127.0.0.1:12100 -nocert -psk_identity app-id -psk 00112233445566778899aabbccddeeff \
    -cipher PSK-AES128-GCM-SHA256 -quiet > "${folder}/stream.bin" 2>"${folder}/stream.log" <&3 &
started+=($!)
for _ in {1..50}; do
    if curl -sk -m 1 -o /dev/null https://127.0.0.1:18443/; then break; fi
    sleep 0.1
done

TUNN_FAKE_HUE=1 swift test "$@" --filter encryptedConnectionsWork
sleep 1
packets="$({ grep -a -o HueStream "${folder}/stream.bin" || true; } | wc -l | tr -d ' ')"
echo "The bridge received ${packets} of 20 color packets."
[[ "${packets}" -ge 15 ]]
