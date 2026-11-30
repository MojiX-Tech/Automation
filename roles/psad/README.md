# Role: psad

Port scan detection with psad that works right after the run. psad watches the connection
attempts nobody asked for, recognises a host that probes one port after the other, and sends
a mail about it.

psad needs two things that a fresh system does not give it, and the role brings both:

- **A log of the unwanted packets.** The role adds a small nftables table of its own that
  logs every new connection attempt to a port that is not one of your services. It only
  logs - it accepts and drops nothing, and it does not read or change your firewall. It
  works the same with any firewall or with none.
- **A place to read that log.** A current system writes no `/var/log/messages` any more; the
  role lets psad read the kernel log from the journal.

The role sets up detection and mail. psad's automatic blocking stays off.

## Requirements

- Debian 12 or 13, Ubuntu 22.04, 24.04 or 26.04 - every release of this role is tested on each
  of them in a fresh virtual machine
- root on the target (`become: true`)
- for the mails to reach you: a mail server on the host that can deliver to `psad_email`

## Install

```bash
ansible-galaxy collection install mojix_tech.automation
```

## Example playbook

```yaml
- hosts: all
  become: true
  roles:
    - role: mojix_tech.automation.psad
      vars:
        psad_email: admin@example.com
```

A web server with a monitoring system:

```yaml
- hosts: webservers
  become: true
  roles:
    - role: mojix_tech.automation.psad
      vars:
        psad_email: admin@example.com
        psad_service_ports_tcp: [22, 80, 443]
        psad_ignore_ips:
          - 192.0.2.10
```

**Before the first run:** list the ports of your services in `psad_service_ports_tcp` and
`psad_service_ports_udp`. A connection to any other port counts as unwanted; with a service
port missing from the list, its ordinary visitors would look like scanners.

## What the role changes on the host

- **Packages:** `psad` and `nftables` (the `nft` command; the `nftables` service is not
  enabled and `/etc/nftables.conf` is not touched). Recommended packages are not installed.
- **What the psad package itself requires** comes along and is not the role's choice:
  `iptables`, `whois`, `bsd-mailx`, a syslog daemon (`rsyslog`, unless the host has one) and
  **a mail server, unless the host has one** (Debian: exim4, Ubuntu: postfix).
- **That new mail server stays local.** Left alone, postfix on Ubuntu would listen on every
  address of the host. The role sets it to "local only" before it is installed
  (`psad_local_mail_only`). A mail server that was there before the run is never touched.
- **`/etc/psad/psad-log.nft` and the unit `psad-log.service`:** the log rule, table
  `inet psad_log`, loaded at boot. `psad_log_rule: false` removes both.
- **`/etc/psad/psad.conf`:** only the lines listed under Variables, everything else of the
  distribution's file stays.
- **`/etc/psad/auto_dl`:** one line per address in `psad_ignore_ips`.
- **The service `psad`** is enabled and started.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `psad_email` | `root@localhost` | receiver of the mails (psad wants a full address) |
| `psad_email_alerts` | `true` | send mails |
| `psad_email_danger_level` | `3` | a mail from this level on: 1 = 5 packets, 2 = 15, 3 = 150, 4 = 1500, 5 = 10000 |
| `psad_service_ports_tcp` | `[22]` | TCP ports of your services - not logged |
| `psad_service_ports_udp` | `[]` | UDP ports of your services - not logged |
| `psad_ignore_ips` | `[]` | addresses and networks that are never seen as scanners |
| `psad_log_rule` | `true` | `false` when your own firewall already logs the packets it drops |
| `psad_log_limit` | `20/second burst 500 packets` | upper limit of logged packets, so that a flood cannot fill the journal |
| `psad_log_prefix` | `psad: ` | prefix of the log lines |
| `psad_local_mail_only` | `true` | a mail server that the psad package brings along listens on this host only |
| `psad_hostname` | the host name | name of the host in the mails |
| `psad_home_net` | `any` | networks psad treats as its own |
| `psad_extra_settings` | `{}` | any other setting of `psad.conf`, written as it is |
| `psad_packages` | see defaults | the packages that are installed |

The lines of `psad.conf` the role writes: `EMAIL_ADDRESSES`, `HOSTNAME`, `HOME_NET`,
`ALERTING_METHODS`, `EMAIL_ALERT_DANGER_LEVEL`, `ENABLE_FW_MSG_READ_CMD`, `FW_MSG_READ_CMD`,
`FW_MSG_READ_CMD_ARGS`, `ENABLE_FW_LOGGING_CHECK`, and what you put into `psad_extra_settings`.

## Good to know

- **Danger level 3 by default.** Every public address gets a few stray packets a day. A mail
  at level 1 (5 packets) would arrive many times a day; level 3 keeps the mails for real scans.
  Everything below is still counted and shown by `psad --Status`.
- **Only new connection attempts are logged** (TCP and UDP). Scans made of packets that belong
  to no connection, such as FIN or NULL scans, are not seen by the role's log rule.
- **A tool that empties all nftables rules** (`nft flush ruleset`, a restart of the `nftables`
  service) also removes the log rule. `systemctl restart psad-log` puts it back.

## Day to day

```bash
psad --Status                      # scanners, danger levels, packet counts
psad --Status-ip 203.0.113.7       # one address in detail
ls /var/log/psad/                  # one directory per scanner
nft list table inet psad_log       # the log rule
journalctl -k | grep 'psad: '      # the logged packets
```

## Tags

`psad_install`, `psad_log_rule`, `psad_config`

## Licence

Apache License 2.0 - see [LICENSE](../../LICENSE).
