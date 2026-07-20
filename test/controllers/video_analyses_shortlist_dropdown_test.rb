require "test_helper"

# Regression coverage for the "+ Shortlist" section on video_analyses/show.html.erb:
# it must be scoped by organization (not current_user) so a recruiter sees
# shortlists their teammates created, sees the "already shortlisted" badge when
# a teammate already added this candidate, and only sees shortlists matching
# the candidate's client — mirroring the equivalent fix already applied to
# candidates/show.html.erb.
class VideoAnalysesShortlistDropdownTest < ActionDispatch::IntegrationTest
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

  def make_va(job_role, owner: @user)
    va = VideoAnalysis.new(
      organization: @org, user: owner, job_role: job_role,
      candidate_name: "Candidate", status: "completed",
      transcript: "transcript"
    )
    va.video.attach(io: StringIO.new("v"), filename: "v.mp4", content_type: "video/mp4")
    va.save!
    va
  end

  def make_shortlist(client: nil, title:, owner: @user)
    Shortlist.create!(
      user: owner, organization: @org, client: client,
      title: title, client_email: "hm@test.com"
    )
  end

  test "dropdown includes a shortlist created by a different teammate" do
    client = make_client("Client A")
    teammate = User.create!(email: "teammate_va@example.com", name: "Teammate", role: "member", organization: @org)
    va = make_va(make_job_role(client: client))
    make_shortlist(client: client, title: "Teammate Shortlist", owner: teammate)

    get video_analysis_path(va)

    assert_response :success
    assert_match "Teammate Shortlist", response.body
  end

  test "dropdown excludes a shortlist belonging to a different client" do
    client_a = make_client("Client A")
    client_b = make_client("Client B")
    va = make_va(make_job_role(client: client_a))
    make_shortlist(client: client_b, title: "Wrong Client Shortlist")

    get video_analysis_path(va)

    assert_response :success
    refute_match "Wrong Client Shortlist", response.body
  end

  test "dropdown includes a client-less shortlist regardless of the candidate's client" do
    client = make_client("Client A")
    va = make_va(make_job_role(client: client))
    make_shortlist(client: nil, title: "Client-less Shortlist")

    get video_analysis_path(va)

    assert_response :success
    assert_match "Client-less Shortlist", response.body
  end

  test "already-shortlisted badge shows even when a teammate added the candidate" do
    client = make_client("Client A")
    teammate = User.create!(email: "teammate_va2@example.com", name: "Teammate", role: "member", organization: @org)
    role = make_job_role(client: client)
    va = make_va(role)
    candidate = Candidate.create!(
      organization: @org, user: @user, job_role: role,
      name: "Candidate", pipeline_stage: "client_interview", video_analysis: va
    )
    shortlist = make_shortlist(client: client, title: "Teammate's Existing Shortlist", owner: teammate)
    ShortlistItem.create!(shortlist: shortlist, candidate: candidate, client_status: "pending")

    get video_analysis_path(va)

    assert_response :success
    assert_match "Shortlisted", response.body
  end
end
