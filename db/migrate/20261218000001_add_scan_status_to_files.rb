class AddScanStatusToFiles < ActiveRecord::Migration[8.1]
  # The PII scan's result code (Kapa::ScanFileForPiiJob) gets its own column, so status is left for the app.
  # Files already scanned have the code in status; it is moved over.
  SCAN_CODES = "'PI', 'NR', 'NF', 'RV', 'RD', 'UN', 'ER', 'SC'"

  def up
    add_column :files, :scan_status, :string, :after => :status
    add_index :files, :scan_status
    execute "UPDATE files SET scan_status = status, status = NULL WHERE status IN (#{SCAN_CODES})"
  end

  def down
    execute "UPDATE files SET status = scan_status WHERE scan_status IS NOT NULL"
    remove_index :files, :scan_status
    remove_column :files, :scan_status
  end
end
