class AddArchivedAtToFiles < ActiveRecord::Migration[8.1]
  # When Kapa::ArchiveFilesJob archived the file. Some apps added this column themselves; it is kept as is.
  def up
    add_column :files, :archived_at, :datetime unless column_exists?(:files, :archived_at)
  end

  def down
    remove_column :files, :archived_at if column_exists?(:files, :archived_at)
  end
end
