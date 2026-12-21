module Kapa::FilesControllerBase
  extend ActiveSupport::Concern

  included do
    after_action :ensure_primary_dept_is_included, :only => [:create, :update]
    # validate_permission only covers the standard actions.
    before_action -> { require_permission(:read?) }, :only => :redacted
    before_action -> { require_permission(:update?) }, :only => :reviewed
    before_action :deny_archived_file, :only => [:show, :update, :reviewed, :redacted]
  end

  def index
    @filter = filter
    @files = Kapa::File.search(:filter => @filter).paginate(:page => params[:page], :per_page => @filter.per_page)
  end

  def show
    @file = Kapa::File.find(params[:id])
    @file_ext = @file.ext
    @person = @file.person
    @person_ext = @person.ext
    @document_title = @file.document_title
    @document_id = @file.document_id
    @document_date = @file.document_date

    respond_to do |format|
      format.html {render :layout => "kapa/layouts/document"}
      format.file {
        disposition = params[:inline] ? "inline" : "attachment"
        send_file @file.data.path,
                  :filename => @file.name,
                  :type => @file.content_type,
                  :disposition => disposition
      }
    end
  end

  def update
    @file = Kapa::File.find(params[:id])
    @person = @file.person
    @file.attributes = file_param
    @file.update_serialized_attributes!(:_ext, params[:file_ext]) if params[:file_ext].present?
    replacing = params[:file][:data].present?
    if replacing
      # Replace file: keep the title, and reset the PII scan; the new file is scanned again (if PII detection is on).
      @file.name = params[:file][:name].presence || @file.name_was
      @file.uploaded_by = @current_user.uid
      @file.dept = @current_user.primary_dept
      @file.scan_status = nil
      @file.serialize(:ssn_scan, {})
    end

    if @file.save
      Kapa::ScanFileForPiiJob.queue(@file, :replaced => true) if replacing
      flash[:notice] = "Document was successfully updated."
    else
      flash[:alert] = error_message_for(@file)
      logger.error "*ERROR* File upload error: #{@file.inspect}"
    end
    redirect_to kapa_person_path(:id => @person, :artifacts_modal => "show")
  end

  def create
    return create_letter if params[:content_id].present?

    if params[:file][:data].nil?
      flash[:warning] = "No file was specified. Please select a file to upload."
      redirect_to params[:return_path] and return false
    end

    @file = Kapa::File.new(file_param)
    @file.name = @file.data_file_name if @file.name.blank?
    @file.uploaded_by = @current_user.uid
    unless @file.save
      flash[:alert] = error_message_for(@file)
      logger.error "*ERROR* File upload error: #{@file.inspect}"
      redirect_to params[:return_path] and return false
    end
    Kapa::ScanFileForPiiJob.queue(@file)

    flash[:notice] = "File was successfully uploaded."
    redirect_to params[:return_path]
  end

  # New Document > Letter: renders a PDF template (Kapa::Content) with the person's details
  # (Kapa::Person#letter_locals) and saves it as the person's file.
  def create_letter
    content = Kapa::Content.pdfs.where(:active => true).find(params[:content_id])
    person = Kapa::Person.find(params[:file][:person_id])
    @file = content.to_file(:locals => person.letter_locals)
    @file.person = person
    @file.uploaded_by = @current_user.uid

    unless @file.save
      flash[:alert] = error_message_for(@file)
      redirect_to params[:return_path] and return false
    end
    flash[:notice] = "Letter was successfully created."
    redirect_to params[:return_path]
  rescue Kapa::Pdf::Error => e
    logger.error "*ERROR* Letter generation error: #{e.message}"
    @file = nil
    flash[:alert] = "Failed to generate the letter."
    redirect_to params[:return_path]
  end

  def destroy
    @file = Kapa::File.find(params[:id])
    @file_ext = @file.ext
    @person = @file.person
    @person_ext = @person.ext
    @document_title = @file.document_title
    @document_id = @file.document_id
    @document_date = @file.document_date

    unless @file.destroy
      flash[:alert] = error_message_for(@file)
      redirect_to kapa_file_path(:id => @file) and return false
    end

    flash[:notice] = "Letter was successfully deleted. Please close this tab."
    render :layout => "kapa/layouts/document"
  end

  def export
    @filter = filter
    format = {
      :document_id => [:document_id],
      :title => [:title],
      :id_number => [:person, :id_number],
      :last_name => [:person, :last_name],
      :first_name => [:person, :first_name],
      :cur_street => [:person, :cur_street],
      :cur_city => [:person, :cur_city],
      :cur_state => [:person, :cur_state],
      :cur_postal_code => [:person, :cur_postal_code],
      :cur_phone => [:person, :cur_phone],
      :email => [:person, :email],
      :email_alt => [:person, :email_alt],
      :updated => [:updated_at]
    }

    send_data Kapa::File.to_table(:filter => @filter, :as => :csv, :format => format),
              :type => "application/csv",
              :disposition => "inline",
              :filename => "files_#{Date.today}.csv"
  end

  def ensure_primary_dept_is_included
    # create returns before building @file when no file was uploaded.
    if @file and @file.depts.exclude?(@current_user.primary_dept)
      @file.depts = @file.depts + [@current_user.primary_dept]
      @file.save
    end
  end

  def file_param
    params.require(:file).permit(:person_id, :attachable_id, :attachable_type, :data, :name, :lock, :note, :public, :dept, :depts => [])
  end

  # Mark reviewed: staff checked a flagged file (PI, NR) and it needs no redaction (e.g. a false alarm).
  def reviewed
    @file = Kapa::File.find(params[:id])
    if @file.ssn_flagged?
      @file.update_serialized_attributes(:ssn_scan, :reviewed_by => @current_user.uid, :reviewed_at => Time.now)
      @file.update_columns(:scan_status => "RV", Rails.configuration.serialize_field => @file[Rails.configuration.serialize_field])
      flash[:notice] = "The file was marked as reviewed."
    end
    redirect_to kapa_file_path(:id => @file)
  end

  # Download redacted version: Presidio blacks out possible PII in a copy made during this request
  # (Kapa::PiiRedactor). The copy is sent to the browser and deleted with the temp directory; nothing is
  # stored and the original is unchanged.
  def redacted
    @file = Kapa::File.find(params[:id])
    unless Kapa::PiiDetector.enabled?
      flash[:alert] = "PII detection is turned off."
      redirect_to kapa_file_path(:id => @file) and return
    end
    Dir.mktmpdir("ssn_redact") do |tmp|
      result = Kapa::PiiRedactor.redact(@file.data.path, @file.data_content_type, :tmpdir => tmp)
      if result[:count] == 0
        flash[:alert] = "Presidio found nothing to redact. Check the file and redact it by hand if needed."
        redirect_to kapa_file_path(:id => @file) and return
      end
      logger.info "File #{@file.id} redacted copy downloaded by user #{@current_user.id} (#{result[:count]} areas)"
      # Tells the file page the download arrived, so it can re-enable its button.
      cookies[:redaction_done] = {:value => params[:download_token].to_s[/\A\d{1,20}\z/], :path => "/"} if params[:download_token]
      # send_data reads the copy now, before the temp directory is deleted (send_file would stream it later).
      send_data ::File.binread(result[:path]), :filename => redacted_name(@file, result[:extension]),
                :type => result[:content_type], :disposition => "attachment"
    end
  rescue Kapa::PiiRedactor::Unsupported, Kapa::PiiRedactor::TooLarge => e
    flash[:alert] = e.message
    redirect_to kapa_file_path(:id => @file)
  rescue Kapa::PiiDetector::Unavailable => e
    logger.error "Redaction failed for file #{@file.id}: #{e.message}"
    flash[:alert] = "Redaction failed. Redact the file by hand."
    redirect_to kapa_file_path(:id => @file)
  end

  private

  # Archived files (Kapa::ArchiveFilesJob) cannot be viewed, downloaded or changed, even from a direct link.
  # They can still be deleted.
  def deny_archived_file
    if Kapa::File.find(params[:id]).archived?
      flash[:alert] = "This file has been archived and is no longer available."
      redirect_to(kapa_error_path)
    end
  end

  def require_permission(permission)
    unless send(permission)
      flash[:alert] = "You do not have a #{permission.to_s.delete("?")} permission on #{kapa_controller_name}."
      redirect_to(kapa_error_path)
    end
  end

  # transcript.pdf -> transcript_redacted.pdf; a GIF's copy is a PNG.
  def redacted_name(file, extension)
    name = file.name.to_s.presence || file.data_file_name.to_s
    "#{name.delete_suffix(::File.extname(name))}_redacted#{extension}"
  end
end
