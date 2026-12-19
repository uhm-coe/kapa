# Catch-up for the PII scan, for the app's nightly cron (e.g. runner "Kapa::ScanPendingFilesJob.perform_now").
# Scans uploads with no scan yet (blank status: the job queued at upload was lost, e.g. the server restarted)
# or whose scan failed (ER) or never finished (SC: the process was killed mid-scan; a scan running at that moment
# is scanned twice). Files staff have reviewed (RV) or replaced (RD) are never picked up. Runs only when
# PII detection is on (Rails.configuration.pii_scan_enabled).
# App settings (optional):
#   pii_scan_since: only files created on or after this date (an earlier date backfills older uploads).
#   pii_sweep_limit: at most this many files per run (default 200).
# Scans run one by one in this process (perform_now): a cron runner exits, so queued jobs would be lost.
class Kapa::ScanPendingFilesJob < ::ApplicationJob
  queue_as :default

  def perform
    return unless Kapa::PiiDetector.enabled?
    files = Kapa::File.where(:active => true).where("files.status IS NULL OR files.status IN ('', 'ER', 'SC')")
    files = files.where(:archived_at => nil) if Kapa::File.column_names.include?("archived_at")  # an app's column
    since = Rails.configuration.try(:pii_scan_since)
    files = files.where("files.created_at >= ?", since) if since
    ids = files.order(:id).limit(Rails.configuration.try(:pii_sweep_limit) || 200).pluck(:id)
    logger.info "SSN scan sweep: #{ids.size} file(s)"

    ids.each do |id|
      Kapa::ScanFileForPiiJob.perform_now(id)
    rescue StandardError => e
      # The scan job already logged it (and the app's ApplicationJob may have reported it); go on with the next file.
      logger.error "SSN scan sweep: file #{id} failed: #{e.message}"
    end
  end
end
