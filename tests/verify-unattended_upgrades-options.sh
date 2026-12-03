#!/bin/bash
# Runs inside the test machine after the role unattended_upgrades with the
# options of tests/options-unattended_upgrades.yml: a real update run against
# a small package source that exists only on this machine.
set -euo pipefail
step() { echo; echo "== $1"; }

wait_for_apt() {
    for _ in $(seq 1 120); do
        systemctl is-active -q apt-daily.service apt-daily-upgrade.service || return 0
        sleep 5
    done
    echo "The package jobs of the machine did not finish"; exit 1
}

build() {    # build <package> <version>
    local dir="/srv/test-packages/build/$1-$2"
    mkdir -p "${dir}/DEBIAN"
    printf '%s\n' "Package: $1" "Version: $2" "Architecture: all" "Maintainer: Test <root@localhost>" \
        "Description: package of the update test" > "${dir}/DEBIAN/control"
    dpkg-deb -b "${dir}" "/srv/test-packages/$3/$1_$2_all.deb" > /dev/null
}

step "The settings as apt reads them"
apt-config dump > /tmp/apt-config.txt
grep -F 'Unattended-Upgrade::Origins-Pattern:: "origin=Test Packages";' /tmp/apt-config.txt
if grep -E 'Unattended-Upgrade::(Origins-Pattern|Allowed-Origins)::' /tmp/apt-config.txt | grep -v 'Test Packages'; then
    echo "The choice of the distribution is still there, next to the own list"; exit 1
fi
grep -F 'Unattended-Upgrade::Package-Blacklist:: "^test-held$";' /tmp/apt-config.txt
grep -F 'Unattended-Upgrade::Mail "root@localhost";' /tmp/apt-config.txt
grep -F 'Unattended-Upgrade::MailReport "always";' /tmp/apt-config.txt
grep -F 'Unattended-Upgrade::Automatic-Reboot-Time "04:15";' /tmp/apt-config.txt
grep -F 'Unattended-Upgrade::SyslogEnable "true";' /tmp/apt-config.txt

step "The updates run at the time that was asked for"
systemctl show apt-daily-upgrade.timer -p TimersCalendar -p RandomizedDelayUSec | tee /tmp/timer.txt
grep -q '03:30' /tmp/timer.txt
grep -q 'RandomizedDelayUSec=10min' /tmp/timer.txt
if grep -q '06:' /tmp/timer.txt; then
    echo "The time of the distribution is still set"; exit 1
fi
systemctl is-active apt-daily-upgrade.timer

step "A package source with a newer version of two installed packages"
wait_for_apt
mkdir -p /srv/test-packages/old /srv/test-packages/repo
for package in test-updated test-held; do
    build "${package}" 1.0 old
    build "${package}" 2.0 repo
done
dpkg -i /srv/test-packages/old/*.deb > /dev/null
cd /srv/test-packages/repo
for deb in *.deb; do
    dpkg-deb -f "${deb}"
    echo "Filename: ./${deb}"
    echo "Size: $(stat -c %s "${deb}")"
    echo "SHA256: $(sha256sum "${deb}" | cut -d' ' -f1)"
    echo
done > Packages
{
    echo "Origin: Test Packages"
    echo "Label: Test Packages"
    echo "Suite: stable"
    echo "Codename: test"
    echo "Date: $(date -Ru)"
    echo "SHA256:"
    echo " $(sha256sum Packages | cut -d' ' -f1) $(stat -c %s Packages) Packages"
} > Release
cd /
echo 'deb [trusted=yes] file:/srv/test-packages/repo ./' > /etc/apt/sources.list.d/test-packages.list
apt-get update -qq
apt-cache policy test-updated test-held | grep -E '^test-|Candidate'
[ "$(apt-cache policy test-updated | sed -n 's/^ *Candidate: //p')" = "2.0" ]
[ "$(apt-cache policy test-held | sed -n 's/^ *Candidate: //p')" = "2.0" ]

step "The update run installs the allowed package and leaves the held one"
rm -f /tmp/mail.out
unattended-upgrade -v 2>&1 | tee /tmp/run.txt
echo "test-updated: $(dpkg-query -W -f '${Version}' test-updated)"
echo "test-held:    $(dpkg-query -W -f '${Version}' test-held)"
[ "$(dpkg-query -W -f '${Version}' test-updated)" = "2.0" ]
[ "$(dpkg-query -W -f '${Version}' test-held)" = "1.0" ]
grep 'test-updated' /var/log/unattended-upgrades/unattended-upgrades.log

step "Nothing of the distribution was updated, because the own list replaces its choice"
if grep -E '^Packages that will be upgraded:' /tmp/run.txt | grep -v -E '^Packages that will be upgraded: test-updated$'; then
    echo "More than the allowed package was updated"; exit 1
fi

step "The mail about the run"
test -s /tmp/mail.out
head -n 20 /tmp/mail.out
grep -q 'root@localhost' /tmp/mail.out
grep -q 'test-updated' /tmp/mail.out

echo
echo "ALL CHECKS PASSED"
