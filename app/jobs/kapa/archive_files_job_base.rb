# Archives files uploaded more than archive_files_after ago, for the app's nightly cron
# (e.g. runner "Kapa::ArchiveFilesJob.perform_now"). Archiving only sets archived_at: the file's data stays on disk,
# and the admin pages stop linking to it (Kapa::File#archived?).
# App settings (optional):
#   archive_files_after: how old a file must be to be archived (default 10 years).
module Kapa::ArchiveFilesJobBase
  extend ActiveSupport::Concern

  def perform
    cutoff = (Rails.configuration.try(:archive_files_after) || 10.years).ago
    files = Kapa::File.where("created_at < ? AND archived_at IS NULL", cutoff)
    logger.info "Archiving #{files.count} files uploaded before #{cutoff}"

    files.each do |file|
      # Not save: archiving must not change updated_at (the document date) or fail on an old record's validations.
      file.update_column(:archived_at, Time.current)
      logger.info "Archived file #{file.id}: #{file.data.path}"
    end
  end
end
