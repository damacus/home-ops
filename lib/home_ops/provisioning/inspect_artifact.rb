# frozen_string_literal: true

require 'fileutils'
require 'open3'

def run(*argv)
  abort "#{argv.first} failed" unless system(*argv, out: $stderr)
end

root = '/mnt/root'
loop_device = nil
mounted = false
begin
  run('apt-get', 'update', '-qq')
  ENV['DEBIAN_FRONTEND'] = 'noninteractive'
  run('apt-get', 'install', '-y', '-qq', 'util-linux', 'e2fsprogs', 'initramfs-tools-core', 'xz-utils', 'zstd', 'lz4')
  output, status = Open3.capture2('losetup', '--find', '--show', '--partscan', '/image.img')
  abort 'Failed to attach image' unless status.success?

  loop_device = output.strip
  listing, status = Open3.capture2('lsblk', '-rno', 'PATH,TYPE,MAJ:MIN', loop_device)
  abort 'Failed to enumerate image partitions' unless status.success?

  FileUtils.mkdir_p(root)
  listing.each_line do |line|
    path, type, number = line.split
    next unless type == 'part'

    run('mknod', '-m', '0660', path, 'b', *number.split(':')) unless File.blockdev?(path)
    filesystem, status = Open3.capture2('blkid', '-s', 'TYPE', '-o', 'value', path)
    next unless status.success? && filesystem.strip == 'ext4'

    run('mount', '-o', 'ro,noload', path, root)
    mounted = true
    break if File.file?("#{root}/etc/os-release") && File.executable?("#{root}/usr/local/bin/k3s") &&
      File.file?("#{root}/var/lib/rancher/k3s/agent/images/k3s-airgap-images-arm64.tar")

    run('umount', root)
    mounted = false
  end
  abort 'No matching ext4 root filesystem found' unless mounted

  version, status = Open3.capture2e('chroot', root, '/usr/local/bin/k3s', '--version')
  abort version unless status.success?

  unless system('ruby', '/verifier/scripts/provisioning.rb', 'verify', '--rootfs', root, '--manifest',
                '/verifier/manifest.json', '--k3s-version', version, '--nvme-sha256', ENV.fetch('EXPECTED_NVME_SHA256'), '--raw')
    abort 'Root filesystem verification failed'
  end
ensure
  failed = mounted && !system('umount', root)
  failed = true if loop_device && !system('losetup', '-d', loop_device)
  abort 'Failed to release verification mounts' if failed
end
