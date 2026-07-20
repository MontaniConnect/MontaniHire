require "test_helper"
require "tempfile"
require "fileutils"

class CandidatesDocumentsTest < ActionDispatch::IntegrationTest
  def setup
    @user = build_user
    @org  = @user.organization
    @candidate = Candidate.create!(
      organization: @org, user: @user,
      name: "Test Candidate", pipeline_stage: "cv_review"
    )
    sign_in @user
  end

  def upload(filename, content: "file contents", content_type: "text/plain")
    dir = Dir.mktmpdir
    path = File.join(dir, filename)
    File.write(path, content)
    Rack::Test::UploadedFile.new(path, content_type)
  end

  # Scrapes the actual rendered form on the candidate show page and submits
  # through it using the field names the view really emits, instead of
  # assuming a param shape — this is what catches a view/controller param
  # mismatch (e.g. f.rich_text_area nesting under "candidate[...]" while a
  # hand-written <input> stays unscoped) that a hardcoded-params test would miss.
  def submit_rendered_form(rich_text_field:, rich_text_value:, file_param:, file:)
    get candidate_path(@candidate)
    doc = Nokogiri::HTML(response.body)
    hidden = doc.at_css("input[name$='[#{rich_text_field}]']")
    assert hidden, "expected a hidden Trix input for #{rich_text_field} in the rendered form"
    field_name = hidden["name"]
    nested_key = field_name[/^([a-z_]+)\[/, 1]
    form = hidden.ancestors("form").first
    action = form["action"]

    patch action, params: { nested_key => { rich_text_field => rich_text_value }, file_param => [ file ] }
  end

  # ── Technical Assessment ──────────────────────────────────────────────────

  test "update_technical_assessment saves rich text body" do
    patch update_technical_assessment_candidate_path(@candidate),
          params: { candidate: { technical_assessment_notes: "<div>Scored 8/10 on the take-home.</div>" } }
    assert_redirected_to candidate_path(@candidate)
    assert_match "Scored 8/10 on the take-home.", @candidate.reload.technical_assessment_notes.to_plain_text
  end

  test "update_technical_assessment attaches uploaded files" do
    patch update_technical_assessment_candidate_path(@candidate),
          params: { candidate: { technical_assessment_notes: "notes" }, technical_assessment_files: [ upload("report.pdf") ] }
    assert_equal 1, @candidate.reload.technical_assessment_files.count
    assert_equal "report.pdf", @candidate.technical_assessment_files.first.filename.to_s
  end

  test "sequential saves accumulate files instead of replacing them" do
    patch update_technical_assessment_candidate_path(@candidate),
          params: { candidate: { technical_assessment_notes: "notes" }, technical_assessment_files: [ upload("first.pdf") ] }
    patch update_technical_assessment_candidate_path(@candidate),
          params: { candidate: { technical_assessment_notes: "notes" }, technical_assessment_files: [ upload("second.pdf") ] }

    filenames = @candidate.reload.technical_assessment_files.map { |f| f.filename.to_s }
    assert_equal %w[first.pdf second.pdf].sort, filenames.sort
  end

  test "technical assessment form, as actually rendered, round-trips through the controller" do
    submit_rendered_form(
      rich_text_field: "technical_assessment_notes",
      rich_text_value: "<div>Rendered-form round trip.</div>",
      file_param: "technical_assessment_files",
      file: upload("roundtrip.pdf")
    )

    assert_redirected_to candidate_path(@candidate)
    @candidate.reload
    assert_match "Rendered-form round trip.", @candidate.technical_assessment_notes.to_plain_text
    assert_equal 1, @candidate.technical_assessment_files.count
  end

  test "destroy_technical_assessment_file removes exactly the targeted file" do
    @candidate.technical_assessment_files.attach(
      io: StringIO.new("a"), filename: "keep.pdf", content_type: "text/plain"
    )
    @candidate.technical_assessment_files.attach(
      io: StringIO.new("b"), filename: "remove.pdf", content_type: "text/plain"
    )
    target = @candidate.technical_assessment_files.find { |f| f.filename.to_s == "remove.pdf" }

    delete destroy_technical_assessment_file_candidate_path(@candidate, attachment_id: target.id)

    assert_redirected_to candidate_path(@candidate)
    remaining = @candidate.reload.technical_assessment_files.map { |f| f.filename.to_s }
    assert_equal [ "keep.pdf" ], remaining
  end

  test "destroying an attachment belonging to another candidate is a no-op (IDOR guard)" do
    other_user = build_user(email: "other_org@example.com")
    other_candidate = Candidate.create!(
      organization: other_user.organization, user: other_user,
      name: "Other Candidate", pipeline_stage: "cv_review"
    )
    other_candidate.technical_assessment_files.attach(
      io: StringIO.new("x"), filename: "other.pdf", content_type: "text/plain"
    )
    other_attachment = other_candidate.technical_assessment_files.first

    delete destroy_technical_assessment_file_candidate_path(@candidate, attachment_id: other_attachment.id)

    assert_response :redirect
    assert other_candidate.reload.technical_assessment_files.attached?,
           "another candidate's file must not be purged via a crafted attachment_id"
  end

  # ── HR Notes ───────────────────────────────────────────────────────────────

  test "update_hr_notes saves rich text body and attaches files" do
    patch update_hr_notes_candidate_path(@candidate),
          params: { candidate: { hr_notes: "<div>Great communicator.</div>" }, hr_note_files: [ upload("interview_notes.txt") ] }
    assert_redirected_to candidate_path(@candidate)
    @candidate.reload
    assert_match "Great communicator.", @candidate.hr_notes.to_plain_text
    assert_equal 1, @candidate.hr_note_files.count
  end

  test "hr notes form, as actually rendered, round-trips through the controller" do
    submit_rendered_form(
      rich_text_field: "hr_notes",
      rich_text_value: "<div>Rendered-form round trip.</div>",
      file_param: "hr_note_files",
      file: upload("roundtrip.txt")
    )

    assert_redirected_to candidate_path(@candidate)
    @candidate.reload
    assert_match "Rendered-form round trip.", @candidate.hr_notes.to_plain_text
    assert_equal 1, @candidate.hr_note_files.count
  end

  test "destroy_hr_note_file removes exactly the targeted file" do
    @candidate.hr_note_files.attach(io: StringIO.new("a"), filename: "keep.txt", content_type: "text/plain")
    @candidate.hr_note_files.attach(io: StringIO.new("b"), filename: "remove.txt", content_type: "text/plain")
    target = @candidate.hr_note_files.find { |f| f.filename.to_s == "remove.txt" }

    delete destroy_hr_note_file_candidate_path(@candidate, attachment_id: target.id)

    remaining = @candidate.reload.hr_note_files.map { |f| f.filename.to_s }
    assert_equal [ "keep.txt" ], remaining
  end

  # ── Authorization ────────────────────────────────────────────────────────

  test "viewer cannot update technical assessment" do
    viewer = build_user(email: "viewer_docs@example.com")
    viewer.update!(organization: @org, role: "viewer")
    sign_in viewer

    patch update_technical_assessment_candidate_path(@candidate),
          params: { candidate: { technical_assessment_notes: "should not save" } }

    assert_redirected_to root_path
    assert_not @candidate.reload.technical_assessment_notes.present?
  end

  test "viewer cannot update hr notes" do
    viewer = build_user(email: "viewer_docs2@example.com")
    viewer.update!(organization: @org, role: "viewer")
    sign_in viewer

    patch update_hr_notes_candidate_path(@candidate),
          params: { candidate: { hr_notes: "should not save" } }

    assert_redirected_to root_path
    assert_not @candidate.reload.hr_notes.present?
  end

  # ── Recruiter-facing rendering ──────────────────────────────────────────────

  test "candidate show page renders both cards with content and attachments" do
    @candidate.update!(technical_assessment_notes: "<div>Passed take-home.</div>", hr_notes: "<div>Internal note.</div>")
    @candidate.technical_assessment_files.attach(io: StringIO.new("x"), filename: "report.pdf", content_type: "application/pdf")
    @candidate.hr_note_files.attach(io: StringIO.new("y"), filename: "internal.txt", content_type: "text/plain")

    get candidate_path(@candidate)

    assert_response :success
    assert_match "Technical Assessment", response.body
    assert_match "Passed take-home.", response.body
    assert_match "report.pdf", response.body
    assert_match "HR Notes", response.body
    assert_match "Internal note.", response.body
    assert_match "internal.txt", response.body
  end

  test "candidate show page renders both cards for a client_interview-stage candidate" do
    @candidate.update!(pipeline_stage: "client_interview")

    get candidate_path(@candidate)

    assert_response :success
    assert_match "Technical Assessment", response.body
    assert_match "HR Notes", response.body
  end
end
