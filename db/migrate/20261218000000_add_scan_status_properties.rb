class AddFileStatusProperties < ActiveRecord::Migration[8.1]
  # file_status codes of the PII scan (Kapa::ScanFileForPiiJob), shown by Kapa::File#status_desc and the files filter.
  # An app that already added some of these rows keeps them as they are.
  STATUSES = [
    ["PI", "Possible PII"],
    ["NR", "Needs review"],
    ["NF", "No PII detected"],
    ["RV", "Reviewed"],
    ["RD", "Redacted"],
    ["UN", "Not scanned"],
    ["ER", "Scan failed"],
    ["SC", "Scanning"]
  ]

  def up
    STATUSES.each.with_index(1) do |(code, description), sequence|
      next if select_value("SELECT 1 FROM properties WHERE name = 'file_status' AND code = #{connection.quote(code)}")
      execute "INSERT INTO properties (name, code, description, sequence, active, created_at, updated_at)
               VALUES ('file_status', #{connection.quote(code)}, #{connection.quote(description)}, #{sequence}, TRUE, NOW(), NOW())"
    end
  end

  def down
    execute "DELETE FROM properties WHERE name = 'file_status'"
  end
end
