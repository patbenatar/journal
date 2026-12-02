# Serves the React app's HTML shell for every client-side route (/, /day/…,
# /history, /settings…). The app talks to the JSON API under /api.
class AppController < ApplicationController
  def show
    render layout: "app", html: "", content_type: "text/html"
  end
end
