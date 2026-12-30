#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export EASYMESH_SOURCE_ONLY=1
source "$repo_root/easymesh"
test_root=$(mktemp -d "${TMPDIR:-/tmp}/behify-mesh-edit.XXXXXX")
trap 'rm -rf -- "$test_root"' EXIT
MESH_CONFIG_DIR="$test_root/mesh"
MESH_ENV_FILE="$MESH_CONFIG_DIR/mesh.env"
MESH_CORE_CONFIG="$MESH_CONFIG_DIR/easytier.toml"
SERVICE_FILE="$test_root/easymesh.service"
mkdir -m 0700 "$MESH_CONFIG_DIR"

IP_ADDRESS=10.144.144.1
PEER_ARGUMENTS='--peers udp://192.0.2.1:2090 tcp://[2001:db8::2]:443'
HOSTNAME=server-1
NETWORK_SECRET=OriginalMarker-123
DEFAULT_PROTOCOL=udp
LISTENERS='--listeners udp://[::]:2090 udp://0.0.0.0:2090'
MULTI_THREAD_OPTION=--multi-thread
ENCRYPTION_OPTION=--disable-encryption
IPV6_OPTION=--disable-ipv6
write_mesh_environment "$MESH_ENV_FILE"
write_mesh_core_config "$MESH_CORE_CONFIG"
write_mesh_service "$SERVICE_FILE"
cp "$MESH_ENV_FILE" "$test_root/before"
cp "$SERVICE_FILE" "$test_root/service"
cp "$MESH_CORE_CONFIG" "$test_root/config"

mock_state=active
sleep() { :; }
systemctl() {
    echo "$*" >> "$test_root/calls"
    case "$1" in
        is-active)
            if [[ "$2" == --quiet && -f "$test_root/exit-after-start" ]] && ! cmp -s "$test_root/before" "$MESH_ENV_FILE"; then
                return 3
            fi
            [[ "$2" == --quiet ]] || echo "$mock_state"
            [[ "$mock_state" == active ]] || return 3 ;;
        restart)
            if [[ -f "$test_root/fail" ]] && ! cmp -s "$test_root/before" "$MESH_ENV_FILE"; then
                return 1
            fi ;;
        *) return 1 ;;
    esac
}
EASY_CORE=mock_core
mock_core() {
    echo "$*" >> "$test_root/argv"
    [[ -n "$EASYMESH_NETWORK_SECRET" && "$*" == *--check-config* && ! -f "$test_root/invalid" ]]
}
generate_random_secret() { echo 0123456789abcdef0123456789abcdef; }

edit() {
    printf '%s\n' "$@" > "$test_root/input"
    edit_mesh_configuration < "$test_root/input" >> "$test_root/output" 2>&1
}

# Returning to the original values and declining an apply must skip activation.
edit 1 e 1 '' '' '' '' 2 '' 3 '' 4 '' 5 '' '' 6 '' 7 '' 8 '' 9
edit 3 changed 0
edit 3 changed 9 ''
edit 6 n '' 9
edit 4 y 'short' 9
edit 4 y '' 9 n
: > "$test_root/output"
edit 1 a 192.0.2.1 2090 udp a 'bad;id' 42 ws a bad 65536 udp a test 1 ftp '' 9
cmp "$MESH_ENV_FILE" "$test_root/before"
[[ ! -e "$test_root/calls" && ! -e "$MESH_CONFIG_DIR/backups" ]]
grep -q 'Invalid or duplicate peer' "$test_root/output"
edit 1 a 192.0.2.3 '21 tcp://edge.example:22' tcp a 2001:0db8::2 443 tcp '' 9
edit 2 '10.1.1.1 --peers' 3 '$(id)' 5 udp 'udp://[::]:0' 9
cmp "$MESH_ENV_FILE" "$test_root/before"
[[ ! -e "$test_root/calls" ]]

edit 1 e 1 198.51.100.8 443 wss a iran.example 1234 tcp '' 9 y
grep -Fxq 'EASYMESH_PEERS="--peers wss://198.51.100.8:443 tcp://[2001:db8::2]:443 tcp://iran.example:1234"' "$MESH_ENV_FILE"
diff <(grep -v '^EASYMESH_PEERS=' "$test_root/before") <(grep -v '^EASYMESH_PEERS=' "$MESH_ENV_FILE")
cmp "$test_root/before" "$MESH_CONFIG_DIR"/backups/*/mesh.env
[[ "$(stat -c %a "$MESH_CONFIG_DIR"/backups/*)" == 700 ]]
[[ "$(stat -c %a "$MESH_CONFIG_DIR"/backups/*/mesh.env)" == 600 ]]
[[ "$(grep -c '^restart ' "$test_root/calls")" == 1 ]]

edit 1 d 3 d 2 d 1 '' 9 yes
grep -Fxq 'EASYMESH_PEERS=""' "$MESH_ENV_FILE"
grep -Fxq "EASYMESH_LISTENERS=\"$LISTENERS\"" "$MESH_ENV_FILE"
mock_state=inactive
: > "$test_root/calls"
edit 1 a 2001:db8::1 2080 ws '' 2 10.1.1.2 3 edge-1 5 tcp tcp://127.0.0.1:29999 6 y 7 n 8 y 9 y
grep -Fxq 'EASYMESH_PEERS="--peers ws://[2001:db8::1]:2080"' "$MESH_ENV_FILE"
grep -Fxq 'EASYMESH_IP="10.1.1.2"' "$MESH_ENV_FILE"
grep -Fxq 'EASYMESH_HOSTNAME="edge-1"' "$MESH_ENV_FILE"
grep -Fxq 'EASYMESH_DEFAULT_PROTOCOL="tcp"' "$MESH_ENV_FILE"
grep -Fxq 'EASYMESH_LISTENERS="--listeners tcp://127.0.0.1:29999"' "$MESH_ENV_FILE"
for flag in ENCRYPTION MULTI_THREAD IPV6; do
    grep -Fxq "EASYMESH_$flag=\"\"" "$MESH_ENV_FILE"
done
edit 4 y CustomMarker-456 9 y
grep -Fxq 'EASYMESH_NETWORK_SECRET="CustomMarker-456"' "$MESH_ENV_FILE"
grep -q 'disconnect' "$test_root/output"
[[ "$(grep -c '0123456789abcdef0123456789abcdef' "$test_root/output")" == 1 ]]
if grep -E 'OriginalMarker|CustomMarker' "$test_root/output" "$test_root/argv" "$test_root/calls" "$SERVICE_FILE" "$MESH_CORE_CONFIG"; then
    exit 1
fi
[[ "$(grep -vc '^is-active ' "$test_root/calls")" == 0 ]]
cmp "$test_root/service" "$SERVICE_FILE"
cmp "$test_root/config" "$MESH_CORE_CONFIG"

mock_state=active
cp "$MESH_ENV_FILE" "$test_root/before"
: > "$test_root/calls"
touch "$test_root/invalid"
if edit 3 invalid-core 9 y; then exit 1; fi
cmp "$test_root/before" "$MESH_ENV_FILE"
[[ ! -s "$test_root/calls" ]]
rm "$test_root/invalid"
(
    backup_mesh_configuration() { return 1; }
    if edit 3 backup-failure 9 y; then exit 1; fi
)
cmp "$test_root/before" "$MESH_ENV_FILE"
[[ ! -s "$test_root/calls" ]]
touch "$test_root/fail"
if edit 3 startup-failure 9 y; then exit 1; fi
cmp "$test_root/before" "$MESH_ENV_FILE"
[[ "$(grep -c '^restart ' "$test_root/calls")" == 2 ]]
rm "$test_root/fail"
touch "$test_root/exit-after-start"
if edit 3 delayed-exit 9 y; then exit 1; fi
cmp "$test_root/before" "$MESH_ENV_FILE"
[[ "$(grep -c '^restart ' "$test_root/calls")" == 4 ]]
grep -q 'Previous mesh configuration restored' "$test_root/output"
[[ "$(stat -c %a "$MESH_ENV_FILE")" == 600 && "$(stat -c %a "$MESH_CORE_CONFIG")" == 600 ]]
[[ -z "$(find "$MESH_CONFIG_DIR" -name '.mesh-edit.*' -print -quit)" ]]

sed 's/^EASYMESH_HOSTNAME=.*/EASYMESH_HOSTNAME="$(touch injected)"/' "$test_root/before" > "$MESH_ENV_FILE"
cd "$test_root"
if edit 9 y; then exit 1; fi
[[ ! -e "$test_root/injected" ]]
cp "$test_root/before" "$MESH_ENV_FILE"
printf 'EASYMESH_HOSTNAME="duplicate"\n' >> "$MESH_ENV_FILE"
if edit 9 y; then exit 1; fi
mv "$MESH_ENV_FILE" "$test_root/replaced"
ln -s "$test_root/before" "$MESH_ENV_FILE"
if edit 9 y; then exit 1; fi
echo 'Mesh editor regression checks passed.'
