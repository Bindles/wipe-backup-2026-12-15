Playground::Application.routes.draw do
  get "/health", to: "health#show"

  scope "/api", module: nil do
    post "/signup", to: "sessions#signup"
    post "/login",  to: "sessions#login"
    post "/logout", to: "sessions#logout"
    get  "/me",     to: "sessions#me"

    post "/run", to: "runs#create"

    get "/docs/:lang",        to: "docs#show"      # whole curated dataset for a language
    get "/docs/:lang/search", to: "docs#search"    # one symbol, for long-tail lookups

    get  "/snippets",       to: "snippets#index"
    post "/snippets",       to: "snippets#create"
    get  "/snippets/:slug", to: "snippets#show"
  end

  # Share permalinks: /s/<slug> resolves to the snippet JSON endpoint.
  get "/s/:slug",     to: "snippets#show"

  # ActionCable is mounted at /cable by the engine; the REPL channel lives there.
end
