# Behify EasyMesh v1.1.0-rc.1 release checklist

## Candidate inputs

- [ ] Verify a clean `release/v1.1.0-prep` checkout with PRs #6 and #7. Record the SHA. Check `versions.env` for `1.1.0-rc.1` and `v2.7.2`.
- [ ] Verify the official EasyTier ZIPs, per-architecture binaries and corresponding source archive against `release/easytier-v2.7.2-assets.env`. Keep LICENSE and NOTICE intact.
- [ ] Run `bash tests/static-smoke.sh`, the three ShellCheck error gates in CI and `git diff --check`. Build fresh assets with `bash release/build-release.sh`, then run `bash tests/run-all.sh release-output`.

## Exact Assets

- `behify-easymesh-v1.1.0-rc.1-linux-x86_64.tar.gz`
- `behify-easymesh-v1.1.0-rc.1-linux-aarch64.tar.gz`
- `online-install-v1.1.0-rc.1.sh`
- `install.sh`
- `SHA256SUMS`
- `easytier-v2.7.2-source.tar.gz`

Reject missing, extra, stale, or differently named files. Verify every listed asset with `SHA256SUMS` and confirm `install.sh` is byte-identical to `online-install-v1.1.0-rc.1.sh`.

## Disposable Linux gates

- [ ] On each native Linux runner (`x86_64`, `aarch64`), verify the same checksums and run `bash tests/native-package-smoke.sh release-output ARCH`. Emulation is supplementary.
- [ ] Only on a clean disposable host, run `sudo bash tests/systemd-release-smoke.sh release-output/behify-easymesh-v1.1.0-rc.1-linux-ARCH.tar.gz ARCH` with the matching architecture. Check clean install, upgrade, active/disabled and inactive/enabled state, forced failure and rollback.
- [ ] Upgrade a running v1.0.0 managed mesh. Compare settings, private config, enabled state and peer/listener behavior. Exercise the original literal fixture, RC1, listener-only, unsupported directives and mixed layouts. Verify private backups and modes, and inspect new unit, argv, status, installer output and journal for the synthetic marker.
- [ ] In **Edit Mesh Configuration**, change one peer and preserve the others, remove the last peer, cancel a secret rotation, confirm a no-op and inject a restart failure. Verify restoration without using peer reachability as a service health test.
- [ ] Confirm networking defaults and relay isolation. Keep DERP, FEC and secure mode opt-in.

## Review boundary

Treat the candidate as local review material until all required gates, including native ARM64 and hosted CI, are recorded. Publication, tags, merges and production changes require separate authorization.
