Rails.application.routes.draw do
  # Liveness probe used by the docker-compose healthcheck.
  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api do
    get "health", to: "health#show"

    # A resources block draws its own routes before the :id ones, so /latest isn't read as an id.
    resources :ingest_runs, only: %i[create show] do
      get :latest, on: :collection
    end

    resources :reports, only: %i[create show] do
      get :latest, on: :collection
    end

    resource :ingest_schedule, only: %i[show update]

    resources :chunks, only: [] do
      get :top, on: :collection
    end
  end
end
