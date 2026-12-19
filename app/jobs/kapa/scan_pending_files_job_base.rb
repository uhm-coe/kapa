# Catch-up for the PII scan, for the app's nightly cron (e.g. runner "Kapa::ScanPendingFilesJob.perform_now").
# Scans uploads with no scan yet (blank scan_status: the job queued at upload was lost, e.g. the server restarted)
# or whose scan failed (ER) or never finished (SC: the process was killed mid-scan; a scan running at that moment
# is scanned twice). Files staff have reviewed (RV) or replaced (RD) are never picked up. Runs only when
# PII detection is on (Rails.configuration.pii_scan_enabled).
# App settings (optional):
#   pii_scan_since: only files created on or after this date (an earlier date backfills older uploads).
#   pii_sweep_limit: at most this many files per run (default 200).
# Scans run one by one in this process (perform_now): a cron runner exits, so queued jobs would be lost. Each hit is
# notified by Kapa::ScanFileForPiiJob#notify; after a run with files, notify(summary) gets the run's summary, which
# only logs. The app sends a summary by overriding notify in its own Kapa::ScanPendingFilesJob.
module Kapa::ScanPendingFilesJobBase
  extend ActiveSupport::Concern

  def perform
    return unless Kapa::PiiDetector.enabled?
    files = Kapa::File.where(:active => true).where("files.scan_status IS NULL OR files.scan_status IN ('', 'ER', 'SC')")
    files = files.where(:archived_at => nil) if Kapa::File.column_names.include?("archived_at")  # an app's column
    since = Rails.configuration.try(:pii_scan_since)
    files = files.where("files.created_at >= ?", since) if since
    ids = files.order(:id).limit(Rails.configuration.try(:pii_sweep_limit) || 200).pluck(:id)
    logger.info "SSN scan sweep: #{ids.size} file(s)"

    failed = {}
    ids.each do |id|
      Kapa::ScanFileForPiiJob.perform_now(id)
    rescue StandardError => e
      # The scan job already logged it (and Kapa::KapaJobBase emailed it); go on with the next file.
      logger.error "SSN scan sweep: file #{id} failed: #{e.message}"
      failed[id] = e.message
    end
    return if ids.empty?

    begin
      notify(:scanned => ids - failed.keys, :failed => failed)
    rescue StandardError => e
      logger.error "SSN scan sweep: the notification failed: #{e.message}"
    end
  end

  # Called after a run that picked up files. summary: {:scanned => [file ids], :failed => {file id => error message}}.
  # The files' scan_status holds each result (e.g. Kapa::File.where(:id => summary[:scanned], :scan_status => "PI")). The app
  # overrides it to send a summary.
  def notify(summary)
    logger.info "SSN scan sweep: #{summary[:scanned].size} scanned, #{summary[:failed].size} failed"
  end
end
