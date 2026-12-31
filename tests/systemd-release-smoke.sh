#!/usr/bin/env bash

set -Eeuo pipefail

archive="${1:?architecture package is required}"
architecture="${2:?architecture is required}"
service_file=/etc/systemd/system/easymesh.service
runtime_dir=/root/easytier
install_dir=/opt/behify-easymesh
backup_dir=/opt/behify-easymesh-backups
command_path=/usr/local/bin/easymesh
mesh_config_dir=/etc/behify-easymesh
mesh_env_file=$mesh_config_dir/mesh.env
mesh_core_config=$mesh_config_dir/easytier.toml
secret_marker=BehifyRc2NativeSecretMarker
work_dir=""
resources_created=0

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

cleanup() {
    set +e
    if [[ "$resources_created" == "1" ]]; then
        systemctl stop easymesh.service >/dev/null 2>&1 || true
        systemctl disable easymesh.service >/dev/null 2>&1 || true
        rm -f -- "$service_file"
        systemctl daemon-reload >/dev/null 2>&1 || true
        [[ ! -L "$command_path" || "$(readlink "$command_path")" != '/opt/behify-easymesh/easymesh' ]] || rm -f -- "$command_path"
        rm -rf -- "$runtime_dir" "$install_dir" "$backup_dir" "$mesh_config_dir"
    fi
    [[ -z "$work_dir" || ! -d "$work_dir" ]] || rm -rf -- "$work_dir"
}
trap cleanup EXIT

[[ $EUID -eq 0 ]] || die "Run this disposable-host test as root."
[[ "$(uname -s)" == "Linux" ]] || die "This test requires Linux."
case "$(uname -m):$architecture" in
    x86_64:x86_64|amd64:x86_64|aarch64:aarch64|arm64:aarch64) ;;
    *) die "Runner architecture $(uname -m) does not match $architecture." ;;
esac
systemctl show --property=Version >/dev/null 2>&1 || die "A running systemd instance is required."
for path in "$service_file" "$runtime_dir" "$install_dir" "$backup_dir" "$command_path" "$mesh_config_dir"; do
    [[ ! -e "$path" && ! -L "$path" ]] || die "Disposable runner path is not clean: $path"
done

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/behify-systemd-smoke.XXXXXX")
tar -xzf "$archive" -C "$work_dir"
package_dir=$(find "$work_dir" -mindepth 1 -maxdepth 1 -type d -name 'behify-easymesh-*' -print -quit)
[[ -n "$package_dir" ]] || die "Package directory was not extracted."
resources_created=1

EASYMESH_OFFLINE=1 bash "$package_dir/install.sh"
"$runtime_dir/easytier-core" --version | grep -Fq '2.7.2'
"$runtime_dir/easytier-cli" --version | grep -Fq '2.7.2'
[[ -L "$command_path" && "$(readlink "$command_path")" == '/opt/behify-easymesh/easymesh' ]]

write_fake_runtime() {
    # Replace the fixture binaries without truncating a still-mapped executable.
    rm -f -- "$runtime_dir/easytier-core" "$runtime_dir/easytier-cli"
    cat > "$runtime_dir/easytier-core" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
    printf 'easytier-core 9.9.9-ci\n'
    exit 0
fi
while :; do sleep 60; done
EOF
    cat > "$runtime_dir/easytier-cli" <<'EOF'
#!/usr/bin/env bash
printf 'easytier-cli 9.9.9-ci\n'
EOF
    chmod 0755 "$runtime_dir/easytier-core" "$runtime_dir/easytier-cli"
}

write_service() {
    local extra_argument="${1:-}"

    install -d -m 0700 "$mesh_config_dir"
    cat > "$mesh_env_file" <<EOF
EASYMESH_IP="10.254.254.1"
EASYMESH_PEERS=""
EASYMESH_HOSTNAME="behify-ci"
EASYMESH_NETWORK_SECRET="$secret_marker"
EASYMESH_DEFAULT_PROTOCOL="tcp"
EASYMESH_LISTENERS="--listeners tcp://127.0.0.1:29999"
EASYMESH_MULTI_THREAD=""
EASYMESH_ENCRYPTION=""
EASYMESH_IPV6="--disable-ipv6"
EOF
    chmod 0600 "$mesh_env_file"
    cat > "$service_file" <<EOF
# Managed by Behify EasyMesh
[Unit]
Description=Behify EasyMesh disposable CI service
After=network.target

[Service]
Type=simple
PrivateNetwork=yes
EnvironmentFile=/etc/behify-easymesh/mesh.env
ExecStart=/root/easytier/easytier-core -i \${EASYMESH_IP} \$EASYMESH_PEERS --hostname \${EASYMESH_HOSTNAME} --network-secret \${EASYMESH_NETWORK_SECRET} --default-protocol \${EASYMESH_DEFAULT_PROTOCOL} \$EASYMESH_LISTENERS \$EASYMESH_MULTI_THREAD \$EASYMESH_ENCRYPTION \$EASYMESH_IPV6 $extra_argument
Restart=no

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
}

# Active and disabled must remain active and disabled after an unsupported-runtime upgrade.
write_fake_runtime
write_service
mesh_env_hash=$(sha256sum "$mesh_env_file" | awk '{print $1}')
systemctl start easymesh.service
systemctl is-active --quiet easymesh.service
! systemctl is-enabled --quiet easymesh.service
EASYMESH_OFFLINE=1 bash "$package_dir/install.sh"
systemctl is-active --quiet easymesh.service
! systemctl is-enabled --quiet easymesh.service
"$runtime_dir/easytier-core" --version | grep -Fq '2.7.2'
[[ "$(sha256sum "$mesh_env_file" | awk '{print $1}')" == "$mesh_env_hash" ]]
[[ "$(stat -c '%a' "$mesh_env_file")" == '600' ]]
[[ "$(stat -c '%a' "$mesh_core_config")" == '600' ]]
grep -Fq -- '--config-file /etc/behify-easymesh/easytier.toml' "$service_file"
grep -Fq -- '--console-log-level warn' "$service_file"
! grep -Fq -- '--network-secret' "$service_file"
grep -Fqx 'network_secret = "${EASYMESH_NETWORK_SECRET}"' "$mesh_core_config"

audit_dir="$work_dir/secret-audit"
mkdir -p "$audit_dir"
pid=$(systemctl show -p MainPID --value easymesh.service)
[[ "$pid" =~ ^[1-9][0-9]*$ ]]
tr '\0' ' ' < "/proc/$pid/cmdline" > "$audit_dir/process-argv.txt"
systemctl cat easymesh.service > "$audit_dir/systemctl-cat.txt"
systemctl status easymesh.service --no-pager > "$audit_dir/systemctl-status.txt"
systemctl show easymesh.service --no-pager > "$audit_dir/systemctl-show.txt"
journalctl -u easymesh.service --no-pager -o cat > "$audit_dir/journal.txt"
if grep -R -Fq "$secret_marker" "$audit_dir" "$service_file" "$mesh_core_config"; then
    die "Network secret marker leaked through service, argv, journal, or status output."
fi

# Exercise the migrated unit with the real core and audit the restarted process.
(
    set --
    export EASYMESH_SOURCE_ONLY=1
    source "$install_dir/easymesh"
    edit_mesh_configuration <<< $'3\nmesh-edited-ci\n9\ny'
)
systemctl is-active --quiet easymesh.service
! systemctl is-enabled --quiet easymesh.service
edited_pid=$(systemctl show -p MainPID --value easymesh.service)
[[ "$edited_pid" =~ ^[1-9][0-9]*$ && "$edited_pid" != "$pid" ]]
tr '\0' ' ' < "/proc/$edited_pid/cmdline" > "$audit_dir/edited-argv.txt"
grep -Fq -- '--hostname mesh-edited-ci' "$audit_dir/edited-argv.txt"
# Reject only the candidate at service start, after real core validation.
cp "$mesh_env_file" "$work_dir/before-edit-failure"
install -d /run/systemd/system/easymesh.service.d
cat > /run/systemd/system/easymesh.service.d/ci-failure.conf <<'EOF'
[Service]
ExecStartPre=/usr/bin/test ${EASYMESH_HOSTNAME} != reject-this-edit
EOF
systemctl daemon-reload
(
    set --
    export EASYMESH_SOURCE_ONLY=1
    source "$install_dir/easymesh"
    if edit_mesh_configuration <<< $'3\nreject-this-edit\n9\ny'; then
        die "Failed service restart was accepted."
    fi
)
rm -f /run/systemd/system/easymesh.service.d/ci-failure.conf
systemctl daemon-reload
cmp "$work_dir/before-edit-failure" "$mesh_env_file"
systemctl is-active --quiet easymesh.service
! systemctl is-enabled --quiet easymesh.service
rollback_pid=$(systemctl show -p MainPID --value easymesh.service)
[[ "$rollback_pid" =~ ^[1-9][0-9]*$ && "$rollback_pid" != "$edited_pid" ]]
tr '\0' ' ' < "/proc/$rollback_pid/cmdline" > "$audit_dir/rollback-argv.txt"
grep -Fq -- '--hostname mesh-edited-ci' "$audit_dir/rollback-argv.txt"
systemctl status easymesh.service --no-pager > "$audit_dir/edited-status.txt"
systemctl show easymesh.service --no-pager > "$audit_dir/edited-show.txt"
journalctl -u easymesh.service --no-pager -o cat > "$audit_dir/edited-journal.txt"
if grep -R -Fq "$secret_marker" "$audit_dir" "$service_file" "$mesh_core_config"; then
    die "Mesh editing exposed the network secret."
fi

# Historical unmarked EasyMesh service. The old runtime predates private
# transport; test the new process and audit only entries since the upgrade.
systemctl stop easymesh.service
rm -f -- "$mesh_env_file" "$mesh_core_config"
legacy_secret=MeshLegacyCiWitness-XYZ
cat > "$service_file" <<EOF
[Unit]
Description=EasyMesh Network Service
After=network.target

[Service]
Type=simple
PrivateNetwork=yes
ExecStart=/root/easytier/easytier-core -i 10.254.254.1 --hostname legacy-ci --network-secret $legacy_secret --default-protocol tcp --listeners tcp://127.0.0.1:29999 --disable-ipv6
Restart=no

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl start easymesh.service
journalctl --sync
journalctl -u easymesh.service --no-pager -n 1 --show-cursor > "$work_dir/before-migration"
cursor=$(sed -n 's/^-- cursor: //p' "$work_dir/before-migration")
[[ -n "$cursor" ]]
literal_audit="$work_dir/migration-audit"
mkdir "$literal_audit"
EASYMESH_OFFLINE=1 bash "$package_dir/install.sh" >"$literal_audit/install" 2>&1
systemctl is-active --quiet easymesh.service
if systemctl is-enabled --quiet easymesh.service; then die "Service enablement changed."; fi
pid=$(systemctl show -p MainPID --value easymesh.service)
tr '\0' ' ' < "/proc/$pid/cmdline" > "$literal_audit/argv"
grep -Fq -- '--hostname legacy-ci' "$literal_audit/argv"
grep -Fq -- '--listeners tcp://127.0.0.1:29999' "$literal_audit/argv"
grep -Fq -- '--disable-ipv6' "$literal_audit/argv"
grep -Fqx 'EASYMESH_PEERS=""' "$mesh_env_file"
grep -Fqx "EASYMESH_NETWORK_SECRET=\"$legacy_secret\"" "$mesh_env_file"
[[ "$(stat -c '%u:%a' "$mesh_env_file")" == 0:600 && "$(stat -c '%u:%a' "$mesh_core_config")" == 0:600 ]]
systemctl cat easymesh.service > "$literal_audit/unit"
systemctl status easymesh.service --no-pager > "$literal_audit/status"
systemctl show easymesh.service --no-pager > "$literal_audit/show"
journalctl --sync
journalctl -u easymesh.service --after-cursor="$cursor" --no-pager -o cat > "$literal_audit/journal"
[[ -s "$literal_audit/journal" ]]
if grep -RFq "$legacy_secret" "$literal_audit" "$service_file" "$mesh_core_config" ||
   grep -Fq -- '--network-secret' "$literal_audit/argv" "$service_file"; then
    die "Literal migration exposed the legacy secret."
fi
printf 'Real legacy migration and confidentiality checks passed.\n'

# Inactive and enabled must remain inactive and enabled.
systemctl stop easymesh.service
systemctl enable easymesh.service
write_fake_runtime
EASYMESH_OFFLINE=1 bash "$package_dir/install.sh"
! systemctl is-active --quiet easymesh.service
systemctl is-enabled --quiet easymesh.service
"$runtime_dir/easytier-core" --version | grep -Fq '2.7.2'

# A post-activation service failure must restore both old binaries and the active state.
systemctl disable easymesh.service
write_fake_runtime
old_core_hash=$(sha256sum "$runtime_dir/easytier-core" | awk '{print $1}')
old_cli_hash=$(sha256sum "$runtime_dir/easytier-cli" | awk '{print $1}')
write_service --behify-invalid-ci-option
cp "$service_file" "$work_dir/invalid-unit"
if EASYMESH_OFFLINE=1 bash "$package_dir/install.sh" >"$work_dir/preflight.log" 2>&1; then
    die "Unsupported arguments survived migration preflight."
fi
cmp "$work_dir/invalid-unit" "$service_file"
write_service
systemctl start easymesh.service
invalid_fixture_log="$work_dir/invalid-fixture.log"
if "$package_dir/core/easytier-core" --behify-invalid-ci-option --version >"$invalid_fixture_log" 2>&1; then
    die "Negative service fixture does not make the candidate runtime fail."
fi
grep -Eiq 'unknown|unexpected|invalid' "$invalid_fixture_log" || die "Negative service fixture did not report an invalid argument."
negative_install_log="$work_dir/negative-install.log"
# Inject the same failure only after activation. Never require the installer
# to accept arbitrary arguments from an existing unit to exercise rollback.
mkdir "$work_dir/inject"
cat > "$work_dir/inject/systemctl" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ "$1" == start && "$2" == easymesh.service && ! -f "$TEST_TRIGGER" ]]; then
    touch "$TEST_TRIGGER"
    sed -i '/^ExecStart=/s/$/ --behify-invalid-ci-option/' /etc/systemd/system/easymesh.service
    /usr/bin/systemctl daemon-reload
fi
exec /usr/bin/systemctl "$@"
EOF
chmod +x "$work_dir/inject/systemctl"
if TEST_TRIGGER="$work_dir/injected" PATH="$work_dir/inject:$PATH" EASYMESH_OFFLINE=1 bash "$package_dir/install.sh" >"$negative_install_log" 2>&1; then
    cat "$negative_install_log" >&2
    die "Installer accepted a runtime whose managed service could not start."
fi
[[ -f "$work_dir/injected" ]]
grep -Fq 'Service validation failed:' "$negative_install_log"
grep -Fq 'Service validation state:' "$negative_install_log"
[[ "$(sha256sum "$runtime_dir/easytier-core" | awk '{print $1}')" == "$old_core_hash" ]]
[[ "$(sha256sum "$runtime_dir/easytier-cli" | awk '{print $1}')" == "$old_cli_hash" ]]
systemctl is-active --quiet easymesh.service
! systemctl is-enabled --quiet easymesh.service
printf 'Disposable real-systemd %s install, state, and rollback checks passed.\n' "$architecture"
