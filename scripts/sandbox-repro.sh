#!/usr/bin/env bash
# Usage: sandbox-repro.sh <near-sandbox-bin> <wasm> <port> <method...>
# Starts a fresh local NEAR sandbox, deploys <wasm> to test.near, calls each method.
# Needs near-cli-rs (set NEAR=/path/to/near if not on PATH), curl, python3.
# Adds a [network_connection.sbx<port>] entry to the near-cli config.
set -u
BIN=$1; WASM=$2; PORT=$3; shift 3
NEAR=${NEAR:-near}
HOME_DIR=$(mktemp -d); NET=sbx$PORT
"$BIN" --home "$HOME_DIR" init >/dev/null 2>&1
"$BIN" --home "$HOME_DIR" run --rpc-addr 127.0.0.1:$PORT --network-addr 127.0.0.1:$((PORT+1)) >"$HOME_DIR/node.log" 2>&1 &
PID=$!; trap 'kill $PID 2>/dev/null; wait $PID 2>/dev/null; rm -rf "$HOME_DIR"' EXIT
for _ in $(seq 60); do curl -sf -o /dev/null http://127.0.0.1:$PORT/status && break; sleep 1; done
curl -s http://127.0.0.1:$PORT/status | python3 -c 'import json,sys;d=json.load(sys.stdin);print("node",d["version"]["version"],"protocol",d["protocol_version"])'
sed 's/secret_key/private_key/' "$HOME_DIR/validator_key.json" >"$HOME_DIR/test.near.json"
CFG="$HOME/Library/Application Support/near-cli/config.toml"; [ -f "$CFG" ] || CFG="$HOME/.config/near-cli/config.toml"
grep -q "network_connection.$NET\]" "$CFG" || printf '\n[network_connection.%s]\nnetwork_name = "localnet"\nrpc_url = "http://127.0.0.1:%s/"\nwallet_url = "http://127.0.0.1/"\nexplorer_transaction_url = "http://127.0.0.1/"\n' $NET $PORT >>"$CFG"
sleep 3
echo "--- deploy $(basename "$WASM")"
"$NEAR" contract deploy test.near use-file "$WASM" without-init-call network-config $NET \
  sign-with-access-key-file "$HOME_DIR/test.near.json" send 2>&1 | grep -vE '^\s*$' | tail -15
for m in "$@"; do
  echo "--- call $m"
  "$NEAR" contract call-function as-transaction test.near "$m" json-args '{}' prepaid-gas '100 Tgas' attached-deposit '0 NEAR' \
    sign-as test.near network-config $NET sign-with-access-key-file "$HOME_DIR/test.near.json" send 2>&1 | grep -vE '^\s*$' | tail -12
done
