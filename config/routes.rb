require "sidekiq-cron"  # must load before sidekiq/web to add the Cron tab
require "sidekiq/web"

Rails.application.routes.draw do
  # Sidekiq Web UI — owner-only; non-owners and unauthenticated users receive 404
  sidekiq_constraint = ->(req) {
    uid = req.session[:user_id]
    uid && User.find_by(id: uid)&.owner?
  }
  constraints sidekiq_constraint do
    mount Sidekiq::Web => "/sidekiq"
  end
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Test-only sign-in endpoint (never loaded in production)
  if Rails.env.test?
    post "/test/sign_in", to: "test/sessions#create", as: :test_sign_in
  end

  # Login / logout
  get    "/login",   to: "sessions#new",     as: :login
  delete "/session", to: "sessions#destroy", as: :logout

  # Google OAuth
  namespace :auth do
    get    "google/login",     to: "google#login",       as: :google_login
    get    "google/connect",   to: "google#connect",     as: :google
    get    "google/callback",  to: "google#callback",    as: :google_callback
    delete "google",           to: "google#disconnect",  as: :google_disconnect
  end

  get   "settings",                    to: "settings#show",                  as: :settings
  patch "settings/availability",       to: "settings#update_availability",   as: :update_availability_settings
  patch "settings/organization",       to: "settings#update_organization",   as: :update_organization_settings
  patch "settings/calendar",           to: "settings#update_calendar",       as: :update_calendar_settings

  root "candidates#index"
  get "dashboard", to: "dashboard#index", as: :dashboard
  resources :video_analyses, only: %i[new create show index destroy] do
    member do
      post  :reanalyse
      get   :transcript
      patch :link_video
    end
  end
  resources :cv_analyses, only: %i[create show index destroy] do
    collection do
      post :bulk_create
    end
    member do
      post :reanalyse
      get  :extracted_text
      get  :download_cv
    end
  end
  resources :job_roles do
    member do
      post :extract_requirements
    end
  end

  # Candidate pipeline
  resources :candidates, only: %i[index show destroy update] do
    member do
      get :export_md
      scope :pipeline do
        post :advance,         to: "candidates/pipeline#advance"
        post :reject,          to: "candidates/pipeline#reject"
        post :revert,          to: "candidates/pipeline#revert"
        post :final_interview, to: "candidates/pipeline#final_interview"
        post :not_invited,     to: "candidates/pipeline#not_invited"
        post :hire,            to: "candidates/pipeline#hire"
        post :offer_declined,  to: "candidates/pipeline#offer_declined"
        post :not_selected,    to: "candidates/pipeline#not_selected"
        post :confirm_outcome, to: "candidates/pipeline#confirm_outcome"
        post :toggle_no_show,       to: "candidates/pipeline#toggle_no_show"
        post :toggle_prelim_no_show, to: "candidates/pipeline#toggle_prelim_no_show"
      end
      scope :communications do
        get   :send_invite_email,      to: "candidates/communications#send_invite_email"
        get   :send_followup_email,    to: "candidates/communications#send_followup_email"
        get   :send_rejection_email,   to: "candidates/communications#send_rejection_email"
        post  :mark_rejection_sent,    to: "candidates/communications#mark_rejection_sent"
        patch :update_name,             to: "candidates/communications#update_name"
        patch :update_recruiter_notes,         to: "candidates/communications#update_recruiter_notes"
        patch :update_compensation_package,    to: "candidates/communications#update_compensation_package"
        patch :update_email,            to: "candidates/communications#update_email"
        patch :update_timeline,     to: "candidates/communications#update_timeline"
        post  :sync_calendar,       to: "candidates/communications#sync_calendar"
      end
      scope :documents do
        patch  :update_technical_assessment, to: "candidates/documents#update_technical_assessment"
        delete "technical_assessment_files/:attachment_id",
               to: "candidates/documents#destroy_technical_assessment_file",
               as: :destroy_technical_assessment_file
        patch  :update_hr_notes, to: "candidates/documents#update_hr_notes"
        delete "hr_note_files/:attachment_id",
               to: "candidates/documents#destroy_hr_note_file",
               as: :destroy_hr_note_file
      end
    end
  end

  resources :slot_bookings, only: [] do
    member do
      patch :update_meet_link
    end
  end

  # Client engagement management
  resources :clients

  # Member management (owner-only)
  resources :members, only: %i[update destroy]

  # Member invites
  resources :invites, only: %i[create destroy]
  get  "/join/:token", to: "invites#show",   as: :join
  post "/join/:token", to: "invites#accept", as: :accept_join

  # Public candidate intake form (no auth)
  get  "/i/:token", to: "intake#show",   as: :candidate_intake
  post "/i/:token", to: "intake#submit", as: :candidate_intake_submit

  # Recruiter shortlist management (authenticated)
  resources :shortlists do
    resources :shortlist_items, only: %i[create update destroy], shallow: true
  end

  # Public shared link (no auth)
  scope "/s" do
    get   "/:token",                      to: "shared_shortlists#show",      as: :shared_shortlist
    post  "/:token/verify",               to: "shared_shortlists#verify",    as: :verify_shared_shortlist
    get   "/:token/items/:id",            to: "shared_shortlists#show_item", as: :shared_shortlist_item
    patch "/:token/items/:id/feedback",   to: "shared_shortlists#feedback",  as: :shared_shortlist_feedback
    patch "/:token/items/:id/no_show",    to: "shared_shortlists#no_show",   as: :shared_shortlist_no_show
    get   "/:token/items/:id/cv",         to: "shared_shortlists#download_cv", as: :shared_shortlist_cv
  end
end
