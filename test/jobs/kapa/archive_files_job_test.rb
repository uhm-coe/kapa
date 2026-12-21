require "test_helper"

# Kapa::ArchiveFilesJob (nightly) sets archived_at on files uploaded more than archive_files_after ago.
class Kapa::ArchiveFilesJobTest < ActiveSupport::TestCase
  setup do
    @archive_files_after = Rails.configuration.try(:archive_files_after)
    @person = Kapa::Person.create!(:first_name => "Jane", :last_name => "Sample")
  end

  teardown do
    Rails.configuration.archive_files_after = @archive_files_after
  end

  # A file row without an attachment, uploaded created_at.
  def file(created_at:, **attributes)
    @person.files.create!({:name => "doc", :active => true}.merge(attributes)).tap { |f| f.update_column(:created_at, created_at) }
  end

  test "archives files older than 10 years by default" do
    old, recent = file(created_at: 11.years.ago), file(created_at: 9.years.ago)
    Kapa::ArchiveFilesJob.perform_now
    assert old.reload.archived?
    assert_not recent.reload.archived?
  end

  test "archives files older than archive_files_after" do
    Rails.configuration.archive_files_after = 1.year
    old = file(created_at: 2.years.ago)
    Kapa::ArchiveFilesJob.perform_now
    assert old.reload.archived?
  end

  test "keeps the date of a file already archived, and does not change updated_at" do
    archived_at = 1.year.ago.change(:usec => 0)
    archived = file(created_at: 11.years.ago, archived_at: archived_at)
    old = file(created_at: 11.years.ago)
    updated_at = old.reload.updated_at
    Kapa::ArchiveFilesJob.perform_now
    assert_equal archived_at, archived.reload.archived_at
    assert_equal updated_at, old.reload.updated_at
  end
end
