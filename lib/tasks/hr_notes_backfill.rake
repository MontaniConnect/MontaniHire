namespace :hr_notes do
  desc "Backfill Candidate#hr_notes (rich text) from the legacy plain-text recruiter_notes column"
  task backfill: :environment do
    scope = Candidate.where.not(recruiter_notes: [ nil, "" ])
    total = scope.count
    migrated = 0
    skipped = 0

    scope.find_each do |candidate|
      if candidate.hr_notes.present?
        skipped += 1
        next
      end

      escaped = ERB::Util.html_escape(candidate.recruiter_notes)
      candidate.update!(hr_notes: ApplicationController.helpers.simple_format(escaped))
      migrated += 1
    end

    puts "Backfilled #{migrated}/#{total} candidates (#{skipped} already had hr_notes and were skipped)."
  end
end
