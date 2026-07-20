require "test_helper"

# Regression coverage for the "+ Shortlist" dropdown on candidates/show.html.erb
# only offering shortlists the server would actually accept — mirrors
# ShortlistItem#candidate_client_matches_shortlist so a recruiter can't pick
# a shortlist that will just be rejected on submit.
class CandidatesShortlistDropdownTest < ActionDispatch::IntegrationTest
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
    cv = CvAnalysis.new(
      organization: @org, user: @user, job_role: job_role,
      candidate_name: "Candidate", status: "completed"
    )
    cv.cv.attach(io: StringIO.new("cv"), filename: "cv.pdf", content_type: "application/pdf")
    cv.save!
    va = VideoAnalysis.new(
      organization: @org, user: @user, job_role: job_role,
      candidate_name: "Candidate", status: "completed",
      transcript: "transcript"
    )
    va.video.attach(io: StringIO.new("v"), filename: "v.mp4", content_type: "video/mp4")
    va.save!
    Candidate.create!(
      organization: @org, user: @user, job_role: job_role,
      name: "Candidate #{SecureRandom.hex(3)}", pipeline_stage: "preliminary_interview",
      cv_analysis: cv, video_analysis: va
    )
  end

  def make_shortlist(client: nil, title:, owner: @user)
    Shortlist.create!(
      user: owner, organization: @org, client: client,
      title: title, client_email: "hm@test.com"
    )
  end

  test "dropdown only lists shortlists matching the candidate's client, plus client-less ones" do
    client_a = make_client("Client A")
    client_b = make_client("Client B")
    candidate = make_candidate(make_job_role(client: client_a))
    make_shortlist(client: client_a, title: "Matching Shortlist")
    make_shortlist(client: client_b, title: "Other Client Shortlist")
    make_shortlist(client: nil, title: "Client-less Shortlist")

    get candidate_path(candidate)

    assert_response :success
    assert_match "Matching Shortlist", response.body
    assert_match "Client-less Shortlist", response.body
    refute_match "Other Client Shortlist", response.body
  end

  test "dropdown lists all shortlists when the candidate's job role has no client" do
    client = make_client("Some Client")
    candidate = make_candidate(make_job_role(client: nil))
    make_shortlist(client: client, title: "Any Client Shortlist")

    get candidate_path(candidate)

    assert_response :success
    assert_match "Any Client Shortlist", response.body
  end

  test "dropdown includes a matching shortlist created by a different teammate" do
    client = make_client("Client A")
    teammate = User.create!(email: "teammate@example.com", name: "Teammate", role: "member", organization: @org)
    candidate = make_candidate(make_job_role(client: client))
    make_shortlist(client: client, title: "Teammate Shortlist", owner: teammate)

    get candidate_path(candidate)

    assert_response :success
    assert_match "Teammate Shortlist", response.body
  end
end
