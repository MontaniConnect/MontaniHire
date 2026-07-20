module Candidates
  class DocumentsController < BaseController
    def update_technical_assessment
      @candidate.update!(technical_assessment_notes: candidate_params[:technical_assessment_notes])
      attach_files(:technical_assessment_files, params[:technical_assessment_files])
      redirect_to candidate_path(@candidate), notice: "Technical assessment saved."
    end

    def destroy_technical_assessment_file
      find_attachment(:technical_assessment_files_attachments)&.purge
      redirect_to candidate_path(@candidate), notice: "File removed."
    end

    def update_hr_notes
      @candidate.update!(hr_notes: candidate_params[:hr_notes])
      attach_files(:hr_note_files, params[:hr_note_files])
      redirect_to candidate_path(@candidate), notice: "HR notes saved."
    end

    def destroy_hr_note_file
      find_attachment(:hr_note_files_attachments)&.purge
      redirect_to candidate_path(@candidate), notice: "File removed."
    end

    private

    # The rich-text fields come from f.rich_text_area on a `form_with model:
    # @candidate` form, so Trix's hidden input is namespaced as
    # candidate[technical_assessment_notes] / candidate[hr_notes]. The file
    # inputs are hand-written <input type="file"> tags (not form-builder
    # generated), so those stay unscoped — see the params[...] reads above.
    def candidate_params
      params.fetch(:candidate, {}).permit(:technical_assessment_notes, :hr_notes)
    end

    def attach_files(association, uploads)
      Array(uploads).reject(&:blank?).each { |file| @candidate.public_send(association).attach(file) }
    end

    # Scoped through @candidate's own attachments association — an attachment_id
    # belonging to another candidate (or another organization) simply won't be
    # found here, which is what prevents purging someone else's file via a
    # crafted attachment_id.
    def find_attachment(association)
      @candidate.public_send(association).find(params[:attachment_id])
    rescue ActiveRecord::RecordNotFound
      nil
    end
  end
end
