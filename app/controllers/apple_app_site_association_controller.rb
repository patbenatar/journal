# Lets iOS offer saved journal.giantcola.app passwords when signing in to the
# native app (the app's `webcredentials:` associated domain).
class AppleAppSiteAssociationController < ActionController::Base
  TEAM_ID = ENV["APPLE_TEAM_ID"].presence || "G6E8DB25NV"
  BUNDLE_ID = "com.giantcola.journal".freeze

  def show
    render json: { webcredentials: { apps: [ "#{TEAM_ID}.#{BUNDLE_ID}" ] } }
  end
end
