Rails.application.routes.draw do
  devise_for :users

  get "up" => "rails/health#show", as: :rails_health_check

  # JSON API for the React app.
  namespace :api, defaults: { format: :json } do
    resource :me, only: [ :show, :update ], controller: "me"
    # The native app's sign in / sign out (bearer tokens).
    resource :session, only: [ :create, :destroy ]

    date = { date: /\d{4}-\d{2}-\d{2}/ }
    get   "entries",            to: "entries#index"
    get   "entries/:date",      to: "entries#show",   constraints: date
    post  "entries/:date",      to: "entries#create", constraints: date
    patch "entries/:date",      to: "entries#update", constraints: date
    post  "entries/:date/prompts", to: "entry_prompts#create", constraints: date

    resources :entry_prompts, only: [ :update, :destroy ] do
      post :regenerate, on: :member
    end

    resources :connections, only: [ :destroy ]

    # Settings → Renewals, and ticking one off on a day's page.
    resources :renewals, only: [ :index, :create, :update, :destroy ] do
      post :reorder, on: :collection
    end
    resources :entry_renewals, only: [ :update ]

    resources :prompt_templates, only: [ :index, :create, :update, :destroy ] do
      post :reorder, on: :collection
    end
  end

  get ".well-known/apple-app-site-association", to: "apple_app_site_association#show", defaults: { format: :json }

  # The ChatGPT connector: an MCP server guarded by OAuth 2.1 (PKCE, CIMD).
  post "mcp", to: "mcp#create"
  get  "mcp", to: "mcp#stream"
  get  ".well-known/oauth-protected-resource(/mcp)", to: "oauth/metadata#protected_resource"
  get  ".well-known/oauth-authorization-server", to: "oauth/metadata#authorization_server"
  get  "oauth/authorize", to: "oauth/authorizations#new"
  post "oauth/authorize", to: "oauth/authorizations#create"
  post "oauth/token", to: "oauth/tokens#create"
  post "oauth/revoke", to: "oauth/tokens#revoke"
  post "oauth/register", to: "oauth/registrations#create"

  # Everything else is a client-side route of the React app.
  root "app#show"
  get "*path", to: "app#show", constraints: ->(req) { req.format.html? && !req.path.start_with?("/api", "/users", "/rails", "/oauth", "/mcp", "/.well-known") }
end
