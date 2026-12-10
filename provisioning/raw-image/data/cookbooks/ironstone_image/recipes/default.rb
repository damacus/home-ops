# frozen_string_literal: true

require 'digest'

input = node['ironstone_image']
staged = {
  'k3s-arm64' => ['/usr/local/bin/k3s', '0755', input.fetch('binary_sha256')],
  'k3s-airgap-images-arm64.tar' => ['/var/lib/rancher/k3s/agent/images/k3s-airgap-images-arm64.tar', '0644', input.fetch('airgap_sha256')]
}
staged.each do |name, (_destination, _mode, expected)|
  source = "/run/kitchen/work/data/payloads/#{name}"
  unless expected.match?(/\A[0-9a-f]{64}\z/) && Digest::SHA256.file(source).hexdigest == expected
    raise "K3s payload checksum mismatch for #{name}"
  end
end

execute 'apt-get update'
package %w[
  apt-transport-https ca-certificates cloud-init conntrack curl gdisk gnupg hdparm htop
  iptables iputils-ping ipvsadm libseccomp2 lm-sensors locales multipath-tools net-tools
  nfs-common nvme-cli open-iscsi parted psmisc python3 rsync smartmontools socat
  unattended-upgrades unzip util-linux vim
] do
  options '--no-install-recommends'
end
package %w[armbian-zram-config zram-tools] do
  action :purge
end

%w[/etc/default/armbian-zram-config /etc/default/zramswap].each do |path|
  file(path) { action :delete }
end

file '/etc/fstab' do
  content lazy { File.readlines('/etc/fstab').reject { |line| line.split[2] == 'swap' }.join }
end

user 'pi' do
  uid 1000
  home '/home/pi'
  shell '/bin/bash'
  manage_home true
end
%w[adm sudo].each do |name|
  group name do
    members ['pi']
    append true
    action :modify
  end
end

{
  '/home/pi' => ['0750', 'pi'],
  '/home/pi/.ssh' => ['0700', 'pi'],
  '/etc/rancher/k3s' => ['0700', 'root'],
  '/var/lib/rancher/k3s/agent/images' => ['0755', 'root']
}.each do |path, (permissions, account)|
  directory path do
    owner account
    group account
    mode permissions
    recursive true
  end
end

{
  '/etc/apt/apt.conf.d/20auto-upgrades' => '0644',
  '/etc/initramfs-tools/scripts/local-premount/nvme-rescan' => '0755',
  '/etc/apt/apt.conf.d/50unattended-upgrades' => '0644',
  '/etc/cloud/cloud.cfg.d/99-ironstone.cfg' => '0644',
  '/etc/modules-load.d/k3s.conf' => '0644',
  '/etc/rancher/k3s/registries.yaml' => '0600',
  '/etc/ssh/sshd_config.d/00-ironstone-hardening.conf' => '0644',
  '/etc/sudoers.d/pi' => '0440',
  '/etc/sysctl.d/99-k3s.conf' => '0644',
  '/etc/systemd/system/k3s.service' => '0644',
  '/etc/systemd/system/systemd-networkd-wait-online.service.d/override.conf' => '0644',
  '/home/pi/.ssh/authorized_keys' => '0600',
  '/home/pi/download-etcdctl.sh' => '0755',
  '/home/pi/etcd-maint.sh' => '0755',
  '/home/pi/etcd-reset.sh' => '0755',
  '/usr/local/bin/ironstone-init.sh' => '0755',
  '/var/lib/cloud/seed/nocloud/meta-data' => '0644',
  '/var/lib/cloud/seed/nocloud/user-data' => '0644'
}.each do |path, permissions|
  directory File.dirname(path) do
    recursive true
    not_if { Dir.exist?(File.dirname(path)) }
  end
  cookbook_file path do
    source path.delete_prefix('/').sub('/.ssh/authorized_keys', '/authorized_keys')
    account = path.start_with?('/home/pi/') ? 'pi' : 'root'
    owner account
    group account
    mode permissions
  end
end

file '/etc/ssh/sshd_config' do
  content lazy {
    config = File.read('/etc/ssh/sshd_config')
    config.start_with?("PermitRootLogin no\n") ? config : "PermitRootLogin no\n#{config}"
  }
  only_if { File.file?('/etc/ssh/sshd_config') }
end
%w[pi root].each do |name|
  execute "passwd -l #{name}" do
    not_if { File.foreach('/etc/shadow').any? { |line| line.match?(/\A#{name}:[!*]/) } }
  end
end

execute 'locale-gen en_GB.UTF-8'
execute 'update-locale LANG=en_GB.UTF-8'
link('/etc/localtime') { to '/usr/share/zoneinfo/Europe/London' }
file('/etc/timezone') { content "Europe/London\n" }

staged.each do |name, (destination, permissions, expected)|
  remote_file destination do
    source "file:///run/kitchen/work/data/payloads/#{name}"
    checksum expected
    owner 'root'
    group 'root'
    mode permissions
  end
end
%w[kubectl crictl ctr].each do |name|
  link("/usr/local/bin/#{name}") { to '/usr/local/bin/k3s' }
end

execute 'systemctl --root=/ disable k3s.service'
execute 'systemctl --root=/ enable apt-daily.timer apt-daily-upgrade.timer iscsid.service multipathd.service'
