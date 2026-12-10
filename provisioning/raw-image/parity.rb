#!/usr/bin/env ruby
# frozen_string_literal: true

require 'rbconfig'
require 'yaml'
require_relative '../../lib/home_ops/provisioning/app'

module HomeOps
  module Provisioning
    class RawImageParity < App
      USAGE = 'parity.rb build --helper-image ID --root-partition N --kitchen-core PATH --plugin PATH [--verbose]'

      def build(args)
        catch(:help) do
          flags = options(args, USAGE, booleans: %w[verbose], values: %w[helper-image root-partition kitchen-core plugin])
          positionals(args, 0, USAGE)
          helper = flags.fetch('helper-image') { raise UsageError, USAGE }
          partition = flags.fetch('root-partition') { raise UsageError, USAGE }
          core = File.realpath(flags.fetch('kitchen-core') { raise UsageError, USAGE })
          plugin = File.realpath(flags.fetch('plugin') { raise UsageError, USAGE })
          require File.join(core, 'lib/kitchen/errors')
          require File.join(plugin, 'lib/kitchen/raw_image/helper')
          image_helper = Kitchen::RawImage::Helper.new(helper, partition)

          core_commit = clean_revision(core)
          plugin_commit = clean_revision(plugin)
          plan = build_plan
          require_build_inputs_unchanged(plan)
          staged = stage_k3s_payloads(plan)
          source = build_board_base(flags['verbose'])
          require_build_inputs_unchanged(plan)
          source_hash = Digest::SHA256.file(source).hexdigest

          artifacts = p('provisioning/artifacts')
          FileUtils.mkdir_p(artifacts)
          work = Dir.mktmpdir('raw-image-parity-', artifacts)
          warn "Kitchen workspace: #{work}"
          prepare_project(work, helper, partition, source, source_hash, staged)
          kitchen_env = {
            'KITCHEN_YAML' => File.join(work, 'kitchen.yml'),
            'KITCHEN_LOCAL_YAML' => File.join(work, 'unused.local.yml'),
            'KITCHEN_GLOBAL_YAML' => File.join(work, 'unused.global.yml'),
            'RUBYLIB' => [File.join(core, 'lib'), File.join(plugin, 'lib')].join(File::PATH_SEPARATOR)
          }
          %w[create converge package].each { |action| kitchen(core, kitchen_env, work, action) }
          archive = File.join(work, 'candidate.tar')
          candidate = File.join(work, 'candidate.img.xz')
          compress_archive_disk(archive, candidate)
          metadata = image_metadata(source, image_helper)
          raise Error, 'partition geometry or bytes outside the root partition changed' unless metadata == image_metadata(candidate, image_helper)
          raise Error, 'source digest changed during convergence' unless Digest::SHA256.file(source).hexdigest == source_hash

          require_build_inputs_unchanged(plan)
          raise Error, 'Kitchen Core or plugin revision changed during the build' unless clean_revision(core) == core_commit && clean_revision(plugin) == plugin_commit

          artifact = write_artifact_candidate(plan, staged, candidate, Time.now.utc)
          report = {
            'image' => artifact,
            'tar' => archive,
            'tar_sha256' => Digest::SHA256.file(archive).hexdigest,
            'sha256' => Digest::SHA256.file(artifact).hexdigest,
            'source' => source,
            'source_sha256' => source_hash,
            'core_commit' => core_commit,
            'plugin_commit' => plugin_commit,
            'helper_image' => helper,
            'boot_metadata' => metadata
          }
          File.write(File.join(work, 'parity.json'), JSON.pretty_generate(report) + "\n")
          run('mise', 'run', 'provisioning:verify', artifact)
          kitchen(core, kitchen_env, work, 'destroy')
          puts artifact
        end
      end

      def compare(baseline, candidate)
        _, old = validate_artifacts(baseline)
        _, new = validate_artifacts(candidate)
        if old.dig('files', 'image', 'sha256') == new.dig('files', 'image', 'sha256')
          raise Error, 'Legacy and raw-image artifacts must be distinct'
        end
        keys = %w[armbian_commit board branch release build_parameters k3s_version]
        mismatches = keys.reject { |key| old.fetch(key) == new.fetch(key) }
        %w[k3s_binary k3s_airgap].each do |key|
          mismatches << key unless old.fetch('files').fetch(key) == new.fetch('files').fetch(key)
        end
        raise Error, "Baseline and candidate differ on #{mismatches.join(', ')}" unless mismatches.empty?

        [baseline, candidate].each { |artifact| run('mise', 'run', 'provisioning:verify', artifact) }
        json([['baseline', baseline, old], ['candidate', candidate, new]].to_h do |role, path, manifest|
          [role, { 'path' => File.realpath(path), 'home_ops_commit' => manifest.fetch('home_ops_commit'),
                   'sha256' => manifest.fetch('files').fetch('image').fetch('sha256') }]
        end)
      end

      private

      def clean_revision(checkout)
        dirty = capture('git', 'status', '--porcelain', '--untracked-files=all', dir: checkout)
        raise Error, "Kitchen source checkout is dirty: #{checkout}" unless dirty.empty?

        capture('git', 'rev-parse', 'HEAD', dir: checkout)
      end

      def build_board_base(verbose)
        with_userpatches do |destination|
          FileUtils.mkdir(destination)
          root = File.join(image_root, 'userpatches')
          %w[config-rock-5b-plus.conf extensions].each do |entry|
            FileUtils.cp_r(File.join(root, entry), destination, preserve: true)
          end
          compile_armbian_image(verbose)
        end
      end

      def prepare_project(work, helper, partition, source, source_hash, staged)
        recipe = p('provisioning/raw-image')
        FileUtils.cp_r(File.join(recipe, 'data'), work)
        payloads = File.join(work, 'data/payloads')
        FileUtils.mkdir(payloads)
        %w[binary airgap].each { |key| FileUtils.cp(staged.fetch(key), payloads) }
        files = File.join(work, 'data/cookbooks/ironstone_image/files/default')
        overlay = File.join(image_root, 'userpatches/overlay')
        %w[home/pi/download-etcdctl.sh home/pi/etcd-maint.sh home/pi/etcd-reset.sh
           usr/local/bin/ironstone-init.sh usr/local/libexec/ironstone/ensure-root-ssh-policy.sh
           etc/initramfs-tools/scripts/local-premount/nvme-rescan].each do |path|
          destination = File.join(files, path)
          FileUtils.mkdir_p(File.dirname(destination))
          FileUtils.cp(File.join(overlay, path), destination)
        end
        attributes = {
          'ironstone_image' => {
            'binary_sha256' => Digest::SHA256.file(staged.fetch('binary')).hexdigest,
            'airgap_sha256' => Digest::SHA256.file(staged.fetch('airgap')).hexdigest
          }
        }
        FileUtils.cp(File.join(recipe, 'seal.rb'), work)
        config = {
          'driver' => {
            'name' => 'raw_image', 'source' => source, 'source_sha256' => source_hash,
            'root_partition' => Integer(partition), 'helper_image' => helper,
            'export' => 'candidate.tar', 'seal_recipe' => 'seal.rb'
          },
          'transport' => { 'name' => 'raw_image' },
          'provisioner' => { 'name' => 'raw_image', 'data_path' => 'data' },
          'platforms' => [{ 'name' => 'noble-arm64' }],
          'suites' => [{ 'name' => 'rock-5b-plus', 'run_list' => ['recipe[ironstone_image]'], 'attributes' => attributes }]
        }
        File.write(File.join(work, 'kitchen.yml'), YAML.dump(config), mode: 'w', perm: 0o600)
      end

      def kitchen(core, env, work, action)
        return if system(env, RbConfig.ruby, File.join(core, 'bin/kitchen'), action, 'all', chdir: work)

        raise Error, "Kitchen #{action} failed. The private work image remains under #{work}."
      end

      def compress_archive_disk(archive, candidate)
        unless capture('tar', '-tf', archive).lines.map(&:chomp) == ['disk.img']
          raise Error, 'Kitchen archive must contain exactly disk.img'
        end

        File.open(candidate, 'wb', 0o600) do |output|
          commands = [['tar', '-xOf', archive, 'disk.img'], [{ 'XZ_OPT' => nil, 'XZ_DEFAULTS' => nil }, 'xz', '-zc', '-T0']]
          results = Open3.pipeline(*commands, out: output)
          raise Error, 'Could not compress disk from Kitchen archive' unless results.all?(&:success?)
        end
      end

      def image_metadata(path, helper)
        Dir.mktmpdir('raw-image-metadata-', File.dirname(path)) do |directory|
          FileUtils.mkdir(File.join(directory, 'staging'))
          File.open(File.join(directory, 'disk.img'), 'wb', 0o600) do |disk|
            unless system({ 'XZ_OPT' => nil, 'XZ_DEFAULTS' => nil }, 'xz', '-dc', '--', path, out: disk)
              raise Error, "Could not extract #{path}"
            end
          end
          output = File.join(directory, 'report.json')
          File.open(output, 'wb') do |file|
            status = helper.run(directory, 'metadata', out: file)
            raise Error, "Could not read partition metadata for #{path}" unless status.success?
          end
          JSON.parse(File.read(output))
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  app = HomeOps::Provisioning::RawImageParity.new(File.expand_path('../..', __dir__))
  begin
    case ARGV.shift
    when 'build' then app.build(ARGV)
    when 'compare'
      abort 'usage: parity.rb compare BASELINE.img.xz CANDIDATE.img.xz' unless ARGV.length == 2
      app.compare(*ARGV)
    else
      abort "usage: #{HomeOps::Provisioning::RawImageParity::USAGE}"
    end
  rescue HomeOps::Provisioning::Error, SystemCallError, ArgumentError => e
    abort "error: #{e.message}"
  end
end
