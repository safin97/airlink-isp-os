# Background update preparation

`airlink-update-prefetch.timer` checks the trusted release source after startup and every 15 minutes after a preparation attempt finishes. It downloads and verifies an available package in advance. **Update now** reuses the verified bytes, so the owner usually waits only for database backup, installation and health checks.

The timer never installs, schedules installation or restarts the appliance. Installation still requires the owner's existing confirmation. Preparation skips active maintenance, pending restarts, recovery states and insufficient disk space. It uses the updater's existing signature, package identity, digest, approval and locking checks. Interrupted downloads can reuse completed ranges.

If a release has just appeared or background preparation has not finished, the remaining download time still depends on the appliance's connection to the release server.

Full update backups use PostgreSQL custom-format compression level 1 to reduce CPU time while services are paused. The full database remains included; compression can produce larger backup files than the previous default.

To inspect preparation:

```sh
systemctl status airlink-update-prefetch.timer
journalctl -u airlink-update-prefetch.service -n 30 --no-pager
```

To disable automatic preparation while retaining manual updates:

```sh
systemctl disable --now airlink-update-prefetch.timer
```
