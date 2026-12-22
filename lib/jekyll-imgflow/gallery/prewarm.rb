# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Generates the missing gallery images on several threads before rendering.
    # Rendering asks for images one at a time, which leaves most of the machine
    # idle on a first build. Each thread has its own provider (a provider holds the
    # pending operations) and the manifest is only touched by the calling thread.
    #
    # Publication stays usage-driven: only images a page asks for reach the site.
    class Prewarm
      PROGRESS_EVERY = 100

      Job = Struct.new(:key, :params, :digest, :input, :output, keyword_init: true)

      # @param workers [Array<OperationProcessor>] one per thread, without a manifest
      # @param recorder [OperationProcessor] registers finished images in the manifest
      def initialize(workers, recorder, manifest)
        @workers = workers
        @recorder = recorder
        @manifest = manifest
      end

      def run(jobs)
        queue = Queue.new
        jobs.each { |job| queue << job }
        queue.close
        results = Queue.new
        Jekyll.logger.info "ImgFlow gallery:", "generating #{jobs.size} image(s) on #{@workers.size} threads"
        threads = @workers.map { |worker| Thread.new { work(worker, queue, results) } }
        collect(results, jobs.size)
        threads.each(&:join)
      ensure
        # Also after an interrupt, so the next build continues where this one stopped.
        @manifest&.save
      end

      private

      def work(worker, queue, results)
        while (job = queue.pop)
          done = false
          begin
            generate(worker, job)
            done = true
          rescue StandardError => e
            # Rendering tries again and reports the error there, once.
            Jekyll.logger.debug "ImgFlow gallery:", "not generated ahead: #{e.message}"
          ensure
            results << (done && job)
          end
        end
      end

      def generate(worker, job)
        operation = { type: :resize, params: job.params, file_digest: job.digest, force_processing: true }
        worker.process_operation(job.key, operation, job.input)
      end

      def collect(results, total)
        1.upto(total) do |count|
          job = results.pop
          record(job) if job
          Jekyll.logger.info "ImgFlow gallery:", "#{count}/#{total} images" if (count % PROGRESS_EVERY).zero?
        end
      end

      def record(job)
        type = @recorder.determine_version_type(job.params)
        @recorder.register_manifest(job.key, File.basename(job.output), job.params, type, nil,
                                    job.digest, @recorder.output_subdir(job.key))
      end
    end
  end
end
