# Role: unattended_upgrades

Automatic security updates. Every day the host installs the security updates of its
distribution by itself - no login, no playbook run.

The role is careful about three things:

- **It keeps the distribution's choice of updates.** Debian and Ubuntu each ship a list of
  what may be installed without asking: the security updates. The role leaves that list as
  it is, unless you give your own.
- **It changes no file of the distribution.** Everything is in one file of its own, which
  is read after the distribution's files and so wins over them.
- **It does not reboot unless you say so.** An update that needs a reboot (a new kernel, for
  example) is installed and waits for your next reboot. Switch the automatic reboot on when
  the host may restart by itself at night.

## Requirements

- Debian 12 or 13, Ubuntu 22.04, 24.04 or 26.04 - every release of this role is tested on each
  of them in a fresh virtual machine
- root on the target (`become: true`)
- for the mail, when you ask for one: a mail program on the host (`mail` or `sendmail`) that
  can deliver to `unattended_upgrades_mail`

## Install

```bash
ansible-galaxy collection install mojix_tech.automation
```

## Example playbook

```yaml
- hosts: all
  become: true
  roles:
    - role: mojix_tech.automation.unattended_upgrades
```

Updates at night, with a reboot when one is needed, and a mail when something was installed:

```yaml
- hosts: all
  become: true
  roles:
    - role: mojix_tech.automation.unattended_upgrades
      vars:
        unattended_upgrades_upgrade_time: "01:00"
        unattended_upgrades_automatic_reboot: true
        unattended_upgrades_automatic_reboot_time: "03:00"
        unattended_upgrades_mail: admin@example.com
        # the database is updated by hand, in a maintenance window
        unattended_upgrades_package_blacklist:
          - "^postgresql-"
```

**Before you switch the automatic reboot on:** servers that stand in for each other (a
cluster, a pair behind a load balancer) must not reboot in the same night hour. Give each
its own `unattended_upgrades_automatic_reboot_time`, or keep the reboot off there and reboot
them one after the other yourself. Set the reboot time later than the update time plus its
random delay.

## What the role changes on the host

- **Package:** `unattended-upgrades`. Recommended packages are not installed.
- **`/etc/apt/apt.conf.d/90unattended-upgrades-local`:** the settings below. The files of
  the distribution (`20auto-upgrades`, `50unattended-upgrades`) stay as they are.
- **The timers `apt-daily.timer` and `apt-daily-upgrade.timer`** (they belong to apt) are
  enabled and started. The first refreshes the package lists and downloads, the second
  installs.
- **Only with `unattended_upgrades_upgrade_time`:**
  `/etc/systemd/system/apt-daily-upgrade.timer.d/schedule.conf` with that time. Without the
  variable the file is removed and the time of the distribution applies again.

From then on the host installs updates by itself, and restarts the services an update
restarts. It reboots only with `unattended_upgrades_automatic_reboot`.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `unattended_upgrades_enabled` | `true` | `false` = package lists are still refreshed, nothing is installed |
| `unattended_upgrades_origins` | `[]` | which updates are installed; empty = the choice of the distribution (security updates). A list replaces that choice |
| `unattended_upgrades_package_blacklist` | `[]` | packages that are never updated automatically; each entry is a regular expression on the name |
| `unattended_upgrades_automatic_reboot` | `false` | reboot when an update asks for it |
| `unattended_upgrades_automatic_reboot_time` | `02:00` | time of that reboot, `HH:MM`, or `now` for right after the update |
| `unattended_upgrades_automatic_reboot_with_users` | `false` | reboot although somebody is logged in |
| `unattended_upgrades_upgrade_time` | `""` | when the updates are installed; empty = the time of the distribution (daily, between 06:00 and 07:00). A systemd calendar value: `01:00`, `Sun 03:00` |
| `unattended_upgrades_upgrade_random_delay` | `60m` | random delay of that start, so that many servers do not load their mirror in the same minute |
| `unattended_upgrades_mail` | `""` | receiver of a mail about the updates; empty = no mail |
| `unattended_upgrades_mail_report` | `on-change` | `on-change` = when something was installed or went wrong, `only-on-error`, `always` |
| `unattended_upgrades_remove_unused_dependencies` | `false` | also remove packages that are no longer needed (like `apt autoremove`); old kernels are removed either way |
| `unattended_upgrades_autoclean_interval` | `7` | days between clean-ups of old downloaded package files; `0` = never |
| `unattended_upgrades_extra_settings` | `{}` | any other setting, written as it is |
| `unattended_upgrades_packages` | see defaults | the packages that are installed |

An entry of `unattended_upgrades_origins` names an origin by its fields, the way
`apt-cache policy` shows them (`o=` origin, `a=` archive, `n=` codename, `l=` label):

```yaml
unattended_upgrades_origins:
  - "origin=Debian,codename=${distro_codename}-security,label=Debian-Security"
  - "origin=Debian,codename=${distro_codename}-updates"
  # a repository of your own
  - "origin=Example Packages"
```

`${distro_id}` and `${distro_codename}` are filled in on the host.

## Day to day

```bash
unattended-upgrade --dry-run --debug               # what would be installed now, and why not the rest
less /var/log/unattended-upgrades/unattended-upgrades.log   # what was installed
systemctl list-timers 'apt-daily*'                 # when the next run is
cat /var/run/reboot-required.pkgs                  # which update waits for a reboot (no file = none)
```

## Tags

`unattended_upgrades_install`, `unattended_upgrades_config`, `unattended_upgrades_schedule`

## Licence

Apache License 2.0 - see [LICENSE](../../LICENSE).
