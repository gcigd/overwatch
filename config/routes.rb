Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  get "access", to: "sessions#new", as: :access
  post "access", to: "sessions#create"
  post "access/verify", to: "sessions#verify", as: :verify_access
  post "access/resend", to: "sessions#resend", as: :resend_access
  resource :session, only: :destroy

  resource :onboarding, only: :create, controller: "registrations"
  get "onboarding", to: "registrations#new"
  resource :member, only: :show
  get "channels/create/new", to: "channels#new", as: :new_channel
  post "channels/create/new", to: "channels#create", as: :create_channel
  get "events/create/new", to: "publications#new", as: :new_publication
  post "events/create/new", to: "publications#create", as: :create_publication

  resources :publications, path: "events", only: %i[show edit update destroy], format: false
  resources :channels, only: %i[index show], param: :slug, format: false do
    post :join, on: :member
  end

  get "legal/terms", to: "legal_documents#terms", as: :terms_of_use, format: false
  get "legal/privacy", to: "legal_documents#privacy", as: :privacy_notice, format: false
  get "legal/:document", to: "legal_documents#not_found", format: false

  get "manifest.webmanifest", to: "pwa#manifest", as: :pwa_manifest, format: false

  root "home#show"
end
