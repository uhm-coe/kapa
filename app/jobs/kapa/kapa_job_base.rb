# Shared job behavior: logs each run to log/jobs.log, emails a failure (with the backtrace) to job_failure_email and
# re-raises it, and writes CSV reports (write_csv). Kapa::KapaJob includes it; an app's ApplicationJob can include it
# too, so the app's own jobs get it (Kapa::KapaJob then includes it only once).
#   class ApplicationJob < ActiveJob::Base
#     include Kapa::KapaJobBase
#   end
# App settings (optional):
#   job_failure_email: gets the failure email. Without it, failures are only logged.
require "csv"

module Kapa::KapaJobBase
  extend ActiveSupport::Concern

  included do
    around_perform do |job, block|
      logger.info "[#{Time.now}] Starting #{job.class.name}"
      block.call
      logger.info "[#{Time.now}] Completed #{job.class.name}"
    rescue StandardError => e
      logger.error "[#{Time.now}] Failed #{job.class.name}: #{e.message}\n#{Array(e.backtrace).join("\n")}"
      notify_failure(e)
      raise
    end
  end

  # One logger for all jobs, so each run does not open log/jobs.log again.
  def self.logger
    @logger ||= ActiveSupport::Logger.new(Rails.root.join("log", "jobs.log")).tap do |l|
      l.formatter = Rails.logger.formatter
    end
  end

  def logger
    Kapa::KapaJobBase.logger
  end

  private

  def notify_failure(error)
    to = Rails.configuration.try(:job_failure_email).presence
    return if to.blank?
    Kapa::KapaMailer.build({:to => to, :subject => "Job Failed: #{self.class.name}", :content_type => "text/plain",
                            :body => "#{self.class.name} failed: #{error.message}\n\n#{Array(error.backtrace).join("\n")}"}).deliver_now
  rescue StandardError => mail_error
    logger.error "Failed to send failure notification email: #{mail_error.message}"
  end

  def write_csv(path, rows)
    return if rows.empty?

    FileUtils.mkdir_p(File.dirname(path))
    CSV.open(path, "w") do |csv|
      csv << rows.first.keys
      rows.each { |row| csv << row.values.map { |v| v.to_s.gsub(/[\r\n]+/, " ") } }
    end
  end
end
