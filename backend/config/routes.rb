Rails.application.routes.draw do
  # Liveness probe used by the docker-compose healthcheck.
  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api do
    get "health", to: "health#show"
  end
end
