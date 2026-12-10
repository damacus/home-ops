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

  def test_rejects_identical_image_bytes_across_manifests
    manifest = { 'files' => { 'image' => { 'sha256' => 'a' * 64 } } }
    @app.define_singleton_method(:validate_artifacts) { |_path| [{}, manifest] }
    error = assert_raises(HomeOps::Provisioning::Error) { @app.compare('old', 'copy') }
    assert_match(/must be distinct/, error.message)
  end
end
