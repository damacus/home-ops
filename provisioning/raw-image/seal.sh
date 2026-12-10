#!/bin/bash
set -euo pipefail

test ! -e /usr/sbin/.kitchen-raw-image-policy-rc.d
test -x /etc/initramfs-tools/scripts/local-premount/nvme-rescan
update-initramfs -u -k all
apt-get clean
rm -rf /var/lib/apt/lists/*
rm -rf /var/lib/cloud/instance /var/lib/cloud/instances /var/lib/cloud/data /var/lib/cloud/sem
truncate -s 0 /etc/machine-id /etc/hostname
rm -f /var/lib/dbus/machine-id /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub
rm -f /root/.not_logged_in_yet
touch /root/.config_done
