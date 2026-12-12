# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../provisioning/raw-image/parity'

class RawImageParityTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir
    @app = HomeOps::Provisioning::RawImageParity.new(@root)
    FileUtils.mkdir_p(@app.armbian)
    @original = File.join(@app.armbian, 'userpatches')
    Dir.mkdir(@original)
    File.write(File.join(@original, 'operator-file'), 'saved')
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_restores_original_tree_after_compile_failure
    assert_raises(RuntimeError) { @app.with_userpatches { |path| Dir.mkdir(path); raise 'compile failed' } }
    assert_equal 'saved', File.read(File.join(@original, 'operator-file'))
  end

  def test_reports_and_retains_backup_after_restore_failure
    skip 'root bypasses directory permissions' if Process.uid.zero?
    begin
      error = assert_raises(HomeOps::Provisioning::Error) do
        @app.with_userpatches { File.chmod(0o555, @app.armbian) }
      end
    ensure
      File.chmod(0o755, @app.armbian)
    end
    backup = Dir.glob(File.join(@app.armbian, '.userpatches-backup-*')).fetch(0)
    assert_includes error.message, backup
    assert_equal 'saved', File.read(File.join(backup, 'userpatches/operator-file'))
  end

  def test_checks_embedded_hook_bytes_and_permissions
    initramfs = File.join(@root, 'initramfs')
    name = "scripts/local-premount/nvme-rescan\0"
    hook = 'legacy retry policy'
    fields = [1, 0o100755, 0, 0, 1, 0, hook.bytesize, 0, 0, 0, 0, name.bytesize, 0]
    header = -> { '070701' + fields.map { |field| format('%08x', field) }.join }
    entry = name + ("\0" * ((4 - (110 + name.bytesize) % 4) % 4)) + hook
    digest = Digest::SHA256.hexdigest(hook)

    File.binwrite(initramfs, header.call + entry)
    assert @app.verification_archive_contains?(initramfs, name.delete_suffix("\0"), digest)
    refute @app.verification_archive_contains?(initramfs, name.delete_suffix("\0"), '0' * 64)

    fields[1] = 0o100644
    File.binwrite(initramfs, header.call + entry)
    refute @app.verification_archive_contains?(initramfs, name.delete_suffix("\0"), digest)
  end

  def test_boot_wrapper_must_match_generated_initramfs
    boot = File.join(@root, 'boot')
    Dir.mkdir(boot)
    payload = 'known initramfs'
    File.binwrite(File.join(boot, 'initrd.img-vendor'), payload)
    wrapped = File.join(boot, 'uInitrd')
    wrap = lambda do |bytes|
      header = [0x27051956, 0, 0, bytes.bytesize, 0, 0, Zlib.crc32(bytes)].pack('N7').ljust(64, "\0")
      header.setbyte(30, 3)
      header[4, 4] = [Zlib.crc32(header)].pack('N')
      File.binwrite(wrapped, header + bytes)
    end
    wrap.call(payload)
    assert @app.rock5b_initramfs_matches?(@root)

    wrap.call(payload.reverse)
    refute @app.rock5b_initramfs_matches?(@root)
  end

  def test_rejects_identical_image_bytes_across_manifests
    manifest = { 'files' => { 'image' => { 'sha256' => 'a' * 64 } } }
    @app.define_singleton_method(:validate_artifacts) { |_path| [{}, manifest] }
    error = assert_raises(HomeOps::Provisioning::Error) { @app.compare('old', 'copy') }
    assert_match(/must be distinct/, error.message)
  end
end
