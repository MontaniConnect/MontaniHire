require "test_helper"
require "rake"

class HrNotesBackfillTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("hr_notes:backfill")
    Rake::Task["hr_notes:backfill"].reenable
  end

  def run_backfill
    Rake::Task["hr_notes:backfill"].invoke
  ensure
    Rake::Task["hr_notes:backfill"].reenable
  end

  def make_candidate(org, user, recruiter_notes: nil, hr_notes: nil)
    candidate = Candidate.create!(
      organization: org, user: user,
      name: "Test Candidate", pipeline_stage: "cv_review",
      recruiter_notes: recruiter_notes
    )
    candidate.update!(hr_notes: hr_notes) if hr_notes
    candidate
  end

  test "backfills hr_notes from legacy recruiter_notes plain text" do
    user = build_user
    candidate = make_candidate(user.organization, user, recruiter_notes: "Strong candidate, follow up next week.")

    run_backfill

    assert_match "Strong candidate, follow up next week.", candidate.reload.hr_notes.to_plain_text
  end

  test "does not raise and leaves hr_notes blank when recruiter_notes is blank" do
    user = build_user
    candidate = make_candidate(user.organization, user, recruiter_notes: nil)

    assert_nothing_raised { run_backfill }

    assert_not candidate.reload.hr_notes.present?
  end

  test "is idempotent and does not clobber hr_notes edited after a previous run" do
    user = build_user
    candidate = make_candidate(user.organization, user, recruiter_notes: "Original legacy note.")

    run_backfill
    candidate.update!(hr_notes: "Manually edited after backfill.")

    run_backfill

    assert_match "Manually edited after backfill.", candidate.reload.hr_notes.to_plain_text
  end

  test "does not cross-contaminate candidates across organizations" do
    user_a = build_user(email: "hrnotes_a@example.com")
    user_b = build_user(email: "hrnotes_b@example.com")
    candidate_a = make_candidate(user_a.organization, user_a, recruiter_notes: "Org A note.")
    candidate_b = make_candidate(user_b.organization, user_b, recruiter_notes: "Org B note.")

    run_backfill

    assert_match "Org A note.", candidate_a.reload.hr_notes.to_plain_text
    assert_match "Org B note.", candidate_b.reload.hr_notes.to_plain_text
  end
end
