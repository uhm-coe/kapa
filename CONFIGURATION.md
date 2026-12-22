# KAPA Configuration

KAPA is configured with `Rails.configuration` settings in the app's initializers. `rails g kapa:install` creates `config/initializers/kapa.rb` (core settings, then the admin UI) and one file per topic in `config/initializers/kapa/`: `users.rb` (users and roles), `authentication.rb` (Authlogic, CAS, LDAP), `files.rb` (attachments, PII detection, PDF) and `mail.rb`. Optional settings are in those files, commented out with their defaults; the sections below explain them.

- [LDAP](#ldap)
- [Jobs](#jobs)
- [PII Detection](#pii-detection)

## LDAP

Enable LDAP authentication and person lookup in `config/initializers/ldap.rb`:

```ruby
Rails.configuration.ldap_base = "ou=people,dc=example,dc=edu"
Rails.configuration.ldap_settings = {
  host: "ldap.example.edu",
  port: 389,
  encryption: { method: :simple_tls },
  auth: {
    username: Rails.application.credentials.ldap_username,
    password: Rails.application.credentials.ldap_password
  }
}
```

KAPA maps LDAP entry attributes to `Person` fields using sensible defaults. Override them if your directory uses different attribute names:

```ruby
Rails.configuration.ldap_person_attr_map = {
  uid:        "uid",           # default — login attribute used for authentication
  first_name: "givenName",     # default
  last_name:  "sn",            # default
  email:      "mail",          # default
  id_number:  "employeeNumber" # override — e.g. "uidNumber", "uhuuid", "employeeID"
}
```

With LDAP configured, `Kapa::Person.lookup(key)` searches the local database first, then falls back to LDAP automatically. The returned person is an unsaved `Person` record — your controller decides whether to persist it.

To authenticate users via LDAP, set `category: "ldap"` on the `User` record. Local password authentication remains available by setting `category: "local"`.

## Jobs

The engine's jobs inherit `Kapa::KapaJob`, which inherits the app's `ApplicationJob` and includes `Kapa::KapaJobBase`. That logs each run to `log/jobs.log`, emails a failure with its backtrace and re-raises it, and adds `write_csv(path, rows)` for reports.

```ruby
Rails.configuration.job_failure_email = "help@example.edu"  # gets failure emails (without it, failures are only logged)
```

To give the app's own jobs the same behavior, include it in `ApplicationJob`:

```ruby
class ApplicationJob < ActiveJob::Base
  include Kapa::KapaJobBase
end
```

### Archiving files

`Kapa::ArchiveFilesJob` archives files uploaded more than `archive_files_after` ago by setting their `archived_at`. The file's data stays on disk; the files list and the person page show "This file has been archived" instead of a link (`Kapa::File#archived?`), and the PII sweep skips archived files. Run it from the app's nightly cron:

```ruby
runner "Kapa::ArchiveFilesJob.perform_now"
```

```ruby
Rails.configuration.archive_files_after = 10.years  # default
```

## PII Detection

KAPA can check uploaded files for personal information, such as Social Security Numbers, with [Presidio](https://github.com/data-privacy-stack/presidio), and make redacted copies. Everything runs on the server: text and images never leave it, and results hold counts and page numbers, never the matched values. Detection is pattern-based and can be wrong both ways, so treat a result as "may contain". It is off by default.

### Server requirements

See `provision/docker/Dockerfile.dev` for the same steps in Docker.

```
sudo apt install poppler-utils tesseract-ocr python3-venv libgl1
sudo python3 -m venv /opt/presidio
sudo /opt/presidio/bin/pip install presidio-analyzer==2.2.366 presidio-anonymizer==2.2.366 presidio-image-redactor==0.0.62 pytesseract==0.3.13 pillow==13.0.0
sudo /opt/presidio/bin/pip install https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl
```

### Settings

Only `pii_scan_enabled` is needed to turn it on; the rest are optional.

```ruby
Rails.configuration.pii_scan_enabled = true                   # scans and redacted copies (default: off)
Rails.configuration.pii_python = "/opt/presidio/bin/python"   # default
Rails.configuration.pii_entities = "US_SSN"                   # Presidio entity types, comma separated (default)
Rails.configuration.pii_score_threshold = 0.4                 # minimum score for a hit when scanning (default)
Rails.configuration.pii_redact_score_threshold = 0.3          # redaction: lower, an extra box is better than a miss
Rails.configuration.pii_redact_max_pages = 15                 # longer PDFs are redacted by hand
Rails.configuration.pii_scan_since = Date.new(2026, 12, 1)    # the nightly sweep skips older files (default: none, so it backfills)
Rails.configuration.pii_sweep_limit = 200                     # files per sweep run (default)
```

The thresholds were tuned for `US_SSN` (a labeled bare 9-digit number scores 0.4, an unlabeled one 0.05). When adding entity types (for example `US_DRIVER_LICENSE`, `US_BANK_NUMBER`), add fixtures for them and re-tune (see [Tests and tuning](#tests-and-tuning)).

### Scanning uploads

After an upload, the app queues a scan:

```ruby
Kapa::ScanFileForPiiJob.queue(file, context: {program_id: 1})
```

`context` is whatever the app needs later to decide whom to tell; the engine only passes it back to `notify` (below). The admin upload (`Kapa::FilesController#create`) and a replaced file queue a scan themselves, without context.

The job never changes the file. It records the result in the file's `scan_status` column, a `scan_status` property code (the property rows come with the engine's migrations), and in `ssn_scan` (count, pages, ...). The file's `status` column is left for the app.

| Code | Meaning | Badge |
|------|---------|-------|
| `PI` | Possible PII | red |
| `NR` | Needs review: the scan could not read the file reliably | yellow |
| `NF` | No PII detected | green |
| `RV` | Reviewed by staff | green |
| `RD` | Redacted: a replaced file was re-scanned clean | green |
| `UN` | Not scanned: the file type is not supported | yellow |
| `ER` | Scan failed | yellow |
| `SC` | Scanning: set when the scan starts | yellow |

`Kapa::File#scan_status_desc`, `#ssn_scan` and `#ssn_flagged?` (`PI` or `NR`) read the result, and `Kapa::File.search` filters by `filter.scan_status`.

### Nightly sweep

`Kapa::ScanPendingFilesJob` catches up files with no scan, a failed one, or one left on `SC` by a killed process. Run it from the app's nightly cron, for example with whenever:

```ruby
runner "Kapa::ScanPendingFilesJob.perform_now"
```

It scans files created on or after `pii_scan_since`, at most `pii_sweep_limit` per run.

### Notifications

The engine only logs a hit. To send a notice, override `Kapa::ScanFileForPiiJob` in the app's `app/jobs/kapa/scan_file_for_pii_job.rb`, as with models:

```ruby
class Kapa::ScanFileForPiiJob < Kapa::KapaJob
  include Kapa::ScanFileForPiiJobBase

  def notify(file, result, context)
    to = Program.find_by(id: context[:program_id])&.contact_email || "help@example.edu"
    Kapa::KapaMailer.build_from_content("file_ssn_detected", {to: to},
      {file_name: file.name, file_id: file.to_param, match_count: result[:count], pages: Array(result[:pages]).join(", ")}).deliver_now
  end
end
```

`result` has `:count`, `:pages` and `:low_quality`, never the matched values; `context` is `{}` when none was passed. An error in `notify` is logged and does not fail the scan.

After a run that picked up files, the sweep calls `notify(summary)` with `{scanned: [file ids], failed: {file id => error message}}`, which only logs. To send a summary, override `Kapa::ScanPendingFilesJob` (`include Kapa::ScanPendingFilesJobBase`) the same way.

### Admin pages

- **Badges:** scanned files get a status badge (`kapa/files/_pii_badge`) on the files list and the person page, colored as in the table above.
- **File page:** a flagged file explains the flag (`_pii_flag`) and offers **Mark reviewed** (`PUT /kapa/files/:id/reviewed`, update permission).
- **Redacted copy:** **Download redacted version** (`GET /kapa/files/:id/redacted`, read permission; `_redacted_button`) makes a copy during the request and sends it. Nothing is stored and the original is unchanged.
- **Replace file:** replacing a file's data keeps its title and queues a re-scan; a clean one marks it Redacted.

### Building blocks

The jobs and pages above are built from these, which the app can also call directly:

- `Kapa::FileTextExtractor.prepare(path, content_type, tmpdir:)` returns `{:text => ...}` (PDF text layer, Word/Excel/PowerPoint/ODF, plain text), `{:images => [paths]}` (images, and PDFs with scanned pages, rendered into `tmpdir`), or `nil` (not supported or unreadable).
- `Kapa::PiiDetector.scan(input)` takes that input and returns `{:count, :max_score, :entities => {"US_SSN" => 2}, :pages, :ocr, :ocr_confidence, :low_quality}`. Images are OCRed with Tesseract. `low_quality` means the OCR could not read the file reliably, so "nothing found" should not be trusted. Raises `Kapa::PiiDetector::Unavailable` when the scan cannot run.
- `Kapa::PiiRedactor.redact(path, content_type, tmpdir:)` writes a copy to `tmpdir` with the hits blacked out (PDFs become image-only PDFs; images keep their type) or replaced (plain text), and returns `{:count, :pages, :path, :content_type, :extension}`. Raises `Unsupported` or `TooLarge` for files it does not handle.

### Tests and tuning

The tests in `test/lib/kapa` use the documents in `test/fixtures/files`, which hold only fake numbers. They are made by `generate.py` there, with an `expected.yml` of expected results; the tests that run Presidio are skipped when it is not installed. `python3 test/fixtures/files/generate.py --samples` also writes a larger, uncommitted tuning set to `tmp/pii_samples`, and `bin/rails runner test/fixtures/files/evaluate.rb` prints misses, false alarms and scan time for both sets.
