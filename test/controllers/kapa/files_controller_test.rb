require 'test_helper'

class Kapa::FilesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @pii_scan_enabled, Rails.configuration.pii_scan_enabled = Rails.configuration.try(:pii_scan_enabled), true
    log_in_as_admin
    @person = Kapa::Person.find(1)
  end

  teardown do
    Rails.configuration.pii_scan_enabled = @pii_scan_enabled
    FileUtils.rm_rf(File.join(Rails.configuration.attachment_root.to_s, "kapa", "files"))
  end

  def upload
    fixture_file_upload("sample.pdf", "application/pdf")
  end

  def create_file
    Kapa::File.create!(name: "Sample", person: @person, data: file_fixture("sample.pdf").open)
  end

  test "create uploads a file" do
    assert_difference("Kapa::File.count") do
      post kapa_files_path, params: { file: { person_id: @person.id, data: upload }, return_path: kapa_person_path(@person) }
    end
    file = Kapa::File.last
    assert_redirected_to kapa_person_path(@person)
    assert_equal "File was successfully uploaded.", flash[:notice]
    assert_equal "sample.pdf", file.name
    assert_equal "admin", file.uploaded_by
    assert_enqueued_with(job: Kapa::ScanFileForPiiJob, args: [file.id, false, nil])
  end

  test "create without a file does not save" do
    assert_no_difference("Kapa::File.count") do
      post kapa_files_path, params: { file: { person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_match "No file was specified", flash[:warning]
  end

  test "show" do
    file = create_file
    get kapa_file_path(file)
    assert_response :success
    assert_includes response.body, "Sample"
  end

  test "show downloads the file" do
    file = create_file
    get kapa_file_path(file, format: :file)
    assert_response :success
    assert_equal file_fixture("sample.pdf").binread, response.body
    assert_equal "application/pdf", response.media_type
  end

  test "update" do
    file = create_file
    patch kapa_file_path(file), params: { file: { name: "Renamed", note: "Checked" } }
    assert_redirected_to kapa_person_path(id: @person, artifacts_modal: "show")
    file.reload
    assert_equal "Renamed", file.name
    assert_equal "Checked", file.note
  end

  test "destroy" do
    file = create_file
    assert_difference("Kapa::File.count", -1) do
      delete kapa_file_path(file)
    end
    assert_response :success
  end

  test "create a letter from a template" do
    content = Kapa::Content.find_by!(title: "Sample Letter")
    assert_difference("Kapa::File.count") do
      post kapa_files_path, params: { content_id: content.id, file: { person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_redirected_to kapa_person_path(@person)
    assert_equal "Letter was successfully created.", flash[:notice]

    file = Kapa::File.last
    assert_equal @person, file.person
    assert_equal "Sample Letter.pdf", file.name
    assert_equal "application/pdf", file.content_type
    assert_equal "admin", file.uploaded_by
    assert File.binread(file.data.path).start_with?("%PDF")
  end

  test "create a letter renders the person's details" do
    content = Kapa::Content.find_by!(title: "Sample Letter")
    html = nil
    stub_singleton(Kapa::Pdf, :from_html, ->(source, *) { html = source; "%PDF-1.4 stub" }) do
      post kapa_files_path, params: { content_id: content.id, file: { person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_includes html, @person.full_name(:ordered)
  end

  test "create a letter reports a PDF error" do
    content = Kapa::Content.find_by!(title: "Sample Letter")
    assert_no_difference("Kapa::File.count") do
      stub_singleton(Kapa::Pdf, :from_html, ->(*) { raise Kapa::Pdf::Error, "boom" }) do
        post kapa_files_path, params: { content_id: content.id, file: { person_id: @person.id }, return_path: kapa_person_path(@person) }
      end
    end
    assert_redirected_to kapa_person_path(@person)
    assert_equal "Failed to generate the letter.", flash[:alert]
  end

  test "create a letter refuses an inactive template" do
    content = Kapa::Content.find_by!(title: "Sample Letter")
    content.update_column(:active, false)
    assert_no_difference("Kapa::File.count") do
      post kapa_files_path, params: { content_id: content.id, file: { person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_response :not_found
  end

  test "replace file keeps the title, resets the PII scan, and queues a re-scan" do
    file = create_file
    file.update!(scan_status: "PI")
    file.update_serialized_attributes!(:ssn_scan, count: 1)
    patch kapa_file_path(file), params: { file: { data: fixture_file_upload("text_no_ssn.pdf", "application/pdf") } }
    file.reload
    assert_equal "Sample", file.name
    assert_equal "text_no_ssn.pdf", file.data_file_name
    assert_equal "admin", file.uploaded_by
    assert_nil file.scan_status
    assert_equal({}, file.ssn_scan)
    assert_equal file_fixture("text_no_ssn.pdf").binread, File.binread(file.data.path)
    assert_enqueued_with(job: Kapa::ScanFileForPiiJob, args: [file.id, true, nil])
  end

  test "replace file uses a new title when one is given" do
    file = create_file
    patch kapa_file_path(file), params: { file: { name: "Redacted transcript", data: upload } }
    assert_equal "Redacted transcript", file.reload.name
  end

  test "replace file queues nothing when PII detection is off" do
    Rails.configuration.pii_scan_enabled = false
    file = create_file
    patch kapa_file_path(file), params: { file: { data: upload } }
    assert_no_enqueued_jobs
  end

  test "editing without a new file keeps the PII scan" do
    file = create_file
    file.update!(scan_status: "PI")
    patch kapa_file_path(file), params: { file: { name: "Renamed" } }
    assert_equal "PI", file.reload.scan_status
    assert_no_enqueued_jobs
  end

  test "reviewed marks a flagged file RV and records who" do
    file = create_file
    file.update!(scan_status: "PI")
    file.update_serialized_attributes!(:ssn_scan, count: 1)
    put kapa_file_reviewed_path(id: file)
    assert_redirected_to kapa_file_path(id: file)
    file.reload
    assert_equal "RV", file.scan_status
    assert_equal "admin", file.ssn_scan[:reviewed_by]
    assert_equal 1, file.ssn_scan[:count]
  end

  test "reviewed leaves a file that is not flagged alone" do
    file = create_file
    file.update!(scan_status: "NF")
    put kapa_file_reviewed_path(id: file)
    assert_equal "NF", file.reload.scan_status
  end

  test "reviewed needs update permission" do
    file = create_file
    file.update!(scan_status: "PI")
    log_in(create_user(uid: "nobody", role: "None"))
    put kapa_file_reviewed_path(id: file)
    assert_redirected_to kapa_error_path
    assert_equal "PI", file.reload.scan_status
  end

  test "redacted redirects when PII detection is off" do
    Rails.configuration.pii_scan_enabled = false
    file = create_file
    get kapa_file_redacted_path(id: file)
    assert_redirected_to kapa_file_path(id: file)
    assert_equal "PII detection is turned off.", flash[:alert]
  end

  test "show offers the redacted copy only when PII detection is on" do
    file = create_file
    get kapa_file_path(file)
    assert_select "ul.dropdown-menu li a.redacted_link"
    Rails.configuration.pii_scan_enabled = false
    get kapa_file_path(file)
    assert_select "a.redacted_link", false
  end

  test "show explains a flagged file and offers Mark reviewed" do
    file = create_file
    file.update!(scan_status: "PI")
    file.update_serialized_attributes!(:ssn_scan, count: 2, pages: [1, 3])
    get kapa_file_path(file)
    assert_select "div.alert-danger", text: /on page\(s\) 1, 3/
    assert_includes response.body, "2 possible Social Security Numbers"
    assert_select "form[action='#{kapa_file_reviewed_path(id: file)}']"
    assert_select "div.alert-danger a.redacted_link[href='#{kapa_file_redacted_path(id: file)}']"
    assert_equal 1, response.body.scan('$(".redacted_link").on("click"').size
  end

  test "the person page's PII badge is red, yellow or green by status, and absent before a scan" do
    file = create_file
    {"PI" => "label-danger", "NR" => "label-warning", "UN" => "label-warning", "ER" => "label-warning",
     "SC" => "label-warning", "NF" => "label-success", "RV" => "label-success", "RD" => "label-success"}.each do |status, color|
      file.update_column(:scan_status, status)
      get kapa_person_path(@person)
      assert_select "td span.label.#{color}", {count: 1}, "#{status} should be #{color}"
    end
    file.update_column(:scan_status, nil)
    get kapa_person_path(@person)
    assert_select "td span.label", false
  end

  test "the files list and the person page do not link to an archived file" do
    file = create_file
    file.update_column(:archived_at, Time.now)
    get kapa_files_path, params: { filter: { name: "", scan_status: "" } }  # the search filter is kept between tests
    assert_select "a[href='#{kapa_file_path(id: file)}']", false
    assert_select "a[title='This file has been archived']"
    get kapa_person_path(@person)
    assert_select "a[href='#{kapa_file_path(id: file)}']", false
    assert_select "a[title='This file has been archived']"
  end

  test "an archived file cannot be viewed, downloaded or changed" do
    file = create_file
    file.update_column(:archived_at, Time.now)
    get kapa_file_path(file)
    assert_redirected_to kapa_error_path
    assert_equal "This file has been archived and is no longer available.", flash[:alert]
    get kapa_file_path(file, format: :file)
    assert_redirected_to kapa_error_path
    get kapa_file_redacted_path(id: file)
    assert_redirected_to kapa_error_path
    put kapa_file_reviewed_path(id: file)
    assert_redirected_to kapa_error_path
    patch kapa_file_path(file), params: { file: { name: "Renamed" } }
    assert_redirected_to kapa_error_path
    assert_equal "Sample", file.reload.name
  end

  test "an archived file can still be deleted" do
    file = create_file
    file.update_column(:archived_at, Time.now)
    assert_difference("Kapa::File.count", -1) do
      delete kapa_file_path(file)
    end
  end

  test "redacted of an unsupported type redirects with a notice" do
    file = create_file
    file.update_column(:data_content_type, "application/vnd.openxmlformats-officedocument.wordprocessingml.document")
    get kapa_file_redacted_path(id: file)
    assert_redirected_to kapa_file_path(id: file)
    assert_match "Redact it by hand", flash[:alert]
  end

  test "redacted sends a copy and stores nothing" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless File.executable?(Kapa::PiiDetector.python)
    file = Kapa::File.create!(name: "Transcript.pdf", person: @person, data: file_fixture("text_ssn.pdf").open)
    assert_no_difference("Kapa::File.count") do
      get kapa_file_redacted_path(id: file, download_token: "123")
    end
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match 'filename="Transcript_redacted.pdf"', response.headers["Content-Disposition"]
    assert_equal "123", cookies[:redaction_done]
    assert_empty Dir.glob(File.join(Dir.tmpdir, "ssn_redact*"))
    assert_equal file_fixture("text_ssn.pdf").binread, File.binread(file.data.path)
  end

  test "redacted with nothing found redirects with a notice" do
    skip "Presidio is not installed (#{Kapa::PiiDetector.python})" unless File.executable?(Kapa::PiiDetector.python)
    file = Kapa::File.create!(name: "Letter", person: @person, data: file_fixture("text_no_ssn.pdf").open)
    get kapa_file_redacted_path(id: file)
    assert_redirected_to kapa_file_path(id: file)
    assert_match "found nothing to redact", flash[:alert]
  end
end
