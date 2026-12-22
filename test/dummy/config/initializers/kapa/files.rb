# Be sure to restart your server when you modify this file.
# KAPA files: attachments, PII detection of uploads and PDF rendering.

### Attachments

# Location of attachment files
Rails.configuration.attachment_root = Rails.env.production? ? "/srv/attachments" : Rails.root.join("tmp/attachments")

# Allowed content types
Rails.configuration.attachment_content_types = ["application/pdf", "application/x-pdf", "audio/mpeg", "image/gif", "image/jpeg", "image/png", "text/plain"]

# Directory structure of attachment files
Paperclip::Attachment.default_options[:path] = "#{Rails.configuration.attachment_root}/:class/:attachment/:id_partition/:style.:extension"

# Kapa::ArchiveFilesJob archives files uploaded longer ago than this (default below)
# Rails.configuration.archive_files_after = 10.years

### PII detection (off by default; see CONFIGURATION.md, "PII Detection")

# Rails.configuration.pii_scan_enabled = true                   # scans and redacted copies (default: off)
# Rails.configuration.pii_python = "/opt/presidio/bin/python"   # default
# Rails.configuration.pii_entities = "US_SSN"                   # Presidio entity types, comma separated (default)
# Rails.configuration.pii_score_threshold = 0.4                 # minimum score for a hit when scanning (default)
# Rails.configuration.pii_redact_score_threshold = 0.3          # minimum score for a box in a redacted copy (default)
# Rails.configuration.pii_redact_max_pages = 15                 # longer PDFs are redacted by hand (default)
# Rails.configuration.pii_scan_since = Date.new(2026, 12, 1)    # the nightly sweep skips older files (default: none)
# Rails.configuration.pii_sweep_limit = 200                     # files per sweep run (default)

### PDF (Kapa::Pdf, rendered with WeasyPrint)

# Merged over Kapa::Pdf::DEFAULT_OPTIONS (width/height in inches, margin in mm, zoom, timeout in seconds)
# Rails.configuration.pdf_options = {:width => 8.5, :height => 11, :margin => 10, :zoom => 0.8, :timeout => 30}
# Rails.configuration.pdf_python = "python3"                    # default
