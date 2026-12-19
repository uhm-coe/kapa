# KAPA

A Rails engine for building institutional data management applications on top of an existing LDAP directory.

If your organization already has LDAP (universities, hospitals, government agencies, enterprises), KAPA bridges that identity source to a local person database and lets you attach structured data — forms, files, documents, and custom records — to those people. Access to records is controlled by department and role, matching how real organizations are structured.

```
LDAP (source of truth for identity)
    ↓  search / import via Person.lookup
Person (local mirror — name, contact info, ID)
    ↓  associations
Files · Forms · Letters · your own ActiveRecord models
```

KAPA handles the back-office plumbing so you can focus on your domain. Mount the engine, add your own models (courses, registrations, projects — whatever your organization needs), and inherit a working administrative portal with authentication, document management, and access control already in place.

Used in production at the [College of Education, University of Hawaiʻi at Mānoa](https://coe.hawaii.edu/assist/work/kapa/).

## What you get out of the box

**Person Registry**
Central record for people in your system — name, contact info, ID number, address normalization, and type classification. Each person record links to their documents, forms, files, and assigned users.

**Dynamic Forms**
Build form templates with custom fields through the admin UI. Forms are submitted, locked, and tracked against person records with full history. File attachments per form are supported.

**Document Generation**
Template-based letter and document generation. Define reusable text templates with merge fields, generate personalized documents, and attach them to person records.

**File Management**
File upload and attachment to any record — persons, forms, or your own custom models via polymorphic associations.

**Role-Based Access Control**
User accounts with department scoping, configurable access levels per feature area, and per-record user assignments. Supports local authentication (scrypt), LDAP, and CAS single sign-on.

**Configurable Property Tables**
Manage dropdown options and lookup values through the admin UI without code changes — statuses, types, terms, and any categorical data your organization uses.

**Notifications and Messaging**
Internal notification and messaging system for staff communication around records and tasks.

**Reports**
Built-in pivot table and C3 chart support for building tabular and visual reports against your data.

## Getting Started

### Requirements

- Ruby 3.x
- Rails 8.1
- MySQL

### Installation

1. Create a new Rails application:

   ```
   rails new your_app --database=mysql --asset-pipeline sprockets --skip-javascript
   ```

2. Add KAPA to your `Gemfile` and run `bundle install`:

   ```ruby
   gem 'kapa', github: 'uhm-coe/kapa', branch: 'master'
   ```

3. Install configuration files:

   ```
   rails g kapa:install
   ```

4. Set up the database:

   ```
   rails db:migrate
   rails db:seed
   ```

5. Start the server and log in:

   Open `http://localhost:3000` in your browser. Log in with `admin` / `admin` (defined in `db/seeds.rb` — change this immediately in production).

### LDAP Configuration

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

### PII Detection

KAPA can check files for personal information, such as Social Security Numbers, with [Presidio](https://github.com/data-privacy-stack/presidio), and make redacted copies. Everything runs on the server: text and images never leave it, and results hold counts and page numbers, never the matched values. Detection is pattern-based and can be wrong both ways, so treat a result as "may contain".

- `Kapa::FileTextExtractor.prepare(path, content_type, tmpdir:)` returns `{:text => ...}` (PDF text layer, Word/Excel/PowerPoint/ODF, plain text), `{:images => [paths]}` (images, and PDFs with scanned pages, rendered into `tmpdir`), or `nil` (not supported or unreadable).
- `Kapa::PiiDetector.scan(input)` takes that input and returns `{:count, :max_score, :entities => {"US_SSN" => 2}, :pages, :ocr, :ocr_confidence, :low_quality}`. Images are OCRed with Tesseract. `low_quality` means the OCR could not read the file reliably, so "nothing found" should not be trusted. Raises `Kapa::PiiDetector::Unavailable` when the scan cannot run.
- `Kapa::PiiRedactor.redact(path, content_type, tmpdir:)` writes a copy to `tmpdir` with the hits blacked out (PDFs become image-only PDFs; images keep their type) or replaced (plain text), and returns `{:count, :pages, :path, :content_type, :extension}`. Raises `Unsupported` or `TooLarge` for files it does not handle.

**Scanning uploads** (on with `Rails.configuration.pii_scan_enabled = true`, off by default):

- After an upload, the app calls `Kapa::ScanFileForPiiJob.queue(file, context: {...})`. `context` is whatever the app needs later to decide whom to tell (for example `{program_id: 1}`); the engine only passes it back to `notify`. The admin upload (`Kapa::FilesController#create`), a replaced file and `Kapa::ScanPendingFilesJob` pass none. The job (`perform_later`) records the result in the file's `scan_status`, a `scan_status` property code (`PI` possible PII, `NR` needs review, `NF` none detected, `RV` reviewed, `RD` redacted, `UN` not scanned, `ER` scan failed, `SC` scanning: set when the scan starts), and in `ssn_scan` (count, pages, ...), and calls `notify(file, result, context)` on a hit. It never changes the file. `Kapa::File#scan_status_desc`, `#ssn_scan` and `#ssn_flagged?` read the result, and `Kapa::File.search` filters by `filter.scan_status`.
- `Kapa::ScanPendingFilesJob` catches up files with no scan, a failed one, or one left on `SC` by a killed process; run it from the app's nightly cron (`runner "Kapa::ScanPendingFilesJob.perform_now"`). After a run that picked up files it calls `notify(summary)` (`{scanned: [file ids], failed: {file id => error message}}`), which only logs; the app overrides `Kapa::ScanPendingFilesJob` (`include Kapa::ScanPendingFilesJobBase`) the same way to send a summary.
- In the admin, scanned files get a status badge (`kapa/files/_pii_badge`) on the files list and the person page: red for `PI`; yellow for `NR`, `UN`, `ER` and `SC`; green for `NF`, `RV` and `RD`. The file page explains a flag (`_pii_flag`). `PUT /kapa/files/:id/reviewed` marks a flagged file reviewed (update permission). `GET /kapa/files/:id/redacted` sends a redacted copy made during the request (read permission; `_redacted_button`); nothing is stored and the original is unchanged. Replacing a file's data keeps its title and queues a re-scan; a clean one marks it Redacted.
- The jobs inherit `Kapa::KapaJob` (see "Jobs"). The `scan_status` property rows come with the engine's migrations. `status` is left for the app.
- **Notifications are the app's.** The engine's `notify` only logs. To send a notice, the app overrides `Kapa::ScanFileForPiiJob` in `app/jobs/kapa/scan_file_for_pii_job.rb`, as with models. `result` has `:count`, `:pages` and `:low_quality`, never the matched values; `context` is `{}` when none was passed. An error in `notify` is logged and does not fail the scan.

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

Requirements on the server (see `provision/docker/Dockerfile.dev`):

```
sudo apt install poppler-utils tesseract-ocr python3-venv libgl1
sudo python3 -m venv /opt/presidio
sudo /opt/presidio/bin/pip install presidio-analyzer==2.2.366 presidio-anonymizer==2.2.366 presidio-image-redactor==0.0.62 pytesseract==0.3.13 pillow==13.0.0
sudo /opt/presidio/bin/pip install https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl
```

Settings (all optional):

```ruby
Rails.configuration.pii_python = "/opt/presidio/bin/python"
Rails.configuration.pii_entities = "US_SSN"             # Presidio entity types, comma separated
Rails.configuration.pii_score_threshold = 0.4           # minimum score for a hit (scan)
Rails.configuration.pii_redact_score_threshold = 0.3    # redaction: lower, an extra box is better than a miss
Rails.configuration.pii_redact_max_pages = 15           # longer PDFs are redacted by hand
Rails.configuration.pii_scan_enabled = true                                # scans and redacted copies (default: off)
Rails.configuration.pii_scan_since = Date.new(2026, 12, 1)                  # the sweep skips older files (default: none, so it backfills)
Rails.configuration.pii_sweep_limit = 200                                   # files per sweep run
```

The thresholds were tuned for `US_SSN` (a labeled bare 9-digit number scores 0.4, an unlabeled one 0.05). When adding entity types (for example `US_DRIVER_LICENSE`, `US_BANK_NUMBER`), add fixtures for them and re-tune.

**Tests and tuning.** The tests in `test/lib/kapa` use the documents in `test/fixtures/files`, which hold only fake numbers. They are made by `generate.py` there, with an `expected.yml` of expected results; the tests that run Presidio are skipped when it is not installed. `python3 test/fixtures/files/generate.py --samples` also writes a larger, uncommitted tuning set to `tmp/pii_samples`, and `bin/rails runner test/fixtures/files/evaluate.rb` prints misses, false alarms and scan time for both sets.

## Customization

KAPA is designed to be extended, not forked. All controllers, models, and views can be overridden in your application without touching the engine source.

### Generating a new resource

The scaffold generator creates a migration, model, controller, and Bootstrap views wired to KAPA's access control and form helpers:

```
rails g kapa:scaffold ProjectApplication title:string status:string note:text
```

This generates:

- A migration with the given columns plus `dept`, `yml`, `json`, and timestamps
- A model inheriting from `Kapa::KapaModel`
- A controller with full CRUD inheriting from `Kapa::KapaController`
- Bootstrap views: index (paginated table with search modal), show (tabbed form), new, and a reusable form partial
- A route entry in `config/routes.rb` and a permission entry in `config/initializers/kapa.rb`

After generating, restart the server and run `rake kapa:admin:user_role` to grant the admin role access to the new resource.

### Extending built-in models and controllers

KAPA uses `ActiveSupport::Concern` for all  built-in models and controllers, keeping the baseline separate from your customizations. To extend a model:

```
rails g kapa:cp models/kapa/person.rb
```

Then add your methods to the copied file:

```ruby
# app/models/kapa/person.rb
class Kapa::Person < Kapa::KapaModel
  include Kapa::PersonBase

  def full_name_with_id
    "#{full_name} (#{id_number})"
  end
end
```

The same pattern applies to controllers — copy the base controller and add or override actions as needed.

### Overriding built-in views

Rails checks your application's `app/views` before the engine. Copy any view file to the same relative path in your app and edit from there.

Use the `kapa:cp` generator to copy engine files into your app:

```
rails g kapa:cp views/kapa/layouts/kapa.html.erb
```

## Development

The engine is developed and tested against the dummy app in `test/dummy`. Tests are Minitest integration, controller, and model tests and need a MySQL database.

### Jobs

The engine's jobs inherit `Kapa::KapaJob`, which inherits the app's `ApplicationJob` and includes `Kapa::KapaJobBase`. That logs each run to `log/jobs.log`, emails a failure with its backtrace to `Rails.configuration.job_failure_email` (without it, failures are only logged) and re-raises it, and adds `write_csv(path, rows)` for reports. To give the app's own jobs the same behavior, include it in `ApplicationJob`:

```ruby
class ApplicationJob < ActiveJob::Base
  include Kapa::KapaJobBase
end
```

### Docker

`compose.yaml` runs MySQL and a development container with Ruby, WeasyPrint, and Chromium. Its ports (3001 for the app, 3307 for MySQL) differ from a host app's, so both can run at once.

The dummy app's `test/dummy/config/database.yml` is checked in: it connects as `admin` / `admin` to `DB_HOST` (set to `db` by `compose.yaml`, `localhost` otherwise). To use a different database, set `DATABASE_URL` (for example `mysql2://user:password@host/kapa_dummy_test`) rather than editing the file.

Set up once (installs gems, creates the databases):

```
docker compose build
docker compose run --rm web test/dummy/bin/setup
```

Run the tests:

```
docker compose run --rm web bin/rails test
```

Run one file or one test by line number:

```
docker compose run --rm web bin/rails test test/controllers/kapa/forms_controller_test.rb
docker compose run --rm web bin/rails test test/controllers/kapa/forms_controller_test.rb:14
```

Start the dummy app at `http://localhost:3001` with `docker compose up`, and log in with `admin` / `admin`.

### Without Docker

With Ruby and MySQL installed locally and a MySQL user `admin` / `admin`, run the same commands without the `docker compose run --rm web` prefix:

```
test/dummy/bin/setup
bin/rails test
```

## License

Licensed under the GNU GPL v3.
Copyright: College of Education, University of Hawaiʻi at Mānoa
