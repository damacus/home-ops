# frozen_string_literal: true

require 'fileutils'
require 'tempfile'

raise 'package service policy was not restored' if File.exist?('/usr/sbin/.kitchen-raw-image-policy-rc.d')
raise 'NVMe hook is missing or not executable' unless File.executable?('/etc/initramfs-tools/scripts/local-premount/nvme-rescan')

# The helper mounts the supported ext4 root but does not expose its loop node to the chroot.
# mkinitramfs defaults FSTYPE after inheriting the environment, so set it in its config.
Tempfile.create('zz-kitchen-raw-image-', '/etc/initramfs-tools/conf.d') do |config|
  config.write("FSTYPE=ext4\n")
  config.flush
  abort 'update-initramfs failed' unless system('update-initramfs', '-u', '-k', 'all')
end
abort 'apt-get clean failed' unless system('apt-get', 'clean')
FileUtils.rm_rf(Dir.glob('/var/lib/apt/lists/*'))
FileUtils.rm_rf(%w[/var/lib/cloud/instance /var/lib/cloud/instances /var/lib/cloud/data /var/lib/cloud/sem])
%w[/etc/machine-id /etc/hostname].each { |path| File.truncate(path, 0) }
FileUtils.rm_f(Dir.glob('/etc/ssh/ssh_host_*_key{,.pub}') + %w[/var/lib/dbus/machine-id /root/.not_logged_in_yet])
FileUtils.touch('/root/.config_done')
