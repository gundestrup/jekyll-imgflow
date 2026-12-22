# frozen_string_literal: true

require "spec_helper"
require "rake"
require "jekyll-imgflow/tasks"

# Tests for the rake-task machinery. imgflow:clean is the manual cleanup
# entry point — it must remove exactly the generated output and cache
# directories, never anything else, and tolerate their absence.
RSpec.describe JekyllImgFlow::Tasks, :unit do
  before(:all) do
    @work_dir = create_test_dir("imgflow_tasks_test")
  end

  after(:all) { FileUtils.rm_rf(@work_dir) }

  around do |example|
    Dir.chdir(@work_dir) { example.run }
  end

  def make_dirs(*rels)
    rels.each { |rel| FileUtils.mkdir_p(File.join(@work_dir, rel)) }
  end

  describe ".clean_cache" do
    it "removes the generated output and cache directories" do
      make_dirs("assets/images/optimized", ".cache/imgflow")

      expect { described_class.clean_cache }.to output(/removed/).to_stdout

      expect(File.directory?(File.join(@work_dir, "assets/images/optimized"))).to be false
      expect(File.directory?(File.join(@work_dir, ".cache/imgflow"))).to be false
    end

    it "reports when there is nothing to clean" do
      expect { described_class.clean_cache }.to output(/nothing to clean/).to_stdout
    end

    it "does not touch originals or unrelated directories" do
      make_dirs("assets/images/originals", "assets/images/optimized")
      File.write(File.join(@work_dir, "assets/images/originals/keep.jpg"), "data")

      described_class.clean_cache

      expect(File.exist?(File.join(@work_dir, "assets/images/originals/keep.jpg"))).to be true
    end

    it "respects custom output/cache directories from the site config" do
      File.write(File.join(@work_dir, "_config.yml"), <<~YAML)
        imgflow:
          output: custom/generated
          cache_dir: custom/cache
      YAML
      make_dirs("custom/generated", "custom/cache")

      described_class.clean_cache

      expect(File.directory?(File.join(@work_dir, "custom/generated"))).to be false
      expect(File.directory?(File.join(@work_dir, "custom/cache"))).to be false
    ensure
      FileUtils.rm_f(File.join(@work_dir, "_config.yml"))
    end
  end

  describe ".same_content?" do
    it "is true for identical files and false for different or missing ones" do
      File.write(File.join(@work_dir, "a.txt"), "same")
      File.write(File.join(@work_dir, "b.txt"), "same")
      File.write(File.join(@work_dir, "c.txt"), "different")

      expect(described_class.same_content?(File.join(@work_dir, "a.txt"),
                                           File.join(@work_dir, "b.txt"))).to be true
      expect(described_class.same_content?(File.join(@work_dir, "a.txt"),
                                           File.join(@work_dir, "c.txt"))).to be false
      expect(described_class.same_content?(File.join(@work_dir, "a.txt"),
                                           File.join(@work_dir, "ghost.txt"))).to be false
    end
  end

  describe ".builtin_preset_names" do
    it "lists the presets shipped with the gem" do
      names = described_class.builtin_preset_names

      expect(names).not_to be_empty
      names.each do |name|
        expect(File.exist?(File.join(described_class.builtin_presets_dir, "#{name}.yml"))).to be true
      end
    end
  end

  describe ".install_presets" do
    it "installs built-in presets into the site data directory" do
      result = nil
      expect { result = described_class.install_presets }.to output(/installed/).to_stdout

      expect(result[:installed]).not_to be_empty
      result[:installed].each do |name|
        expect(File.exist?(File.join(@work_dir, "_data/imgflow/presets/#{name}.yml"))).to be true
      end
    end

    it "skips modified copies unless overwrite is requested" do
      described_class.install_presets
      name = described_class.builtin_preset_names.first
      site_path = File.join(@work_dir, "_data/imgflow/presets/#{name}.yml")
      File.write(site_path, "user customized content")

      result = described_class.install_presets
      expect(result[:skipped]).to include(name)
      expect(File.read(site_path)).to eq("user customized content")

      result = described_class.install_presets(overwrite: true)
      expect(result[:installed]).to include(name)
      expect(File.read(site_path)).not_to eq("user customized content")
    end
  end

  describe ".list_presets" do
    it "lists presets with their install status without raising" do
      expect { described_class.list_presets }.to output(/built-in presets/).to_stdout
    end

    it "reports not installed, up to date and modified presets" do
      Dir.mktmpdir do |dir|
        Dir.chdir(dir) do
          expect { described_class.list_presets }.to output(/not installed/).to_stdout
          described_class.install_presets
          expect { described_class.list_presets }.to output(/up to date/).to_stdout
          name = described_class.builtin_preset_names.first
          File.write(File.join(dir, "_data/imgflow/presets/#{name}.yml"), "modified")
          expect { described_class.list_presets }.to output(/modified or outdated/).to_stdout
        end
      end
    end
  end

  describe ".cleanable_directories" do
    it "falls back to the default directories when the site config cannot be read" do
      allow(Jekyll).to receive(:configuration).and_raise(StandardError, "boom")

      expect(described_class.cleanable_directories)
        .to eq([JekyllImgFlow::Config::DEFAULT_OUTPUT, JekyllImgFlow::Config::DEFAULT_CACHE_DIR])
    end
  end

  describe "rake task bodies" do
    it "imgflow:presets calls list_presets" do
      allow(described_class).to receive(:list_presets)
      task = Rake::Task["imgflow:presets"]
      task.reenable

      task.invoke

      expect(described_class).to have_received(:list_presets)
    end

    it "imgflow:install_presets passes overwrite through" do
      allow(described_class).to receive(:install_presets)
      task = Rake::Task["imgflow:install_presets"]
      task.reenable

      task.invoke("true")

      expect(described_class).to have_received(:install_presets).with(overwrite: true)
    end

    it "imgflow:install_gallery_templates passes overwrite through" do
      allow(described_class).to receive(:install_gallery_templates)
      task = Rake::Task["imgflow:install_gallery_templates"]
      task.reenable

      task.invoke

      expect(described_class).to have_received(:install_gallery_templates).with(overwrite: false)
    end
  end

  describe "rake task registration" do
    it "defines the imgflow tasks" do
      expect(Rake::Task.task_defined?("imgflow:presets")).to be true
      expect(Rake::Task.task_defined?("imgflow:install_presets")).to be true
      expect(Rake::Task.task_defined?("imgflow:clean")).to be true
    end

    it "imgflow:clean task invokes clean_cache" do
      make_dirs("assets/images/optimized")
      task = Rake::Task["imgflow:clean"]
      task.reenable

      expect { task.invoke }.to output(/removed/).to_stdout
      expect(File.directory?(File.join(@work_dir, "assets/images/optimized"))).to be false
    end
  end
end
