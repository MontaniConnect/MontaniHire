require "test_helper"

class ShortlistItemsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @user = build_user
    @org  = @user.organization
    sign_in @user
  end

  def make_client(name)
    Client.create!(organization: @org, name: name)
  end

  def make_job_role(client: nil)
    JobRole.create!(
      organization: @org, user: @user, client: client,
      title: "Role #{SecureRandom.hex(3)}", experience_level: "mid",
      required_skills: "skill", responsibilities: "resp"
    )
  end

  def make_candidate(job_role)
    Candidate.create!(
      organization: @org, user: @user, job_role: job_role,
      name: "Candidate #{SecureRandom.hex(3)}", pipeline_stage: "preliminary_interview"
    )
  end

  def make_shortlist(client: nil)
    Shortlist.create!(
      user: @user, organization: @org, client: client,
      title: "Shortlist #{SecureRandom.hex(3)}", client_email: "hm@test.com"
    )
  end

  # ── client-mismatch failure is handled gracefully (fix #1) ────────────────

  test "adding a candidate to a shortlist for a different client shows an alert instead of crashing" do
    client_a = make_client("Client A")
    client_b = make_client("Client B")
    candidate = make_candidate(make_job_role(client: client_a))
    shortlist = make_shortlist(client: client_b)

    post shortlist_shortlist_items_path(shortlist), params: { candidate_id: candidate.id }

    assert_response :redirect
    assert_match "different client", flash[:alert]
    assert_nil ShortlistItem.find_by(candidate_id: candidate.id, shortlist_id: shortlist.id)
  end

  test "candidate's pipeline stage is unchanged when the add is rejected for a client mismatch" do
    client_a = make_client("Client A")
    client_b = make_client("Client B")
    candidate = make_candidate(make_job_role(client: client_a))
    shortlist = make_shortlist(client: client_b)

    post shortlist_shortlist_items_path(shortlist), params: { candidate_id: candidate.id }

    assert_equal "preliminary_interview", candidate.reload.pipeline_stage
  end

  # ── matching client succeeds ────────────────────────────────────────────────

  test "adding a candidate to a shortlist for the same client succeeds" do
    client = make_client("Shared Client")
    candidate = make_candidate(make_job_role(client: client))
    shortlist = make_shortlist(client: client)

    post shortlist_shortlist_items_path(shortlist), params: { candidate_id: candidate.id }

    assert_response :redirect
    assert ShortlistItem.exists?(candidate_id: candidate.id, shortlist_id: shortlist.id)
    assert_equal "client_interview", candidate.reload.pipeline_stage
  end

  test "adding a candidate to a client-less shortlist always succeeds" do
    client = make_client("Some Client")
    candidate = make_candidate(make_job_role(client: client))
    shortlist = make_shortlist(client: nil)

    post shortlist_shortlist_items_path(shortlist), params: { candidate_id: candidate.id }

    assert ShortlistItem.exists?(candidate_id: candidate.id, shortlist_id: shortlist.id)
  end
end
