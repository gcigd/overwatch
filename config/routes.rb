Rails.application.routes.draw do
  participation_open = Rails.configuration.x.lumetral.participation_open

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  if participation_open
    scope "en" do
      get "access", to: "sessions#new", as: :access
      post "access", to: "sessions#create"
      post "access/verify", to: "sessions#verify", as: :verify_access
      post "access/resend", to: "sessions#resend", as: :resend_access
      resource :onboarding, only: :create, controller: "registrations"
      get "onboarding", to: "registrations#new"
      resource :member, only: :show
      get "channels/create/new", to: "channels#new", as: :new_channel
      post "channels/create/new", to: "channels#create", as: :create_channel
      get "events/create/new", to: "publications#new", as: :new_publication
      post "events/create/new", to: "publications#create", as: :create_publication
    end
  end

  if Rails.env.local?
    resources :email_challenges, only: :create do
      post :verify, on: :collection
    end
  end

  scope "en" do
    resource :session, only: :destroy if Rails.env.local? || Rails.env.production?
    resources :publications, path: "events", only: :show, format: false
    resources :channels, only: %i[index show], param: :slug, format: false do
      post :join, on: :member if participation_open
    end

    get "legal/terms", to: "legal_documents#terms", as: :terms_of_use, format: false
    get "legal/privacy", to: "legal_documents#privacy", as: :privacy_notice, format: false
    get "legal/:document", to: "legal_documents#not_found", format: false
  end

  root "home#show"
end
