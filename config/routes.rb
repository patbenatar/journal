Rails.application.routes.draw do
  devise_for :users

  get "up" => "rails/health#show", as: :rails_health_check

  # JSON API for the React app.
  namespace :api, defaults: { format: :json } do
    resource :me, only: [ :show, :update ], controller: "me"

    date = { date: /\d{4}-\d{2}-\d{2}/ }
    get   "entries",            to: "entries#index"
    get   "entries/:date",      to: "entries#show",   constraints: date
    post  "entries/:date",      to: "entries#create", constraints: date
    patch "entries/:date",      to: "entries#update", constraints: date
    post  "entries/:date/prompts", to: "entry_prompts#create", constraints: date

    resources :entry_prompts, only: [ :update, :destroy ] do
      post :regenerate, on: :member
    end

    resources :prompt_templates, only: [ :index, :create, :update, :destroy ] do
      post :reorder, on: :collection
    end
  end

  # TEMPORARY: ChatGPT MCP feasibility probe (app/controllers/mcp_test_controller.rb).
  post "mcp-test/:token", to: "mcp_test#rpc"
  get  "mcp-test/:token", to: "mcp_test#sse_unsupported"
  get  "mcp-test/:token/calls", to: "mcp_test#calls", defaults: { format: :json }

  # Everything else is a client-side route of the React app.
  root "app#show"
  get "*path", to: "app#show", constraints: ->(req) { req.format.html? && !req.path.start_with?("/api", "/users", "/rails", "/mcp-test") }
end
