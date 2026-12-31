# Configuration

## Mesh

Run `sudo easymesh` and select **Connect to the Mesh Network**. Behify validates addresses, ports, hostnames, and secrets before staging a replacement.

Defaults:

- Encryption: enabled and recommended. Disabling it shows the risk and requires explicit confirmation.
- Multi-thread: disabled. It can improve throughput on some systems but may increase instability or packet reordering on some paths.
- IPv6: enabled, preserving the existing behavior.

Behify generates a secret with `openssl rand -hex 16` and highlights the 32-character value once in the interactive terminal. Press Enter to use it, or type a custom secret visibly so it can be edited before Enter. A custom value is not printed again by the program. Because both generated and custom secrets are visible during setup, use a private terminal and avoid screen recording. Menu option 5 remains the explicit post-configuration reveal path.

Sensitive settings are stored in `/etc/behify-easymesh/mesh.env`; EasyTier reads the secret through `/etc/behify-easymesh/easytier.toml`. Both files are root-only mode `0600`. The systemd unit and process arguments do not contain the secret.

## Edit Mesh Configuration

In v1.1.0-rc.1 the editor reads the same private settings used by the service. Run the package installer first on a server with a recognized legacy unit. Review [supported layouts and rollback](operations.md#mesh-service-migration) before upgrading. An unsupported unit or incomplete settings block editing.

Select **14) Edit Mesh Configuration** on a server with an existing managed mesh. Review the current values, select a setting, and press Enter to keep a field. Choose **9** to review changes and confirm with `y`. Choose **0** to discard the session.

In **Manage Peers**, use `a` to add, `e` to edit by number, or `d` to delete by number. If a server's public IP changes, edit its entry on each initiating server. Enter the new IP or hostname and press Enter twice to keep the port and protocol. Press Enter to return to the editor. Removing the last peer leaves the listeners available for incoming connections.

Peers support IPv4, IPv6 and hostnames with tcp, udp, ws or wss. Listener addresses use space-separated URLs such as `udp://[::]:2090 udp://0.0.0.0:2090`. Changing the default protocol or listeners preserves each peer's own protocol and port.

Coordinate **Network Secret** changes across all members. A mismatch can disconnect the mesh. Confirm the secret change first, then use the same generated or custom secret workflow as during setup. The review only indicates that the secret changed.

Saving creates a private backup under `/etc/behify-easymesh/backups`. An active service restarts to read the new environment. An inactive service reads it at the next start. Startup failure triggers rollback. An unreachable peer alone does not trigger rollback.

### Example: replace one peer address

If peer 2 changes from `udp://192.0.2.8:2090` to `udp://edge.example:2090`, choose **14 → 1 → e → 2**, type `edge.example`, then press Enter for the current port and protocol. Return to the editor and select **9**. Check the old and new endpoints before accepting. Your own mesh IP and listeners do not need to change.

The candidate is checked locally. A temporarily unreachable peer alone does not trigger a rollback. Applying an unchanged configuration skips the restart. Existing encryption and IPv6 choices stay in force unless explicitly edited.

## Peer Direction

For two nodes, one side can initiate with the other node's reachable address while the listening/reverse side leaves peer addresses blank. If that direction fails, try the reverse direction and check UDP reachability, host and provider firewalls, NAT, and another supported protocol. EasyTier may establish direct P2P after one side initiates. Behify does not automatically add reverse peers or alter routing.

## Relay

Menu option **Relay / Port Routing** manages the isolated `behify-relay.service`. It supports TCP, UDP, or Both and does not require or modify 3x-ui, x-ui, Hiddify, or a system Xray installation.

Definitions are stored in `/etc/behify-easymesh/relay/relays.json`; generated Xray configuration is `/etc/behify-easymesh/relay/config.json`. Port conflicts and route reachability are checked before activation, and failed changes roll back.
