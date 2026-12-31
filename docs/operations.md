# Operations

## Paths and Services

| Purpose | Path or unit |
| --- | --- |
| Application | `/opt/behify-easymesh` |
| Command | `/usr/local/bin/easymesh` |
| EasyTier runtime | `/root/easytier/easytier-core`, `/root/easytier/easytier-cli` |
| Mesh service | `/etc/systemd/system/easymesh.service` |
| Private mesh environment | `/etc/behify-easymesh/mesh.env` |
| Private EasyTier config | `/etc/behify-easymesh/easytier.toml` |
| Mesh backups | `/etc/behify-easymesh/backups/` |
| Installer backups | `/opt/behify-easymesh-backups/` |
| Isolated relay service | `behify-relay.service` |

## Upgrade and Rollback

Before upgrading a pre-v1 installation, inspect the known legacy maintenance locations without executing or deleting them:

```bash
sudo test ! -e /root/easytier/reset.sh || sudo stat /root/easytier/reset.sh
sudo crontab -l 2>/dev/null | grep -F '/root/easytier/reset.sh' || true
```

The installer refuses an unattended upgrade while either legacy marker exists. Arrange separately authorized cleanup before retrying.

## Mesh service migration

The offline installer recognizes the following configurations in `/etc/systemd/system/easymesh.service`:

- A v1.0.0 managed unit keeps its existing settings and private files. RC1 units using the managed secret placeholder move to the same private TOML transport.
- The original EasyMesh network unit invokes `/root/easytier/easytier-core` directly. Its generated argument order is mesh IP, optional peers, hostname, literal network secret, default protocol, listeners, then the optional multi-thread, encryption-disable and IPv6-disable flags. The historical EasyMesh and Behify EasyMesh network descriptions are recognized. A single plain or simply quoted secret must satisfy the current secret policy.

Before stopping the service, the installer treats the unit as data, checks the command against the supported layouts, validates the settings and checks the staged configuration with the pinned core. It rejects custom commands, duplicate directives, expansions in literal values, overrides, symlinks, unknown options and conflicts with existing private settings. Keep the installation intact and review an unsupported layout privately. Do not copy a legacy command into a shell or public issue.

For a literal unit, the installer keeps the original under the printed backup directory in `mesh/easymesh.service` (0600). The backed-up unit contains the old secret. Protect the entire backup tree. The replacement uses the managed environment and private TOML (both 0600). Peer order, listener-only operation, addresses, ports, protocols, encryption, multi-thread, IPv6 and startup state are preserved. No new transport, routing or relay features are enabled.

If activation fails, the installer restores the previous application, runtime pair, command and service state. Once a literal unit has been converted, rollback keeps the private configuration with the previous network settings. Restoring the raw unit would expose the secret on the next launch. If the previous runtime cannot start with private configuration, check the rollback result and use the protected backup for manual recovery. Never restart a literal-secret unit.

An older process, unit or journal may already have exposed its secret. After verifying the upgrade, coordinate a secret rotation across mesh members if exposure is suspected. The installer leaves historical journals intact.

## Diagnostics

```bash
/root/easytier/easytier-core --version
/root/easytier/easytier-cli --version
PID=$(systemctl show -p MainPID --value easymesh.service)
sudo /proc/$PID/exe --version
systemctl status easymesh.service
journalctl -u easymesh.service -n 100 --no-pager
```

Do not paste service output into a public report without reviewing it. Managed RC2 and later services keep the mesh secret out of the unit, process arguments, normal status output, and new WARN-level journal output. The installer intentionally does not erase historical journal entries; when auditing an upgraded host, scope the journal query to the time after the new managed service started.

For manual throughput testing, install `iperf3` separately. Retransmissions or packet reordering depend on the path and environment and are not by themselves proof of an EasyMesh defect.

## Removal

Normal uninstall preserves configuration and service files:

```bash
sudo /opt/behify-easymesh/uninstall.sh
```

Explicit purge requires typing `PURGE` and removes verified Behify-owned mesh configuration, units, and backups. The isolated relay is removed only from its own menu.

```bash
sudo /opt/behify-easymesh/uninstall.sh --purge
```
